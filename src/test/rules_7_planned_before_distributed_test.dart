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


/// The same January with a different capacity: two doctors at nothing each, and
/// three doctors with room to spare. The cover never moves; only what the
/// distribution can reach does.
DepartmentConfig _withCapacity(List<Doctor> doctors) => DepartmentConfig(
      id: 'dept-cap',
      name: 'Emergency Department',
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
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day'),
      ],
      doctors: doctors,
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

  // ---- Added 29 December 2026 on 9ba5cc7 by the build lane. ----
  //
  // The warden's reading, 29 December: the tests above prove the month keeps
  // the size the cover asks for. They do not prove the ORDER - that the plan is
  // worked out first and the distribution is run over it. The order shows as an
  // independence: the plan's requirement is the cover in a month nobody can
  // carry, a month nobody can carry at all, and a month with room to spare,
  // while what gets placed moves with the capacity and never past the plan.

  test('the plan is the cover in every month, and the fill only moves inside it',
      () {
    final short = RosterEngine(
            _withCapacity(const [
              Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 10),
              Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 10),
            ]),
            seed: 202701)
        .generate(2027, 1);

    final none = RosterEngine(
            _withCapacity(const [
              Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 0),
              Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 0),
            ]),
            seed: 202701)
        .generate(2027, 1);

    final roomy = RosterEngine(
            _withCapacity(const [
              Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 30),
              Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 30),
              Doctor(id: 'doc-three', name: 'Dr Three', targetShifts: 30),
            ]),
            seed: 202701)
        .generate(2027, 1);

    int posts(MonthSchedule s) {
      var n = 0;
      for (final slots in s.days.values) {
        n += slots.length;
      }
      return n;
    }

    int placed(MonthSchedule s) {
      var n = 0;
      for (final slots in s.days.values) {
        for (final slot in slots) {
          if (slot.doctorId != null) n++;
        }
      }
      return n;
    }

    for (final entry in {'20': short, '0': none, '90': roomy}.entries) {
      final s = entry.value;
      final capacity = int.parse(entry.key);

      // The requirement is the cover, and it is the same 31 in all three
      // months: nothing the distribution did reached back and changed it.
      expect(s.report.baseRequirement, 31,
          reason: 'capacity ${entry.key}: the requirement is the cover, worked '
              'out before anything was distributed');
      expect(s.report.capacity, capacity,
          reason: "capacity ${entry.key}: capacity is the doctors' own numbers");
      expect(s.report.shortfall, capacity >= 31 ? 0 : 31 - capacity,
          reason: 'capacity ${entry.key}: the gap between the two is stated, and '
              "it is the plan's own arithmetic");

      // The plan made the cover's posts first. A month with room to spare also
      // plans surplus above the cover (rule 11), so the count is a floor here,
      // and exactly 31 where no surplus is possible.
      expect(posts(s), greaterThanOrEqualTo(31),
          reason: 'capacity ${entry.key}: the plan made at least the cover');
      if (capacity <= 31) {
        expect(posts(s), 31,
            reason: 'capacity ${entry.key}: with no capacity above the cover '
                'there is no surplus, and the month is exactly the plan');
      }

      // And the distribution stayed inside the plan: it never placed a post the
      // plan did not make, and never more than the plan said could be filled.
      expect(placed(s), lessThanOrEqualTo(posts(s)),
          reason: 'capacity ${entry.key}: the fill cannot place a post the plan '
              'did not make');
      expect(placed(s), lessThanOrEqualTo(capacity),
          reason: 'capacity ${entry.key}: the fill cannot place more than the '
              "plan's capacity");
    }

    expect(placed(short), 20,
        reason: 'the plan is 31 posts, the capacity fills 20 of them');
    expect(placed(none), 0,
        reason: 'no capacity fills nothing, and the month still plans its 31');
    expect(placed(roomy), posts(roomy),
        reason: 'room to spare fills the whole plan, surplus included');
  });

}
