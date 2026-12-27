import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/shell.dart';

/// The header's first icon promised a refresh and opened Backup & restore.
///
/// Root cause: the button was wired to `BackupRestorePage` while carrying
/// `Icons.settings_backup_restore`, an icon that reads as a refresh arrow. What
/// it affected: every screen of the shell - the same bar is drawn on Today,
/// Rota, Check, Month and Export - so a head pressing "refresh" on any of them
/// landed in a backup page and never re-read the device. The icon is a refresh
/// now, it re-reads the store, and Backup & restore keeps its own door in
/// Settings (his decision, 27 December).
void main() {
  testWidgets('the header refresh re-reads and says so', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveConfig(const DepartmentConfig(
      id: 'dept-refresh',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A']},
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
      ],
      doctors: [Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14)],
    ));

    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
        AppScope(store: store, child: const MaterialApp(home: HomeShell())));
    await tester.pumpAndSettle();

    final refresh = find.byKey(const Key('refresh'));
    expect(refresh, findsOneWidget, reason: 'the header carries a refresh');
    expect(find.byIcon(Icons.refresh), findsOneWidget);
    expect(find.byIcon(Icons.settings_backup_restore), findsNothing,
        reason: 'the backup icon is not in the header any more');

    await tester.tap(refresh);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Read again from this device.'), findsOneWidget,
        reason: 'a refresh that says nothing looks like a dead button');
  });
}
