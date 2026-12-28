// His decision of 28 December 2026, 07:00: a new shift code starts open for the
// surplus, and a stored department keeps the value it saved.
//
// The default was closed, and a department that never touched the switch kept a
// cover-only month: measured on eight doctors at eighteen, 93 of 144 posts
// placed and all eight finishing under their number, with nothing on the screen
// saying why. The switch now starts open for the new code; the saved settings of
// an existing department are read as they were written, so no month changes
// under a head who never chose this.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department({required bool distributable}) => DepartmentConfig(
      id: 'dept-new-code',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A', 'B', 'C'], 2: ['A', 'B', 'C'], 3: ['A', 'B', 'C'],
        4: ['A', 'B', 'C'], 5: ['A', 'B', 'C'], 6: ['A', 'B', 'C'],
        7: ['A', 'B', 'C'],
      },
      shiftCodes: [
        for (final c in ['A', 'B', 'C'])
          ShiftCode(
            code: c,
            startMin: c == 'A' ? 420 : (c == 'B' ? 900 : 1380),
            endMin: c == 'A' ? 900 : (c == 'B' ? 1380 : 420),
            label: c,
            distributable: distributable,
          ),
      ],
      doctors: [
        for (var i = 0; i < 8; i++)
          Doctor(id: 'doc-${i + 1}', name: 'Dr ${i + 1}', targetShifts: 18),
      ],
    );

int _placed(MonthSchedule s) => s.days.values
    .fold<int>(0, (a, slots) => a + slots.where((x) => x.doctorId != null).length);

void main() {
  test('a code built now starts distributable, and its month places its '
      'capacity', () {
    const fresh = ShiftCode(
        code: 'A', startMin: 420, endMin: 900, label: 'Day');
    expect(fresh.distributable, isTrue,
        reason: 'his decision: the new code starts open');

    final schedule =
        RosterEngine(_department(distributable: fresh.distributable), seed: 7)
            .generate(2027, 1);
    expect(_placed(schedule), 144,
        reason: 'eight doctors at eighteen place all 144 posts, cover and '
            'surplus together');
  });

  test('a saved department keeps the flag it stored, closed or open', () {
    // The settings a department wrote before the default changed: the flag is
    // in the JSON, and it is what the department chose.
    final saved = ShiftCode.fromJson(const {
      'code': 'C',
      'start': '23:00',
      'end': '07:00',
      'night': true,
      'distributable': false,
    });
    expect(saved.distributable, isFalse,
        reason: 'no migration: a stored value is the department\'s, not a '
            'default');

    // And a record written before the flag existed reads as closed, so old
    // settings do not change under a head who never chose this.
    final older = ShiftCode.fromJson(const {
      'code': 'C',
      'start': '23:00',
      'end': '07:00',
    });
    expect(older.distributable, isFalse);

    final schedule =
        RosterEngine(_department(distributable: false), seed: 7).generate(2027, 1);
    expect(_placed(schedule), 93,
        reason: 'the closed department keeps the month it had: the cover only');
  });
}
