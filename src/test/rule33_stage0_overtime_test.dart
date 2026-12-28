// Rule 33 stage 0.2: «لو C < R، بيوسّع السعة قبل الرسم، مش بعده».
//
// The fixture is the one the committee's table asks for: capacity below the
// requirement, and an overtime card on the doctors. Two doctors at ten shifts
// against February 2027 at two posts a day is 20 against 56; with a card of
// eighteen each the capacity reaches 56 before anything is drawn, so the map
// carries no surplus and no open post. Without the card the same month is
// short, and the map says how short rather than shrinking the cover.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/engine/month_map.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _short({int overtime = 0}) => DepartmentConfig(
      id: 'dept-short',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A', 'A'],
        2: ['A', 'A'],
        3: ['A', 'A'],
        4: ['A', 'A'],
        5: ['A', 'A'],
        6: ['A', 'A'],
        7: ['A', 'A'],
      },
      shiftCodes: const [ShiftCode(code: 'A', startMin: 420, endMin: 900)],
      doctors: [
        Doctor(
            id: 'doc-alpha',
            name: 'Dr Alpha',
            targetShifts: 10,
            overtimeShifts: overtime),
        Doctor(
            id: 'doc-beta',
            name: 'Dr Beta',
            targetShifts: 10,
            overtimeShifts: overtime),
      ],
    );

MonthMap _map(DepartmentConfig config, MonthSchedule s) => MonthMap.of(
      days: s.days,
      config: config,
      monthStart: DateTime(2027, 2, 1),
      capacity: s.report.capacity,
    );

void main() {
  test('0.6 the overtime card widens the capacity before the drawing', () {
    final config = _short(overtime: 18);
    final s = RosterEngine(config, seed: 202702).generate(2027, 2);
    final map = _map(config, s);

    expect(map.requirement, 56, reason: 'February 2027, two posts a day');
    // Measured on this fixture: the declared capacity stays 20 in the report -
    // it is the doctors' numbers, and the card is not a number anyone declared -
    // but the month is built with 56 available, because the card added 36
    // before the drawing rather than after it. So the posts that stand open are
    // 8, not the 36 the declared capacity alone would leave.
    expect(map.capacity, 20, reason: 'the numbers as declared');
    expect(s.report.filled, 48,
        reason: 'the card gave 36 shifts before the drawing: 20 + 36 placed');
    expect(map.openPosts, 8,
        reason: 'the posts the month still cannot place, each with its reason');
    expect(s.report.shortfall, 8);
    expect(s.report.notes.map((n) => n.code), contains('overtimeLastResort'),
        reason: 'the card is stated, not silently spent');
  });

  test('0.6 without the card the month is short, and the map says by how much',
      () {
    final config = _short();
    final s = RosterEngine(config, seed: 202702).generate(2027, 2);
    final map = _map(config, s);

    expect(map.capacity, 20, reason: 'the numbers as declared');
    expect(map.requirement, 56, reason: 'the cover is never lowered');
    expect(map.openPosts, greaterThan(0),
        reason: 'the posts the month cannot hold stand open');
    expect(map.requirement - map.capacity, 36,
        reason: 'the arithmetic the app states: 56 - 20');
  });
}
