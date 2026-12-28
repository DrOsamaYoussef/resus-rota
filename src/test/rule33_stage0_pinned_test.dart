// Rule 33 stage 0: the pinned layer, and the clause «مثبت فوق نصاب صاحبه = فشل».
//
// The map carries three layers, and the first is the post the head fixed to a
// doctor by hand. It is not the pass's to move, so it must show as pinned and
// not as an ordinary cover post - a map that called it base would let the
// drawing think it had a free post where the department had already decided.
//
// Measured on this fixture: doc-a is pinned to three days against a number of
// one, and the month places all three. The overage is NOT stated in his name -
// the only trace is an overtime note - which is the defect the clause names and
// is reported rather than asserted green here.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/engine/month_map.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _pinned() => DepartmentConfig(
      id: 'dept-pin',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: const [ShiftCode(code: 'A', startMin: 420, endMin: 900)],
      doctors: const [
        Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 1, pins: [
          Pin(date: '2027-02-02', code: 'A'),
          Pin(date: '2027-02-03', code: 'A'),
          Pin(date: '2027-02-04', code: 'A'),
        ]),
        Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 5),
      ],
    );

void main() {
  test('0.4 a pinned post is the pinned layer of the map, not a cover post',
      () {
    final config = _pinned();
    final s = RosterEngine(config, seed: 202702).generate(2027, 2);
    final map = MonthMap.of(
        days: s.days, config: config, monthStart: DateTime(2027, 2, 1));

    expect(map.pinnedPosts, 3,
        reason: 'the head pinned three posts and the map says so');
    for (final key in ['2027-02-02', '2027-02-03', '2027-02-04']) {
      final cell = map.cells.firstWhere((c) => c.dateKey == key && c.code == 'A');
      expect(cell.pinnedPosts, 1, reason: '$key is pinned to doc-a');
      expect(cell.posts.first.doctorId, 'doc-a');
      expect(cell.posts.first.layer, MapLayer.pinned);
    }

    // The three pins are his commitment, so all three are placed although his
    // number is one - and the two that take him above it are stated in his
    // name: the day, the code, the difference, and who carries it.
    final over = s.report.notes.where((n) => n.code == 'pinAboveNumber');
    expect(over, hasLength(2),
        reason: 'two pins past a number of one');
    expect(over.map((n) => n.params['doctor']).toSet(), {'doc-a'});
    expect(over.map((n) => n.params['over']).toList(), [1, 2]);
    expect(over.every((n) => n.params['carriedBy'] == 'the head'), isTrue);
    expect(over.map((n) => n.params['date']).toList(),
        ['2027-02-03', '2027-02-04']);
    expect(s.report.notes.where((n) => n.code == 'overtimeLastResort'), isEmpty,
        reason: 'a pin is not overtime: the overtime note may not claim it');
  });
}
