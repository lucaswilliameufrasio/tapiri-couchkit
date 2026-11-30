import 'dart:typed_data';

import 'package:couchkit_remote/data/backup/backup_service.dart';
import 'package:couchkit_remote/features/backup/backup_page.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// O adaptador base lança erro quando a plataforma não fornece o seletor.
class _UnavailablePicker extends FilePickerPlatform {}

class _Backup extends Fake implements BackupService {
  @override
  Future<List<String>> pendingNames() async => [];

  @override
  Future<Uint8List> export(
    String password, {
    void Function(List<String>)? onCoverage,
  }) async => Uint8List(8);
}

void main() {
  testWidgets('falhas no seletor permitem repetir e não confirmam gravação', (
    tester,
  ) async {
    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _UnavailablePicker();
    addTearDown(() => FilePickerPlatform.instance = previous);
    await tester.pumpWidget(MaterialApp(home: BackupPage(service: _Backup())));
    await tester.tap(find.text('Escolher arquivo'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Algo deu errado'), findsOneWidget);
    await tester.tap(find.text('Criar backup'));
    await tester.pumpAndSettle();
    for (final field in find.byType(TextField).evaluate().toList()) {
      await tester.enterText(find.byWidget(field.widget), '12345678');
    }
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Backup salvo'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Criar backup'),
          )
          .onPressed,
      isNotNull,
    );
  });
}
