// Rule 23 is the doctors and their numbers; rule 32 sets the month's size. The
// check compared the sum of the numbers with the department's COVER instead of
// the posts the month holds, so a month that carried its surplus - 144 posts for
// eight doctors at eighteen - was reported as "the 8 numbers add up to 144 and
// the month holds 129 posts" and named a breach no arrangement could clear.
//
// After the fix the same month is clean, and a month that really cannot hold the
// numbers still says so, with the two numbers that disagree.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

DepartmentConfig _department({required bool distributable}) => DepartmentConfig(
      id: 'dept-rule23',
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
  test('a month that holds its surplus is not told its numbers do not fit', () {
    final config = _department(distributable: true);
    final schedule = RosterEngine(config, seed: 7).generate(2027, 1);
    final report = Validator(config).run(schedule);

    final rule23 = report.rules.firstWhere((r) => r.rule == 23);
    expect(rule23.breaches, isEmpty,
        reason: 'the month holds 144 posts for 144 of numbers - there is '
            'nothing here for rule 23 to report');
  });

  test('a month that cannot hold them still says so, with both numbers', () {
    // No code takes a surplus, so the month holds the cover alone.
    final config = _department(distributable: false);
    final schedule = RosterEngine(config, seed: 7).generate(2027, 1);
    final report = Validator(config).run(schedule);

    final rule23 = report.rules.firstWhere((r) => r.rule == 23);
    expect(rule23.breaches, isNotEmpty);
    expect(rule23.breaches.first.detail, contains('93'),
        reason: 'the month holds 93 posts, which is the number a head has to '
            'see beside the 144 the doctors ask for');
  });
}
