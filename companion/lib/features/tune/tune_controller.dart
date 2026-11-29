import 'package:flutter/foundation.dart';

import 'dart:convert';

import 'package:couchkit_remote/data/secure_storage_service.dart';

import 'package:couchkit_remote/core/errors/app_exception.dart';
import 'package:couchkit_remote/data/adb/adb_connection.dart';
import 'package:couchkit_remote/data/tune_profiles.dart';
import 'package:couchkit_remote/data/tv_adb.dart';

enum TuneState { idle, connecting, waiting, ready, running, failed }

/// Fala ADB direto do celular com a TV: cada acao abre a sessao, roda e
/// fecha, para nao prender o adbd (que aceita um cliente por vez).
class TuneController extends ChangeNotifier {
  TuneController(this._adb, this.host, {KeyValueStore? store})
    : _store = store ?? SecureStorageService();

  final KeyValueStore _store;
  final TvAdb _adb;
  final String host;

  TuneState state = TuneState.idle;
  String? model;
  String? error;
  String? runningId;
  int done = 0;
  int total = 0;
  String? lastDone;

  bool get busy =>
      state == TuneState.connecting ||
      state == TuneState.waiting ||
      state == TuneState.running;

  /// Confirma que a TV aceita o celular (1a vez: aprovar na TV).
  Future<void> connect() async {
    await _session((connection) async {
      model = (await connection.shell('getprop ro.product.model')).trim();
      state = TuneState.ready;
    });
  }

  Future<void> run(TuneProfile profile, {bool undo = false}) async {
    await _session((connection) async {
      var commands = undo ? profile.undo : profile.apply;
      String? snapshotKey;
      if (profile.id == 'debloat') {
        final serial = (await connection.shell('getprop ro.serialno')).trim();
        if (serial.isEmpty) {
          throw const AdbException('Não consegui identificar esta TV.');
        }
        snapshotKey = 'debloat_$serial';
        final saved = jsonDecode(
          await _store.read(snapshotKey) ?? '{}',
        ) as Map<String, dynamic>;
        if (undo) {
          if (saved.isEmpty) {
            throw const AdbException(
              'Nenhum debloat salvo para desfazer nesta TV.',
            );
          }
          commands = [
            for (final pkg in debloatPackages)
              if (saved.containsKey(pkg))
                'pm ${saved[pkg] == 0 ? 'default-state' : 'enable'} --user 0 $pkg',
          ];
        } else {
          final changes = <String>[];
          for (final pkg in debloatPackages) {
            final cmd = 'pm disable-user --user 0 $pkg';
            if (!commands.contains(cmd)) {
              continue;
            }
            final info = await connection.shell('dumpsys package $pkg');
            final state = RegExp(r'User 0:[^\n]* enabled=([01])\b')
                .firstMatch(info);
            if (state != null) {
              saved.putIfAbsent(pkg, () => int.parse(state.group(1)!));
              changes.add(cmd);
            }
          }
          commands = changes;
          await _store.write(snapshotKey, jsonEncode(saved));
        }
      }
      state = TuneState.running;
      runningId = profile.id;
      done = 0;
      total = commands.length;
      notifyListeners();
      for (final command in commands) {
        final output = await connection.shell(command);
        if (profile.id == 'debloat' && !output.contains('new state:')) {
          throw const AdbException(
            'A TV não confirmou o ajuste. O estado original foi preservado para desfazer.',
          );
        }
        done++;
        notifyListeners();
      }
      if (undo && snapshotKey != null) {
        await _store.delete(snapshotKey);
      }
      lastDone = profile.id;
      state = TuneState.ready;
    });
    runningId = null;
    notifyListeners();
  }

  Future<Map<String, String>> previewDebloat() async {
    final result = <String, String>{};
    await _session((connection) async {
      final active = (await connection.shell('pm list packages -e --user 0'))
          .split(RegExp(r'\s+'))
          .toSet();
      final disabled = (await connection.shell('pm list packages -d --user 0'))
          .split(RegExp(r'\s+'))
          .toSet();
      for (final pkg in debloatPackages) {
        result[pkg] = active.contains('package:$pkg')
            ? 'Ativo'
            : disabled.contains('package:$pkg')
            ? 'Desativado'
            : 'Ausente';
      }
      state = TuneState.ready;
    });
    return result;
  }

  Future<void> _session(
    Future<void> Function(AdbConnection connection) body,
  ) async {
    if (busy) {
      return;
    }
    error = null;
    state = TuneState.connecting;
    lastDone = null;
    notifyListeners();
    AdbConnection? connection;
    try {
      connection = await _adb.open(
        host,
        onWaitingApproval: () {
          state = TuneState.waiting;
          notifyListeners();
        },
      );
      await body(connection);
    } on AdbException catch (e) {
      error = e.message;
      state = TuneState.failed;
    } catch (e) {
      error = '$e';
      state = TuneState.failed;
    } finally {
      await connection?.close();
    }
    notifyListeners();
  }
}
