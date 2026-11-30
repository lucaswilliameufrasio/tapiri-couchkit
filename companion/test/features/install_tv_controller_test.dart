import 'package:flutter_test/flutter_test.dart';
import 'package:couchkit_remote/core/errors/app_exception.dart';
import 'package:couchkit_remote/data/models/app_kind.dart';
import 'package:couchkit_remote/data/secure_storage_service.dart';
import 'package:couchkit_remote/data/tv_adb.dart';
import 'package:couchkit_remote/data/tv_installer.dart';
import 'package:couchkit_remote/data/tv_repository.dart';
import 'package:couchkit_remote/features/tvinstall/install_tv_controller.dart';

class _Installer extends TvInstaller {
  _Installer() : super(TvAdb(MemoryStore()));
  final attempts = <List<String>>[];

  @override
  Future<List<TvApp>> available() async => tvApps.take(2).toList();

  @override
  Future<Map<String, String>> install(
    String host,
    List<TvApp> apps, {
    required InstallProgress onProgress,
    void Function()? onWaitingApproval,
    bool openFirst = false,
    String? token,
    Duration launchGap = Duration.zero,
    Duration retryGap = Duration.zero,
  }) async {
    attempts.add(apps.map((e) => e.id).toList());
    if (host == 'outra') throw const AdbException('Sem resposta');
    return attempts.length == 1 ? {'firehome': 'Falhou'} : {};
  }
}

class _Repository extends TvRepository {
  _Repository() : super(MemoryStore());
  @override
  Future<int> adopt(
    String host,
    String token, {
    int attempts = 15,
    Duration wait = Duration.zero,
    Map<AppKind, (int, int)>? ranges,
  }) async => 1;
}

void main() {
  test(
    'repete só as falhas para a mesma TV e descarta o pareamento anterior',
    () async {
      final installer = _Installer();
      final controller = InstallTvController(installer, _Repository());
      await controller.load();
      await controller.install('sala');
      expect(controller.paired, isTrue);
      await controller.install('outra', retryFailed: true);
      await controller.install('sala', retryFailed: true);
      expect(installer.attempts, [
        ['stickhub', 'firehome'],
        ['firehome'],
      ]);
      await controller.install('outra');
      expect(controller.error, 'Sem resposta');
      expect(controller.paired, isFalse);
    },
  );
}
