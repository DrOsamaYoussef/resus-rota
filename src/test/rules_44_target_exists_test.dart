// Rule 44's target, written down and checked by the engine's own validator.
//
// The gather pass leaves doctors at two switches on this fixture and the question
// is whether the month can hold one each. This test does not ask the engine for
// an arrangement: it BUILDS one, then asks the engine's own `validate` whether it
// is legal. If it is green the target exists and the pass is an incomplete
// search; if it is red the fixture cannot hold it and the pass is right to stop
// where it stops. The two answers lead to different work, which is why the month
// is written out here rather than argued about.
//
// The arrangement: two doctors on the even days and two on the odd ones, every
// doctor 7 nights then 7 days (or days then nights), and the turn from nights to
// days taken with a skipped day in between - which is what makes the night's
// 08:00 end and the next morning's 08:00 start 24 hours apart instead of zero.
// Dr One opens on nights, which is what the January tail in the fixture requires.
//
// NOT RUN: there is no Dart or Flutter toolchain in the lane this was written in.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/fairness_stages.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// The rules_44 fixture: two families, both covered every day, four doctors on
/// fourteen each, February 2027, and Dr One ended January on nights.
DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-target',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['D', 'N'],
        2: ['D', 'N'],
        3: ['D', 'N'],
        4: ['D', 'N'],
        5: ['D', 'N'],
        6: ['D', 'N'],
        7: ['D', 'N'],
      },
      shiftCodes: [
        ShiftCode(
            code: 'D',
            startMin: 8 * 60,
            endMin: 20 * 60,
            label: 'Day',
            distributable: true),
        ShiftCode(
            code: 'N',
            label: 'Night',
            startMin: 20 * 60,
            endMin: 8 * 60,
            night: true),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
        Doctor(id: 'doc-three', name: 'Dr Three', targetShifts: 14),
        Doctor(id: 'doc-four', name: 'Dr Four', targetShifts: 14),
      ],
    );

List<DateTime> _dates() => [
      for (var d = 1; d <= 28; d++) DateTime(2027, 2, d),
    ];

/// The month, written out. Before the turn the even days are Dr One on nights
/// and Dr Two on days, and the odd days are Dr Three on nights and Dr Four on
/// days; after it the two families swap for every one of them.
Map<String, List<Slot>> _target() {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 28; d++) {
    final key = dateKey(DateTime(2027, 2, d));
    final even = d.isEven;
    final beforeTurn = d <= 14;
    final nightId = even
        ? (beforeTurn ? 'doc-one' : 'doc-two')
        : (beforeTurn ? 'doc-three' : 'doc-four');
    final dayId = even
        ? (beforeTurn ? 'doc-two' : 'doc-one')
        : (beforeTurn ? 'doc-four' : 'doc-three');
    days[key] = [
      Slot(code: 'D', doctorId: dayId),
      Slot(code: 'N', doctorId: nightId),
    ];
  }
  return days;
}

/// The family switches, counted the way `analyse` counts them: walk the month in
/// order, skip the days he holds no code, and count a change of family against
/// the last family he worked.
int _switches(DepartmentConfig config, Map<String, List<Slot>> days,
    List<DateTime> dates, String doctorId) {
  var switches = 0;
  String? last;
  for (final date in dates) {
    final key = dateKey(date);
    final slot = (days[key] ?? const <Slot>[])
        .where((s) => s.doctorId == doctorId)
        .toList();
    if (slot.isEmpty) continue;
    final family = familyOf(config, slot.first.code);
    if (family == null) continue;
    if (last != null && last != family) switches++;
    last = family;
  }
  return switches;
}

void main() {
  test('the month rule 44 asks for exists on this fixture', () {
    final config = _department();
    final dates = _dates();
    final days = _target();

    // Every post is held, and held by one doctor: the cover is met before
    // anything about the families is claimed.
    for (final date in dates) {
      final key = dateKey(date);
      final slots = days[key]!;
      expect(slots.length, 2, reason: 'a day asks for a D and an N');
      expect(slots.where((s) => s.code == 'D').length, 1);
      expect(slots.where((s) => s.code == 'N').length, 1);
      final ids = slots.map((s) => s.doctorId).toList();
      expect(ids.toSet().length, 2, reason: 'two posts, two doctors');
    }

    // Every doctor at his number.
    final counts = <String, int>{};
    for (final date in dates) {
      for (final slot in days[dateKey(date)]!) {
        counts[slot.doctorId!] = (counts[slot.doctorId!] ?? 0) + 1;
      }
    }
    for (final doctor in config.doctors) {
      expect(counts[doctor.id], 14, reason: '${doctor.name} works his number');
    }

    // The engine's own hard-rule check, on the month as written. This is the
    // part that makes the test worth having: rest, the runs, leave, the allowed
    // codes and the numbers, judged by the code that judges a built month.
    final breaches = RosterEngine(config).validate(days, dates);
    expect(breaches, isEmpty,
        reason: 'the arrangement must be legal before it can be a target: '
            '$breaches');

    // And the rule 44 quantity: one stretch of each family per doctor.
    for (final doctor in config.doctors) {
      expect(_switches(config, days, dates, doctor.id), lessThanOrEqualTo(1),
          reason: '${doctor.name} should hold one stretch of each family');
    }

    // Dr One opens on nights, which is what the January tail requires: the
    // arrangement is not free to start him on days.
    String? opened;
    for (final date in dates) {
      final slot = days[dateKey(date)]!
          .where((s) => s.doctorId == 'doc-one')
          .toList();
      if (slot.isEmpty) continue;
      opened = slot.first.code;
      break;
    }
    expect(opened, isNotNull, reason: 'Dr One works some of the month');
    expect(familyOf(config, opened!), familyOf(config, 'N'),
        reason: 'Dr One opens the month on the family he ended January on');
  });
}
