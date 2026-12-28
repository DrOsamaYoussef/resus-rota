// Rule 33 item 1 and setting S37: a shift code not marked distributable takes no
// surplus. When no code is marked, the surplus cannot be placed at all - and the
// month used to say only that capacity went unspent, never why. A head reading
// "eight doctors under their number" needs the one fact that explains it.
//
// Measured on a department of eight at eighteen, three posts a day: with no code
// marked, 93 of 144 posts placed, the surplus 0 of 51, all eight doctors at 11-12
// of 18. With every code marked, 144 of 144 and every doctor at exactly 18.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department({required bool distributable}) => DepartmentConfig(
      id: 'dept-s37',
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

void main() {
  test('a month that cannot place its surplus names the switch that stopped it',
      () {
    final schedule =
        RosterEngine(_department(distributable: false), seed: 7).generate(2027, 1);

    final note = schedule.report.notes
        .where((n) => n.code == 'surplusNoDistributableCode')
        .toList();
    expect(note, hasLength(1),
        reason: 'the month has 51 surplus posts it cannot place, and the report '
            'has to say why, not only that capacity went unspent');
    expect(note.single.params['surplus'], 51);
    expect(note.single.params['doctors'], 8,
        reason: 'every one of the eight ended under his number');
  });

  test('and stays quiet when a code is marked, because nothing stopped it', () {
    final schedule =
        RosterEngine(_department(distributable: true), seed: 7).generate(2027, 1);

    expect(
        schedule.report.notes
            .where((n) => n.code == 'surplusNoDistributableCode'),
        isEmpty);
    expect(schedule.report.surplusUnplaced, 0);
  });
}
