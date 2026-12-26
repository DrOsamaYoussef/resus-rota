// Rule 7: a month is planned before it is distributed. The size of the month is
// worked out first - capacity against requirement - and only then is the
// distribution run over it.
//
// The assertion that fails if the order is reversed: a month whose capacity is
// below its cover. If the plan comes first, the month is still the size the
// cover asks for and the gap is stated; if the distribution came first, the
// month would quietly shrink to what the doctors can carry, and nothing would
// say a post was missing.
//
// So: 31 posts of cover against 20 shifts of capacity, generated for real, and
// the month must still hold 31 posts with 11 of them empty and the report
// stating the shortfall. The empty posts are the point - a month that drops
// them looks finished.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// January 2027: one post every day, two doctors at ten shifts each. Cover 31,
/// capacity 20, so the month cannot be carried and the plan has to say so.
DepartmentConfig _short() => const DepartmentConfig(
      id: 'dept-short',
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
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day'),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 10),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 10),
      ],
    );

void main() {
  test('the month is the size the cover asks for, not the size capacity allows',
      () {
    final schedule = RosterEngine(_short(), seed: 202701).generate(2027, 1);
    final report = schedule.report;

    // 31 days in January, one post each.
    expect(schedule.days.length, 31);
    var posts = 0;
    for (final slots in schedule.days.values) {
      posts += slots.length;
    }
    expect(posts, 31,
        reason: 'the plan is the cover: a month that shrank to capacity would '
            'hold 20 posts and look finished');

    expect(report.baseRequirement, 31,
        reason: 'the requirement is the cover, worked out before anything was '
            'distributed');
    expect(report.capacity, 20,
        reason: "capacity is the doctors' own numbers, not the cover");
    expect(report.shortfall, 11,
        reason: 'the gap between the two is stated as its own number');
  });

  test('the posts nobody can carry are empty and named, not removed', () {
    final schedule = RosterEngine(_short(), seed: 202701).generate(2027, 1);

    var empty = 0;
    for (final slots in schedule.days.values) {
      for (final slot in slots) {
        if (slot.doctorId == null) empty++;
      }
    }
    expect(empty, 11,
        reason: 'the eleven shifts capacity cannot reach are still in the '
            'month, unfilled: they are what the head has to decide about');
  });
}
