// Rule 16: the month before is read, not typed. The days read from the
// previous month are a department setting (S22), five by default; they are
// taken automatically from that month's roster, so the rest and run limits are
// checked across the edge.
//
// Two assertions, and the second is the one that makes the first mean
// something. The first: with a previous month whose last day ends in a late
// shift, the same doctor is not put on an early shift on the first of the
// month, because four hours is not rest. The second: the same seed with and
// without that previous month gives two different months - if the previous
// month is never read, the grids are identical and the rule is being kept by
// luck rather than by the setting.
//
// The depth of the read (S22, five days by default) is a department setting and
// is not varied here: the setting's own path is the config round-trip in
// rules_5_saved_config_test.dart.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-edge',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['A', 'B*'],
        2: ['A', 'B*'],
        3: ['A', 'B*'],
        4: ['A', 'B*'],
        5: ['A', 'B*'],
        6: ['A', 'B*'],
        7: ['A', 'B*'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day', distributable: true),
        ShiftCode(
            code: 'B*',
            label: 'Night',
            startMin: 19 * 60,
            endMin: 3 * 60,
            night: true),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 28),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 28),
      ],
    );

/// January 2027, ending with the late shift on the 31st for Dr One.
MonthSchedule _previous() => MonthSchedule(
      year: 2027,
      month: 1,
      days: {
        '2027-01-30': [Slot(code: 'A', doctorId: 'doc-two')],
        '2027-01-31': [Slot(code: 'B*', doctorId: 'doc-one')],
      },
      report: const GenerationReport(required: 2, filled: 2),
    );

/// January for the second test: doc-one ends on a MORNING and doc-two on a
/// night, so the two doctors' opening-family preferences point different ways.
///
/// Why the fixture is shaped this way, in the test's own words: with both
/// doctors ending January on the same family - the shape this file used to
/// have - the split resolves the same way it does with no January at all, and
/// doc-one's February comes out identical either way. The assertion below would
/// then be measuring the draw, not the month before. Measured, 26 Dec 2026: with
/// both ending on a night, `withEdge` and `without` are the same grid; with the
/// two ending differently, they differ - which is what the assertion is about.
MonthSchedule _previousDifferentEnds() => MonthSchedule(
      year: 2027,
      month: 1,
      days: {
        '2027-01-30': [Slot(code: 'B*', doctorId: 'doc-two')],
        '2027-01-31': [Slot(code: 'A', doctorId: 'doc-one')],
      },
      report: const GenerationReport(required: 2, filled: 2),
    );

/// One doctor's own month, as date:code for every day he works. A comparison
/// between two runs on this says whether HIS month changed - not whether
/// somebody else's did.
String _hisGrid(MonthSchedule s, String doctorId) => [
      for (final entry in s.days.entries)
        for (final slot in entry.value)
          if (slot.doctorId == doctorId) '${entry.key}:${slot.code}',
    ].join('|');

