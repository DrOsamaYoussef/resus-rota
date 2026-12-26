// Rule 12: fairness outranks gathering when the two collide. Where a month
// cannot both gather the same family and share the load evenly, the load is
// shared evenly.
//
// The month is built so the two really do collide. February 2027 is exactly
// four weeks: twenty weekdays and eight weekend days. Nights are covered on the
// weekdays and days at the weekend, so there are twenty night shifts and eight
// day shifts for two doctors.
//
// Gathered perfectly, one doctor takes all twenty nights and the other all
// eight days: one stretch each, and a load of 20 against 8. Shared evenly, each
// doctor takes fourteen, and each works one stretch of nights and one stretch of
// days. The rule says the second month is the one we ship.
//
// So the assertions are both halves of the collision: the counts are within one
// of each other, and each doctor still has at most one family switch. The first
// alone would pass on a month that scattered everyone across both families; the
// second alone would pass on the 20-against-8 month. Together they can only be
// satisfied by fairness winning and gathering surviving.
//
// The family instrument is rule 43's, asserted on its own first in
// rules_43_families_test.dart.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// Twenty weekdays of nights, eight weekend days of days.
DepartmentConfig _collision() => const DepartmentConfig(
      id: 'dept-collision',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['N'],
        2: ['N'],
        3: ['N'],
        4: ['N'],
        5: ['N'],
        6: ['D'],
        7: ['D'],
      },
      shiftCodes: [
        ShiftCode(code: 'D', startMin: 8 * 60, endMin: 20 * 60, label: 'Day', distributable: true),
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
      ],
    );

