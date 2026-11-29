import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<(Process, int)> startFakeAdb(StringBuffer log) async {
  final process = await Process.start('python3', [
    '-u',
    '../tools/fake_adbd.py',
    '0',
  ]);
  final ready = Completer<int>();
  process.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen(
        (line) {
          log.writeln(line);
          if (!ready.isCompleted && line.startsWith('fake adbd em ')) {
            ready.complete(int.parse(line.split(' ').last));
          }
        },
        onDone: () {
          if (!ready.isCompleted) {
            ready.completeError(
              StateError('O adbd de teste encerrou antes de abrir a porta.'),
            );
          }
        },
      );
  try {
    return (process, await ready.future.timeout(const Duration(seconds: 10)));
  } catch (_) {
    process.kill();
    rethrow;
  }
}