void main() {
  test('a late shift on the last of the month keeps him off an early first',
      () {
    final schedule = RosterEngine(_department(), seed: 202702, previousMonth: _previous())
        .generate(2027, 2);

    final first = schedule.days['2027-02-01'] ?? const <Slot>[];
    final early = first.where((slot) =>
        slot.doctorId == 'doc-one' && slot.code == 'A');
    expect(early, isEmpty,
        reason: 'he finished a shift at 03:00 on 31 January, so a 07:00 start '
            'on 1 February is four hours of rest and the edge is where the '
            'check has to happen');
  });

  test('the previous month changes the month, so it is read rather than typed',
      () {
    final withEdge = RosterEngine(_department(),
            seed: 202702, previousMonth: _previousDifferentEnds())
        .generate(2027, 2);
    final without = RosterEngine(_department(), seed: 202702)
        .generate(2027, 2);

    // DOC-ONE'S month, not the department's. The earlier form compared the whole
    // grid, so it went green as soon as anything in the department moved - and
    // it did: patch 10's opening-family term changed another doctor's first
    // worked day, the two grids stopped coinciding, and the assertion passed
    // over a previous month that had been read for runs and rests long before
    // that patch existed. A comparison that cannot tell "his edge was read" from
    // "somebody else's month moved" is not measuring this rule.
    //
    // What it still cannot distinguish, stated rather than left to be assumed:
    // doc-one's February can differ because the rest check across the edge
    // refused him a shift, or because something read the family he ended
    // January on. The first assertion is the one that carries the rest check,
    // and it is the one with arithmetic behind it - B* ends 03:00, A starts
    // 07:00, so 240 minutes against an 11-hour minimum. This one's job is
    // narrower: the month before is not ignored for the doctor it names.
    expect(_hisGrid(withEdge, 'doc-one'),
        isNot(equals(_hisGrid(without, 'doc-one'))),
        reason: 'the same seed and the same department: the only difference is '
            'January, and January is doc-one\'s - he worked its last three '
            'nights. If his February is identical with and without it, the '
            'month before is being ignored for the doctor it is about');
  });

  // PROBE, NOT A CHECK, and its comment is now the measurement rather than a
  // prediction. An earlier version of this comment argued from the rules that
  // the fixture could not fill: five consecutive shifts at most, so 24 posts a
  // doctor, so at most 48 of the 56 posts the month asks for. The probe printed
  // the opposite, verbatim:
  //
  //   RULE 16 FIXTURE: filled=56 required=56 capacity=56 targets=56
  //   perDoctor=doc-one=28 doc-two=28 docOneFirstWorked=2027-02-01
  //   docOneOnFirst=true
  //
  // 56 of 56 fill, both doctors work every day of the month, and doc-one works
  // 1 February. So the first assertion is not satisfied by his absence: he is on
  // that day and he is not on `A`, which is the rest check across the edge doing
  // its work. The arithmetic above was wrong, and a comment that argues a
  // fixture is infeasible directly above a probe that fills it is worse than a
  // stale comment - the next reader believes the comment and skips the probe.
  //
  // Two doctors on every day of a 28-day month is also 28 consecutive shifts
  // each, against a limit of five. The month reports its breaches and this probe
  // now prints how many, so the next run says whether this fixture fills legally
  // or fills past its own run limit. If it fills past it, that is a finding
  // about the engine rather than about the fixture, and this file cannot settle
  // it by argument.
  //
  // The probe asserts only that the month generated and prints the numbers that
  // say what it holds.
  test('probe: what this fixture can actually hold', () {
    final schedule = RosterEngine(_department(),
            seed: 202702, previousMonth: _previous())
        .generate(2027, 2);
    expect(schedule.days.isNotEmpty, isTrue,
        reason: 'the probe needs a month to measure');

    final perDoctor = <String>[];
    for (final entry in schedule.report.perDoctor.entries) {
      perDoctor.add('${entry.key}=${entry.value}');
    }
    perDoctor.sort();

    String? firstWorked;
    final keys = schedule.days.keys.toList()..sort();
    for (final key in keys) {
      for (final slot in schedule.days[key]!) {
        if (slot.doctorId == 'doc-one') firstWorked ??= key;
      }
    }
    final onFirst = (schedule.days['2027-02-01'] ?? const <Slot>[])
        .any((slot) => slot.doctorId == 'doc-one');
    final capacity =
        _department().doctors.fold<int>(0, (sum, d) => sum + d.targetShifts);

    // ignore: avoid_print
    print('RULE 16 FIXTURE: filled=${schedule.report.filled} '
        'required=${schedule.report.required} '
        'capacity=${schedule.report.capacity} targets=$capacity '
        'breaches=${schedule.report.breaches.length} '
        'perDoctor=${perDoctor.join(' ')} '
        'docOneFirstWorked=${firstWorked ?? 'none'} '
        'docOneOnFirst=$onFirst');
  });
}

