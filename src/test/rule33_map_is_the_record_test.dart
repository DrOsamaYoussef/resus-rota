// Rule 33 stage 0: the map is the record of the month, not a picture of it.
//
// «الخريطة المفروض أولوية، دي اللي التطبيق قايم عليها» - and «ولو لقيت حاجة في
// الكود بتحط بوست مش موجود في الخريطة، دي غلطة تتقال مش تتصلح في السكوت».
//
// So this test walks the month's own grid and the map the month was built from,
// day by day and code by code, and requires them to be the same posts with the
// same doctors. It is the invariant the rebuild stands on: the day table is a
// reading of the map, and anything the engine adds goes through it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/engine/month_map.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Alpha',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A', 'A', 'B*'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true),
      ],
      doctors: const [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 20),
        Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 20),
      ],
    );

DepartmentConfig _roomOnMonday() => DepartmentConfig(
      id: 'dept-ex',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A', 'A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true),
      ],
      doctors: const [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 14),
        Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 14),
        Doctor(id: 'doc-gamma', name: 'Dr Gamma', targetShifts: 14),
      ],
    );

void _samePosts(String name, DepartmentConfig config, int seed) {
  final s = RosterEngine(config, seed: seed).generate(2027, 2);
  final map = s.map;
  expect(map, isA<MonthMap>(),
      reason: '$name: the month must carry the drawing it was built from');
  final m = map as MonthMap;

  var slots = 0;
  for (final entry in s.days.entries) {
    slots += entry.value.length;
    for (final code in {for (final slot in entry.value) slot.code}) {
      final inMonth = [
        for (final slot in entry.value)
          if (slot.code == code) slot.doctorId
      ];
      final inMap = [
        for (final cell in m.cells)
          if (cell.dateKey == entry.key && cell.code == code)
            for (final post in cell.posts) post.doctorId
      ];
      expect(inMap, inMonth,
          reason: '$name: ${entry.key} $code is ${inMonth.length} posts in the '
              'month and ${inMap.length} in the map, with different doctors');
    }
  }
  expect(m.posts, slots,
      reason: '$name: every post in the month is a post in the map');
}

void main() {
  test('every post in the month is a post in the map, with the same doctor',
      () {
    _samePosts('_department', _department(), 202702);
    _samePosts('_departmentRoomOnMonday', _roomOnMonday(), 202702);
  });
}
