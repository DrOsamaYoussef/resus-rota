import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/ledger.dart';
import 'package:resus_rota/src/model/model.dart';

/// Item 3: the fairness ledger counts the opportunity as well as the work, and
/// only an approved month moves the year.
///
/// Two doctors with the same nights are not equal if one of them was on leave
/// for a third of the month. The denominators are what makes that comparison
/// honest; the refusal is what keeps a draft out of the department's record.
DepartmentConfig _department() {
  return const DepartmentConfig(
    id: 'dept-ed',
    name: 'ED',
    hospital: 'Example Hospital',
    headName: 'Dr Alpha',
    headTitle: 'Consultant',
    weekendDays: [5, 6],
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
      ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
      ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true),
    ],
    doctors: [
      Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 12),
      Doctor(
        id: 'doc-beta',
        name: 'Dr Beta',
        targetShifts: 12,
        // Ten days of the month he could not work.
        leave: [LeaveRange(from: '2026-11-01', to: '2026-11-10')],
      ),
    ],
    settingsVersion: 3,
  );
}

MonthSchedule _month(DepartmentConfig config, int year, int month,
    {MonthState state = MonthState.approved}) {
  final days = <String, List<Slot>>{};
  final last = DateTime(year, month + 1, 0).day;
  for (var d = 1; d <= last; d++) {
    final date = DateTime(year, month, d);
    final even = d.isEven;
    days[dateKey(date)] = [
      Slot(code: 'A', doctorId: even ? 'doc-alpha' : 'doc-beta'),
      Slot(code: 'B*', doctorId: even ? 'doc-beta' : 'doc-alpha'),
    ];
  }
  return MonthSchedule(
    year: year,
    month: month,
    days: days,
    state: state,
    report: GenerationReport(
      required: days.length * 2,
      filled: days.length * 2,
      targets: {for (final doc in config.doctors) doc.id: doc.targetShifts},
      capacity: config.doctors.fold(0, (a, d) => a + d.targetShifts),
      baseRequirement: days.length * 2,
      requirement: days.length * 2,
    ),
    seed: year * 100 + month,
    solverVersion: 'test',
  );
}

void main() {
  test('a doctor on leave has a smaller opportunity, and his share is measured '
      'against his own', () {
    final config = _department();
    final november = _month(config, 2026, 11);
    final year = const YearLedger(year: 2026).add(config, november);

    final alpha = year.of('doc-alpha');
    final beta = year.of('doc-beta');

    expect(alpha.availableDays, 30,
        reason: 'every day of November was available to him');
    expect(beta.availableDays, 20,
        reason: 'ten days of leave are ten days he could not be given');

    // The same work, a different opportunity: that is the whole point of a
    // denominator.
    expect(alpha.nights, beta.nights);
    expect(alpha.nightShare, isNot(beta.nightShare),
        reason: 'equal nights out of unequal opportunity are not equal shares');
    expect(beta.nightShare, greaterThan(alpha.nightShare));
    expect(beta.nightShare, lessThanOrEqualTo(1.0));
    expect(alpha.totalShare, lessThanOrEqualTo(1.0));

    // Nothing divides by zero.
    expect(year.of('nobody').nightShare, 0.0);
    expect(year.of('nobody').shareOf('B*'), 0.0);
  });

  test('the same approved months recorded twice give the same figures', () {
    final config = _department();
    final months = [
      _month(config, 2026, 11),
      _month(config, 2026, 12),
    ];

    YearLedger record() {
      var ledger = const YearLedger(year: 2026);
      for (final month in months) {
        ledger = ledger.add(config, month);
      }
      return ledger;
    }

    final first = record();
    final second = record();

    expect(first.doctors.length, second.doctors.length);
    for (final id in first.doctors.keys) {
      final a = first.of(id);
      final b = second.of(id);
      expect(b.total, a.total);
      expect(b.nights, a.nights);
      expect(b.weekends, a.weekends);
      expect(b.holidays, a.holidays);
      expect(b.availableDays, a.availableDays);
      expect(b.availableNights, a.availableNights);
      expect(b.availableTotal, a.availableTotal);
      expect(b.nightShare, a.nightShare);
      expect(b.byCode, a.byCode);
      expect(b.availableByCode, a.availableByCode);
    }
    expect(first.meanNights, second.meanNights);
  });

  test('a month that is not approved does not move the year, and the refusal '
      'is on the record', () {
    final config = _department();
    const empty = YearLedger(year: 2026);
    final draft = _month(config, 2026, 11, state: MonthState.draft);

    final after = empty.add(config, draft);

    expect(after.doctors, isEmpty,
        reason: 'a draft is not the department\'s record');
    expect(after.refused, hasLength(1),
        reason: 'a caller can tell that a month was offered and turned away');
    expect(after.refused.single.monthKey, 'dept-ed|2026-11');
    expect(after.refused.single.reason, 'not approved');

    // Saved is not approved either.
    final saved = _month(config, 2026, 11, state: MonthState.saved);
    final afterSaved = after.add(config, saved);
    expect(afterSaved.doctors, isEmpty);
    expect(afterSaved.refused, hasLength(2));

    // An imported record is counted, and is not refused.
    final imported = _month(config, 2026, 11, state: MonthState.draft);
    final withRecord = empty.add(config, imported, asRecord: true);
    expect(withRecord.doctors, isNotEmpty);
    expect(withRecord.refused, isEmpty);
  });

  test('an empty year answers for any doctor and says it is empty', () {
    const year = YearLedger(year: 2026);
    expect(year.doctors, isEmpty);
    expect(year.refused, isEmpty);
    expect(year.of('doc-alpha').total, 0);
    expect(year.of('doc-alpha').availableDays, 0);
    expect(year.meanNights, 0);
    expect(year.deviationNights('doc-alpha'), 0);
  });

  test('the denominators survive a round trip through storage', () {
    final config = _department();
    final year = const YearLedger(year: 2026)
        .add(config, _month(config, 2026, 11))
        .add(config, _month(config, 2026, 11, state: MonthState.draft));

    final read = YearLedger.fromJson(year.toJson());
    expect(read.year, 2026);
    expect(read.of('doc-beta').availableDays, year.of('doc-beta').availableDays);
    expect(read.of('doc-beta').availableNights, year.of('doc-beta').availableNights);
    expect(read.of('doc-beta').availableByCode, year.of('doc-beta').availableByCode);
    expect(read.refused, hasLength(1),
        reason: 'a refusal is stored with the year, so it is not lost on save');
    expect(read.refused.single.monthKey, 'dept-ed|2026-11');
  });
}
