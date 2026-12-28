// Rule 10: a technical boundary is not a rule. When the calendar cannot hold
// the numbers, the app states the arithmetic - how many shifts it can place and
// how many it cannot - and does not turn that boundary into a rule or a smaller
// minimum.
//
// The case: the doctors' own numbers add up to more shifts than the month has
// posts for. February 2027 has 28 days and one post a day, so 28 posts; two
// doctors at 20 each is a capacity of 40. The twelve shifts the month cannot
// carry are stated - as a surplus, as the part of it that could not be placed,
// and as a note - and the month is not enlarged to 40 posts and the numbers are
// not quietly reduced to 28.
//
// A test that only checked the note would pass on a month that had also grown
// twelve posts to absorb them, so the post count and the settings are asserted
// beside it.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _overstaffed() => const DepartmentConfig(
      id: 'dept-over',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      // Not distributable and no surplus order: nothing can be placed beyond
      // the cover, so the whole surplus is unplaceable and the arithmetic has
      // to be stated rather than worked around.
      // AMENDED 28 December 2026: `distributable` now starts true for a new
      // code (his product decision of 28 December: «ينزل مفتوح افتراضي»), so
      // the fixture states what its own comment already meant - this code
      // carries no surplus. Without the line the twelve shifts were placed and
      // the month grew to 40 posts, which is the exact thing this test forbids.
      shiftCodes: [
        ShiftCode(
            code: 'A',
            startMin: 7 * 60,
            endMin: 15 * 60,
            label: 'Day',
            distributable: false),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 20),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 20),
      ],
    );

void main() {
  test('the shifts the month cannot hold are stated, not absorbed', () {
    final config = _overstaffed();
    final schedule = RosterEngine(config, seed: 202702).generate(2027, 2);
    final report = schedule.report;

    var posts = 0;
    for (final slots in schedule.days.values) {
      posts += slots.length;
    }
    expect(posts, 28,
        reason: 'February has 28 posts: the month is not enlarged to carry the '
            'twelve shifts it cannot hold');

    expect(report.capacity, 40,
        reason: 'capacity is the numbers the doctors were given');
    expect(report.baseRequirement, 28, reason: 'the cover the panel set');
    expect(report.surplus, 12,
        reason: 'the arithmetic: twelve more shifts than the month has posts');
    expect(report.surplusUnplaced, 12,
        reason: 'with nothing distributable, none of the twelve can be placed, '
            'and the number says so');

    final note = report.notes.where((n) => n.code == 'shortOfNumbers');
    expect(note, isNotEmpty,
        reason: 'the boundary reaches the screen as a number, not as silence');
    expect(note.first.params['value'], 12);
  });

  test('the numbers are not reduced to fit the month', () {
    final config = _overstaffed();
    final schedule = RosterEngine(config, seed: 202702).generate(2027, 2);

    // The rule's other half: a boundary is not a reason to change a rule or a
    // number. Each doctor keeps the number he was given.
    expect(schedule.report.targets['doc-one'], 20);
    expect(schedule.report.targets['doc-two'], 20);

    // And the cover the department set is untouched: one post a day, not two
    // to make the twelve fit.
    for (final entry in config.coverage.entries) {
      expect(entry.value.length, 1,
          reason: 'the department still asks for one post on weekday '
              '${entry.key}');
    }
  });
}
