import 'dart:convert';
import 'dart:typed_data';

import 'package:couchkit_remote/core/errors/app_exception.dart';
import 'package:couchkit_remote/data/backup/backup_crypto.dart';
import 'package:couchkit_remote/data/models/app_kind.dart';
import 'package:couchkit_remote/data/models/cam_config.dart';
import 'package:couchkit_remote/data/models/panel.dart';
import 'package:couchkit_remote/data/models/tv_endpoint.dart';
import 'package:couchkit_remote/data/panels_repository.dart';
import 'package:couchkit_remote/data/secure_storage_service.dart';
import 'package:couchkit_remote/data/tv_repository.dart';
import 'package:couchkit_remote/data/tv_service_factory.dart';

/// O que a restauracao fez.
class RestoreReport {
  const RestoreReport({
    required this.tvs,
    required this.panels,
    required this.adbKey,
    required this.pushed,
    required this.failed,
  });

  final int tvs;
  final int panels;
  final bool adbKey;

  /// Configuracoes reenviadas as TVs ("HomeCam · 192.168.0.5").
  final List<String> pushed;

  /// Configuracoes que nao chegaram (TV desligada, token mudou...).
  final List<String> failed;
}

/// Backup criptografado de tudo que o Couchkit guarda: TVs e tokens, nomes,
/// paineis, chave ADB e as configuracoes do HomeCam e do FireHome em cada TV.
class BackupService {
  BackupService(
    this._store,
    this._tvs,
    this._panels,
    this._services, {
    this.crypto = const BackupCrypto(),
  });

  static const _adbKey = 'adb_key';
  static const _atvKey = 'atv_identity';

  final KeyValueStore _store;
  final TvRepository _tvs;
  final PanelsRepository _panels;
  final TvServiceFactory _services;
  final BackupCrypto crypto;

  Future<Uint8List> export(
    String password, {
    void Function(List<String>)? onCoverage,
  }) async {
    final endpoints = await _tvs.load();
    final homecam = <String, Object>{};
    final firehome = <String, Object>{};
    await Future.wait([
      for (final e in endpoints)
        if (e.kind == AppKind.homecam)
          _try(() async {
            homecam[e.host] = (await _services.cam(e).config()).toJson();
          }),
      for (final e in endpoints)
        if (e.kind == AppKind.firehome)
          _try(() async {
            firehome[e.host] = await _services.firehome(e).config();
          }),
    ]);
    final names = await _tvs.loadNames();
    final hosts = endpoints.map((e) => e.host).toSet();
    final coverage = <String>[];
    for (final host in hosts) {
      final parts = ['${names[host] ?? host}: cadastro incluído'];
      for (final endpoint in endpoints.where((e) => e.host == host)) {
        final configs = switch (endpoint.kind) {
          AppKind.homecam => homecam,
          AppKind.firehome => firehome,
          _ => null,
        };
        if (configs != null) {
          final status = configs.containsKey(host)
              ? 'incluído'
              : 'não foi possível copiar';
          parts.add('${endpoint.kind.label}: $status');
        }
      }
      coverage.add(parts.join('; '));
    }
    onCoverage?.call(coverage);
    final payload = {
      'v': 1,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'endpoints': [for (final e in endpoints) e.toJson()],
      'tvNames': names,
      'selectedHost': await _tvs.selectedHost(),
      'panels': [for (final p in await _panels.load()) p.toJson()],
      'adbKey': await _store.read(_adbKey),
      'atvIdentity': await _store.read(_atvKey),
      'homecam': homecam,
      'firehome': firehome,
    };
    return crypto.encrypt(
      Uint8List.fromList(utf8.encode(jsonEncode(payload))),
      password,
    );
  }

  Future<RestoreReport> restore(Uint8List file, String password) async {
    return restorePayload(await open(file, password));
  }

  Future<Map<String, dynamic>> open(Uint8List file, String password) async {
    final plain = await crypto.decrypt(file, password);
    try {
      return jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
    } on Object {
      throw const BackupException('O conteúdo do backup está ilegível.');
    }
  }

  Map<String, String> choices(Map<String, dynamic> payload) {
    final options = <String, String>{};
    final names = payload['tvNames'];
    for (final item in _list(payload['endpoints'])) {
      final e = TvEndpoint.tryFromJson(item);
      if (e == null) continue;
      final name = names is Map ? names[e.host] ?? e.host : e.host;
      options['tv@${e.host}'] = '$name · cadastro';
      final configs = payload[e.kind.name];
      if (configs is Map && configs.containsKey(e.host)) {
        options[e.id] = '$name · ${e.kind.label}';
      }
    }
    if (_list(payload['panels']).isNotEmpty) options['panels'] = 'Painéis';
    if (payload['adbKey'] != null || payload['atvIdentity'] != null) {
      options['keys'] = 'Chaves dos controles';
    }
    return options;
  }

