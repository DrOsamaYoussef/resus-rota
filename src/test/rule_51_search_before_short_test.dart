// Rule 51: the search before a month is declared short.
//
// The rule, as the document states it (1.20 and 1.22 carry the same text):
// before a number is dropped or a rest is broken the algorithm exhausts the
// solutions - it redistributes on a different block order, swaps between two
// doctors, and retries with a different number of blocks - and if it still finds
// no valid month, the month is reported short and says what stopped the
// solution: rest, blocks, or no day the doctor could take.
//
// What this file measures, on a month that cannot possibly meet its numbers:
//   * the number of distinct arrangements the search walked, and that the open
//     posts were counted - never a month declared short by a search that tried
//     one arrangement;
//   * that every open post carries a reason, and that the reason is one of the
//     three the rule names.
// What it does not measure: which of the three moves a given attempt made. The
// attempt loop varies the day order and the block bias, and the swap between two
// doctors lives in the repair pass; neither is recorded per attempt, so a test
// asserting "a swap was tried" would be asserting a counter that does not exist.
//
// Written 27 December 2026 on branch rule36-share, for the rule-numbered suite.

import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _impossible() => DepartmentConfig(
      id: 'dept-rule51',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: {
        for (var weekday = 1; weekday <= 7; weekday++) weekday: const ['A', 'N'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 8 * 60, endMin: 20 * 60, label: 'Day', distributable: true),
        ShiftCode(code: 'N', label: 'Night', startMin: 20 * 60, endMin: 8 * 60, night: true),
      ],
      doctors: [
        for (var i = 1; i <= 2; i++)
          Doctor(id: 'd$i', name: 'Dr $i', targetShifts: 3),
      ],
    );

void main() {
  test('rule 51: a month that cannot meet its numbers records the attempts and names what stopped it', () {
    // Two posts a day for 28 days is 56; two doctors at three shifts each is a
    // capacity of 6. The month cannot be filled by any arrangement, so the
    // search must exhaust its attempts and then say why each post is open.
    final department = _impossible();
    final month = RosterEngine(department, seed: 5101).generate(2027, 2);
    final report = month.report;

    final tried = report.notes.where((n) => n.code == 'arrangementsTried').toList();
    expect(tried, hasLength(1),
        reason: 'a short month records the arrangements it tried, once');
    final value = tried.single.params['value'];
    final open = tried.single.params['open'];
    expect(value, isA<int>(),
        reason: 'value is how many distinct arrangements the search walked');
    final arrangements = value as int;
    expect(arrangements, greaterThanOrEqualTo(3),
        reason: 'the rule asks for more than one arrangement, and the first three '
            'attempts are the three walks; this search walked $arrangements');
    expect(open, greaterThan(0),
        reason: 'the same note carries how many posts stayed open');

    final openNotes = report.notes.where((n) => n.code == 'unfilledPost').toList();
    expect(openNotes, isNotEmpty,
        reason: 'a post is never left open without the reason it is open');

    const named = {openForRest, openForBlocks, openForNoDay};
    final reasons = openNotes.map((n) => '${n.params['reason']}').toSet();
    final unknown = reasons.difference(named);
    expect(unknown, isEmpty,
        reason: 'the rule names three reasons - rest, blocks, no valid day - and '
            'the report used these: ${reasons.join(", ")}');
    expect(openNotes.length, open,
        reason: 'every open post is named once: ${openNotes.length} notes against '
            'open $open');
  });
}
