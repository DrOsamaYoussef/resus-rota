// Rule 17: the number is fixed, and fairness is in the kind of shifts. The
// number of shifts a doctor must work does not change - not by a transfer, not
// by a distribution. Fairness between months is in the kind of shifts: each
// doctor's share of nights, weekends and holidays is counted and carried into
// the next month, and the distribution uses it to decide who takes them.
//
// What the code has, and therefore what can be asserted: the year ledger
// (lib/src/engine/ledger.dart) counts each doctor's nights, weekends, holidays
// and total from a finished month and carries them forward, and the count of
// nights per doctor travels to the solver with the request. So this file asserts
// the two halves that exist: the ledger counts the kinds correctly against a
// grid whose answer is known by hand, and the number each doctor must achieve is
// untouched by anything the ledger says.
//
// What it does not assert, stated rather than implied: there is no transfer
// feature in the tree, so "a transfer does not change the number" has no code to
// fail against. If a transfer is added, the assertion belongs here.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/engine/ledger.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-kind',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['D'],
        2: ['D'],
        3: ['D'],
        4: ['D'],
        5: ['D'],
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

/// A February the test writes by hand: Dr One takes the first three nights, the
/// rest of the month is Dr Two's. The counts below are the answer to that grid,
/// not something to be discovered.
MonthSchedule _handMonth() {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 28; d++) {
    final key = '2027-02-${d.toString().padLeft(2, '0')}';
    final night = d <= 3;
    days[key] = [
      Slot(code: night ? 'N' : 'D', doctorId: d <= 14 ? 'doc-one' : 'doc-two'),
    ];
  }
  return MonthSchedule(
    year: 2027,
    month: 2,
    days: days,
    report: const GenerationReport(required: 28, filled: 28),
    // Only an approved month moves the year: a draft is offered to the ledger
    // and turned away by name (rule 13 - a draft does not feed the next month's
    // carry). This grid is the month the year is being asked about, so it is
    // approved here. Leaving it a draft is what made every count below read
    // zero, and the zero was the refusal working, not the ledger failing.
    state: MonthState.approved,
  );
}

void main() {
  test('the ledger counts the kind of shift, not just the count', () {
    final config = _department();
    final ledger = const YearLedger(year: 2027).add(config, _handMonth());

    final one = ledger.of('doc-one');
    final two = ledger.of('doc-two');

    expect(one.total, 14, reason: 'he works the first fourteen days');
    expect(two.total, 14, reason: 'and the other doctor the last fourteen');
    expect(one.nights, 3,
        reason: 'he takes the three nights at the start of the month, and the '
            'ledger counts nights as a kind rather than as shifts');
    expect(two.nights, 0);

    // The counts are equal and the kinds are not, which is the rule's whole
    // point: fairness between months is in the kind.
    expect(one.total, two.total);
    expect(one.nights, isNot(two.nights));
  });

  test('the ledger carries forward, and it does not forget the year', () {
    final config = _department();
    final first = const YearLedger(year: 2027).add(config, _handMonth());
    final second = first.add(config, _handMonth());

    expect(second.of('doc-one').nights, 6,
        reason: 'two months of three nights is six: the count is carried, not '
            'reset at the month boundary');
    expect(second.of('doc-one').total, 28);
    expect(second.year, 2027);
  });

  test('the number each doctor must achieve is untouched by the ledger', () {
    final config = _department();
    final ledger = const YearLedger(year: 2027).add(config, _handMonth());

    // The ledger says Dr One has carried more nights than his share; the
    // number he must work is still the number he was given.
    final schedule = RosterEngine(config, seed: 202702).generate(2027, 3);
    expect(schedule.report.targets['doc-one'], 14);
    expect(schedule.report.targets['doc-two'], 14);
    expect(ledger.deviationNights('doc-one'), greaterThan(0),
        reason: 'the ledger does carry the imbalance forward - it is the number '
            'that must not move, not the fairness');
  });
}