  Future<RestoreReport> restorePayload(
    Map<String, dynamic> payload, {
    Set<String>? only,
  }) async {
    bool includes(String id) => only == null || only.contains(id);
    final existing = await _tvs.load();
    final endpoints = <TvEndpoint>[];
    for (final item in _list(payload['endpoints'])) {
      final endpoint = TvEndpoint.tryFromJson(item);
      if (endpoint != null &&
          (includes('tv@${endpoint.host}') || includes(endpoint.id))) {
        endpoints.add(endpoint);
        if (includes('tv@${endpoint.host}') ||
            !existing.any((e) => e.id == endpoint.id)) {
          await _tvs.save(endpoint);
        }
      }
    }
    final names = payload['tvNames'];
    if (names is Map) {
      for (final entry in names.entries) {
        if (includes('tv@${entry.key}')) {
          await _tvs.renameHost('${entry.key}', '${entry.value}');
        }
      }
    }
    final selected = payload['selectedHost'];
    if (only == null && selected is String && selected.isNotEmpty) {
      await _tvs.selectHost(selected);
    }
    var panels = 0;
    for (final item in _list(payload['panels'])) {
      final panel = Panel.tryFromJson(item);
      if (includes('panels') && panel != null) {
        await _panels.save(panel);
        panels++;
      }
    }
    final key = payload['adbKey'];
    final hasKey = includes('keys') && key is String && key.isNotEmpty;
    if (hasKey) {
      await _store.write(_adbKey, key);
    }
    final atv = payload['atvIdentity'];
    if (includes('keys') && atv is String && atv.isNotEmpty) {
      await _store.write(_atvKey, atv);
    }

    final pending = await _pending();
    for (final kind in [AppKind.homecam, AppKind.firehome]) {
      final configs = payload[kind.name];
      if (configs is Map<String, dynamic>) {
        pending[kind.name] = {
          ...?pending[kind.name] as Map<String, dynamic>?,
          for (final entry in configs.entries)
            if (includes('${kind.name}@${entry.key}')) entry.key: entry.value,
        };
      }
    }
    await _store.write('restore_pending', jsonEncode(pending));
    final result = await retryPending(only: only);
    return RestoreReport(
      tvs: endpoints.map((e) => e.host).toSet().length,
      panels: panels,
      adbKey: hasKey,
      pushed: result.pushed,
      failed: result.failed,
    );
  }

  Future<Map<String, dynamic>> _pending() async {
    return jsonDecode(await _store.read('restore_pending') ?? '{}')
        as Map<String, dynamic>;
  }

  Future<List<String>> pendingNames() async {
    final pending = await _pending();
    return [
      for (final kind in pending.entries)
        for (final host in (kind.value as Map).keys) '${kind.key} · $host',
    ];
  }

  Future<({List<String> pushed, List<String> failed})> retryPending({
    Set<String>? only,
  }) async {
    final payload = await _pending();
    final endpoints = await _tvs.load();
    final pushed = <String>[];
    final failed = <String>[];
    Future<void> push(
      String label,
      AppKind kind,
      Object? configs,
      Future<void> Function(TvEndpoint endpoint, Map<String, dynamic> config)
      send,
    ) async {
      if (configs is! Map) {
        return;
      }
      for (final entry in configs.entries.toList()) {
        final host = '${entry.key}';
        if (only != null && !only.contains('${kind.name}@$host')) continue;
        final value = entry.value;
        TvEndpoint? endpoint;
        for (final e in endpoints) {
          if (e.kind == kind && e.host == host) {
            endpoint = e;
          }
        }
        final name = '$label · $host';
        if (endpoint == null || value is! Map<String, dynamic>) {
          failed.add(name);
          continue;
        }
        try {
          await send(endpoint, value);
        } on Object {
          failed.add(name);
          continue;
        }
        configs.remove(host);
        await _store.write('restore_pending', jsonEncode(payload));
        pushed.add(name);
      }
    }

    await push('HomeCam', AppKind.homecam, payload['homecam'], (
      e,
      config,
    ) async {
      await _services.cam(e).save(CamSettings.fromJson(config));
    });
    await push('FireHome', AppKind.firehome, payload['firehome'], (e, config) {
      return _services.firehome(e).save(config);
    });

    return (pushed: pushed, failed: failed);
  }

  List<Object?> _list(Object? raw) => raw is List ? raw : const [];

  Future<void> _try(Future<void> Function() body) async {
    try {
      await body();
    } on Object {
      // TV desligada: fica fora do backup (o resto continua valendo)
    }
  }
}