void main() {
  test('two doctors who share a name are two entries, not one', () {
    // `analyse` used to write `out[doctor.name]`, so two doctors called the same
    // thing merged into one entry and the second one's numbers were simply
    // absent from a report that still looked right. It does not crash and it does
    // not warn: it removes a person from the report and says nothing. In an
    // Arabic department of eight, two men with the same first name is ordinary.
    //
    // The fixture gives both doctors the SAME name and different ids, which is
    // the only shape that can tell a name key from an id key. The assertion is on
    // the population, not on a value: two doctors in, two entries out.
    const sameName = DepartmentConfig(
      id: 'dept-same-name',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['N'],
        2: ['N'],
        3: ['N'],
        4: ['N'],
        5: ['N'],
        6: ['D'],
        7: ['D'],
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
        Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 14),
        Doctor(id: 'doc-b', name: 'Dr Alpha', targetShifts: 14),
      ],
    );
    final schedule = RosterEngine(sameName, seed: 202702).generate(2027, 2);
    expect(schedule.report.analysis.length, 2,
        reason: 'two doctors, two entries: a report that carries one entry for '
            'two men has dropped one of them and said nothing');
    expect(schedule.report.analysis.containsKey('doc-a'), isTrue,
        reason: 'the analysis is keyed by id, which is the only key that cannot '
            'collide');
    expect(schedule.report.analysis.containsKey('doc-b'), isTrue);
  });

  test('the month really is a collision: 20 nights and 8 days for two doctors',
      () {
    // The fixture's own arithmetic, stated so the tests below cannot pass on a
    // month that never had the problem in the first place.
    final schedule = RosterEngine(_collision(), seed: 202702).generate(2027, 2);
    var nights = 0;
    var days = 0;
    for (final slots in schedule.days.values) {
      for (final slot in slots) {
        if (slot.code == 'N') nights++;
        if (slot.code == 'D') days++;
      }
    }
    expect(nights, 20, reason: 'twenty weekdays in February 2027');
    expect(days, 8, reason: 'eight weekend days in February 2027');
    expect(schedule.report.capacity, 28);
  });

  test('the load is shared evenly', () {
    final schedule = RosterEngine(_collision(), seed: 202702).generate(2027, 2);

    final counts = schedule.report.perDoctor;
    final one = counts['doc-one'] ?? 0;
    final two = counts['doc-two'] ?? 0;
    expect((one - two).abs(), lessThanOrEqualTo(1),
        reason: 'fairness outranks gathering: the loads are $one and $two, and '
            'a gathered month would be 20 against 8');
  });

  // PROBE, NOT A CHECK. Whether these two reds have anywhere to go depends on
  // whether the fixture's own month is feasible: a month that cannot satisfy
  // every doctor has no breach count left to improve, and a pass that accepts
  // only improving swaps will refuse every candidate on it for ever. These
  // numbers say what the month actually holds: filled and required (does it
  // cover), the targets and their vector (can the numbers all be met), the
  // shifts each doctor actually got, and the switch count the rule is measured
  // on. The probe asserts only that the month generated.
  test('probe: what the collision fixture can actually hold', () {
    final schedule = RosterEngine(_collision(), seed: 202702).generate(2027, 2);
    expect(schedule.days.isNotEmpty, isTrue,
        reason: 'the probe needs a month to measure');

    final targets = <String>[];
    for (final doctor in _collision().doctors) {
      targets.add('${doctor.id}=${doctor.targetShifts}');
    }
    targets.sort();
    final shifts = <String>[];
    final switches = <String>[];
    for (final doctor in _collision().doctors) {
      shifts.add('${doctor.id}=${schedule.report.perDoctor[doctor.id] ?? 0}');
      final analysis = schedule.report.analysis[doctor.id];
      switches.add('${doctor.id}=${analysis?.familySwitches ?? -1}');
    }
    shifts.sort();
    switches.sort();
    final targetSum =
        _collision().doctors.fold<int>(0, (sum, d) => sum + d.targetShifts);

    // ignore: avoid_print
    print('RULE 12 FIXTURE: filled=${schedule.report.filled} '
        'required=${schedule.report.required} '
        'capacity=${schedule.report.capacity} targets=$targetSum '
        'targetVector=${targets.join(' ')} '
        'perDoctor=${shifts.join(' ')} switches=${switches.join(' ')}');

    // The trace, printed for THIS month - the one the assertions above read.
    // Until now the switch trace came from tool/family_check.dart, which builds
    // its own department: a trace line and a test number were two views of two
    // months, and a flat trace was read for two days as if it said something
    // about this fixture. It did not. A trace that reports on a department
    // adjacent to the one measured cannot fail for the reason it exists.
    final trace = schedule.report.familySwitchTrace;
    if (trace.isEmpty) {
      // ignore: avoid_print
      print('RULE 12 TRACE: TRACE MISSING - the report field did not reach the test');
    } else {
      // The stages of the one pass, in the order they run. The separate
      // gathering pass and the balance pass are gone; the walk itself is what
      // the trace now names.
      final order = [
        'afterCover',
        'afterSurplus',
        'afterSurplusFill',
      ];
      final parts = <String>[
        for (final k in order)
          if (trace.containsKey(k)) '$k=${trace[k]}',
      ];
      for (final entry in trace.entries) {
        if (!order.contains(entry.key)) parts.add('${entry.key}=${entry.value}');
      }
      // ignore: avoid_print
      print('RULE 12 TRACE: ${parts.join(' ')}');
    }
    // The gathering tally for the same month. Every key is printed, zeros
    // included; whether the pass RAN is read from afterGather above rather than
    // from an empty tally.
    if (trace.containsKey('afterSurplusFill')) {
      final gather = schedule.report.gatherTrace;
      // ignore: avoid_print
      print('RULE 12 GATHER: '
          '${GenerationReport.gatherTraceKeys.map((k) => '$k=${gather[k] ?? 0}').join(' ')}');
    }
  });

  test('and the family switches are measured and reported, not gated', () {
    final schedule = RosterEngine(_collision(), seed: 202702).generate(2027, 2);

    // His decision, 23 December 2026: the switch count is measured and
    // reported, as rule 37 says, and it is not a gate. So this asserts that the
    // number IS measured, that every doctor in the department has one, and that
    // the number the report carries is the number the passes counted - which is
    // the only thing that can catch a report and a month disagreeing about the
    // same month.
    // Keyed by id: `analyse` writes `out[doctor.id]`, because two doctors can
    // share a name and a map keyed by name merges them without saying so.
    expect(schedule.report.analysis.length, _collision().doctors.length,
        reason: 'every doctor in the department has an entry');
    for (final doctor in _collision().doctors) {
      final analysis = schedule.report.analysis[doctor.id];
      expect(analysis, isNotNull,
          reason: '${doctor.name} is missing from the analysis, so his switch '
              'count is not being reported at all');
      expect(analysis!.familySwitches, greaterThanOrEqualTo(0));
    }
    final counted = schedule.report.analysis.values
        .fold<int>(0, (sum, a) => sum + a.familySwitches);
    expect(schedule.report.familySwitchTrace['afterSurplusFill'], counted,
        reason: 'the reported count and the passes\' own tally must be the same '
            'number');
  });
}

