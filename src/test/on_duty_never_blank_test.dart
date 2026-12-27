import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/today.dart';

/// A row that draws nothing hides the one fact the card exists for.
///
/// Root cause: `_doctorName` returned `d.name` for a doctor whose name is blank
/// and `null` for a slot whose doctor is not in the active department's list;
/// the row drew `name ?? ''`. Two different facts - an unnamed doctor and a post
/// held by someone this department does not know - both came out as an empty
/// line.
///
/// Affected: Today's On duty card, the screen he opens first. Measured on the
/// published build of 27 December: the rows showed the code and the clock and no
/// one's name.
void main() {
  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-blank',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: [6, 7],
        coverage: {
          1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A'],
        },
        shiftCodes: [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
        ],
        doctors: [
          Doctor(id: 'doc-named', name: 'Dr Named', targetShifts: 10),
          Doctor(id: 'doc-nameless', name: '', targetShifts: 10),
        ],
      );

  testWidgets('a nameless doctor is named by his id, not left blank',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    final config = department();
    final month = RosterEngine(config, seed: 202702).generate(2026, 12);
    final now = DateTime.now();
    final todayKey = dateKey(now);
    expect(month.days[todayKey], isNotNull,
        reason: 'the generated month has to have today in it');
    // Put the case the card has to survive on today's post: a doctor whose
    // name is blank. He used to draw an empty line.
    final posts = month.days[todayKey]!;
    expect(posts, isNotEmpty);
    month.days[todayKey] = [
      Slot(code: posts.first.code, doctorId: 'doc-nameless'),
      ...posts.skip(1),
    ];

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(
        home: Scaffold(
          body: TodayScreen(
            header: const SizedBox.shrink(),
            store: store,
            config: config,
            schedule: month,
            now: () => DateTime(now.year, now.month, now.day, 9, 0),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('doc-nameless'), findsWidgets,
        reason: 'the post names its holder by the id the month holds');
  });
}
