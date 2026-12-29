// Map line 31, his words of 21 December 2026 22:15:
//
//   «في حته مهمه في اعداد الاطباء او الستاف احيانا في عمالة مؤقته لوكم او بارت
//    تايم ليهم تاريخ تعاقد وانتهاء ... برضه لو في حد في القسم عقدة هيخلص وماشي
//    نص الشهر ماعملناش حسابها»
//
// The map says the editor for the dates exists (setup.dart, model.dart) and what
// is missing is the behaviour at the end of a contract in the generator. The
// model carries one date for this - leftDate - and the generator reads it at
// generator.dart:175-187. This test measures what that actually does mid-month,
// so the line is closed by a measurement rather than by reading the code.

import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department({String? leftDate}) => DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: const [5, 6],
      coverage: {for (var w = 1; w <= 7; w++) w: const ['A']},
      shiftCodes: const [ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60)],
      doctors: [
        const Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 16),
        Doctor(
          id: 'doc-beta',
          name: 'Dr Beta',
          targetShifts: 15,
          leftDate: leftDate,
        ),
      ],
    );

void main() {
  test('line 31 - his number follows the days his contract gives him', () {
    // The change that makes this fail: measuring him over a whole month's share
    // (targetShifts) instead of the share the month can give him (targetFor).
    final config = _department(leftDate: '2027-01-15');
    final month = RosterEngine(config, seed: 202701).generate(2027, 1);

    final after = [
      for (final key in month.orderedDates)
        if (key.compareTo('2027-01-15') > 0)
          if ((month.days[key] ?? const <Slot>[])
              .any((s) => s.doctorId == 'doc-beta'))
            key,
    ];
    expect(after, isEmpty, reason: 'no day after his contract is his');

    final his = [
      for (final key in month.orderedDates)
        if ((month.days[key] ?? const <Slot>[])
            .any((s) => s.doctorId == 'doc-beta'))
          key,
    ].length;
    final prorated = config.doctors.last.targetFor(2027, 1);
    expect(prorated, lessThan(15),
        reason: 'fifteen days of a thirty-one day month is not a whole share');
    expect(his, prorated,
        reason: 'he works the number his own days give him');

    final shortNotes = [
      for (final n in month.report.notes)
        if (n.code == 'repairShort' && n.params['doctorId'] == 'doc-beta') n,
    ];
    expect(shortNotes, isEmpty,
        reason: 'a man on his number is not reported short: $shortNotes');
  });

  test('line 31 - a shortfall from the contract says contract, not blocks', () {
    // The same month with one change: he may hold no code the cover asks for,
    // so the month cannot place him at all. He is short, and the reason has to
    // be the contract that ended - not "blocks".
    final base = _department(leftDate: '2027-01-15');
    final config = base.copyWith(doctors: [
      base.doctors.first,
      Doctor(
        id: 'doc-beta',
        name: 'Dr Beta',
        targetShifts: 15,
        leftDate: '2027-01-15',
        allowedCodes: const ['B'],
      ),
    ]);
    final month = RosterEngine(config, seed: 202701).generate(2027, 1);
    final note = [
      for (final n in month.report.notes)
        if (n.code == 'repairShort' && n.params['doctorId'] == 'doc-beta') n,
    ];
    expect(note, hasLength(1),
        reason: 'he cannot be placed, so the month reports him short');
    expect(note.single.params['reason'], 'contract',
        reason: 'the reason names the contract: ${note.single.params}');
    expect(note.single.params['target'], config.doctors.last.targetFor(2027, 1),
        reason: 'and the number in the line is the number he was measured over');
  });

  test('line 31 - with no end date he works the whole month', () {
    final config = _department();
    final month = RosterEngine(config, seed: 202701).generate(2027, 1);
    final after = [
      for (final key in month.orderedDates)
        if (key.compareTo('2027-01-15') > 0)
          if ((month.days[key] ?? const <Slot>[])
              .any((s) => s.doctorId == 'doc-beta'))
            key,
    ];
    expect(after, isNotEmpty,
        reason: 'with no end date there is no day he is kept away from');
  });

  // ---- Added 29 December 2026 on d64dd4c by the build lane, for the two
  // cases main named that the file did not yet measure. ----

  test('line 31 - a written month number stays the number, not a proration of it',
      () {
    // Rule 31's own reading, and the reason the fix reads the build's resolved
    // numbers instead of recomputing: a number written on the month is taken
    // literally. Prorating it a second time gives a third number that nobody
    // set - the repair once asked for 4 where the month said 8.
    final config = _department(leftDate: '2027-01-15');
    final beta = config.doctors.last;
    const written = MonthTerms(numbers: {'doc-beta': 9});

    expect(numberForMonth(beta, written, 2027, 1, prorate: true), 9,
        reason: 'the month says nine, so he is measured over nine - not nine '
            'prorated over fifteen days, and not the settings\' fifteen');
    expect(numberForMonth(beta, null, 2027, 1, prorate: true),
        beta.targetFor(2027, 1),
        reason: 'and with no written number the settings number is the one that '
            'prorates');
    expect(beta.targetFor(2027, 1), 7,
        reason: 'the premise: fifteen over the fifteen days his contract gives '
            'him is seven');
  });

  test('line 31 - an ordinary doctor is still measured over his whole number',
      () {
    // The other direction, so the fix cannot pass by prorating everybody: a
    // doctor with no end date is measured over the number he was given.
    final config = _department();
    final beta = config.doctors.last;
    expect(beta.targetFor(2027, 1), 15,
        reason: 'no contract end, so nothing prorates');

    final month = RosterEngine(config, seed: 202701).generate(2027, 1);
    final notes = [
      for (final n in month.report.notes)
        if (n.code == 'repairShort' && n.params['doctorId'] == 'doc-beta') n,
    ];
    for (final note in notes) {
      expect(note.params['target'], 15,
          reason: 'whatever the month managed to place, the number he is judged '
              'against is his own fifteen: ${note.params}');
    }
    // And he is not kept out of the second half of the month by a contract he
    // does not have.
    final after = [
      for (final key in month.orderedDates)
        if (key.compareTo('2027-01-15') > 0)
          if ((month.days[key] ?? const <Slot>[])
              .any((s) => s.doctorId == 'doc-beta'))
            key,
    ];
    expect(after, isNotEmpty);
  });

}
