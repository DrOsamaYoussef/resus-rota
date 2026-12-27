// Rule 35: the short month and the overtime card.
//
// The rule: when the numbers cannot cover the cover, the app warns that overtime
// will be distributed, states the number of missing shifts, takes the overtime
// available per doctor from its card, and adds them - overtime adds capacity, so
// the requirement stays and the ceiling rises to meet it.
//
// This is map row 73, which the local engine did not do: `generator.dart` handed
// overtime to the server and left the posts open, so a month built on the web
// carried a shortfall the card was meant to close. Measured before the fix on 27
// December 2026: two doctors at five shifts against 28 posts filled 10 of 28
// with a five-day card and 10 of 28 without it, a difference of zero, and no
// overtime note at all.
//
// What this file measures, on one month built three ways with the same seed:
//   * no card: the numbers fill what they can and the rest is a shortfall;
//   * a days card: every doctor may take the card's days, and the month fills
//     that many more posts, with the overtime named as the last resort;
//   * a per-doctor card: the same, by the doctor's own number.
//
// Written 27 December 2026 on branch rule36-share.

import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department({List<String> overtimeDays = const [], int perDoctor = 0}) =>
    DepartmentConfig(
      id: 'dept-rule35',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: {
        for (var weekday = 1; weekday <= 7; weekday++) weekday: const ['A'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 8 * 60, endMin: 20 * 60, label: 'Day', distributable: true),
      ],
      rules: DeptRules(
        maxConsecutiveShifts: 5,
        maxConsecutiveNights: 4,
        minRestHours: 11,
        overtimeDays: overtimeDays,
      ),
      doctors: [
        for (var i = 1; i <= 2; i++)
          Doctor(id: 'd$i', name: 'Dr $i', targetShifts: 5, overtimeShifts: perDoctor),
      ],
    );

GenerationReport _build(DepartmentConfig config) =>
    RosterEngine(config, seed: 7301).generate(2027, 2).report;

List<ReportNote> _overtime(GenerationReport report) =>
    report.notes.where((n) => n.code.toLowerCase().contains('overtime')).toList();

void main() {
  test('rule 35: without a card the month is short and says how short', () {
    final report = _build(_department());
    expect(report.required, 28, reason: 'one post a day for 28 days');
    expect(report.capacity, 10, reason: 'two doctors at five shifts');
    expect(report.filled, 10, reason: 'the numbers fill what they can and no more');
    expect(_overtime(report), isEmpty,
        reason: 'no card, no overtime: the card is where the extra comes from');
  });

  test('rule 35: a days card adds the card as capacity, and the month fills it', () {
    final report = _build(_department(overtimeDays: const [
      '2027-02-01', '2027-02-02', '2027-02-03', '2027-02-04', '2027-02-05',
    ]));
    expect(report.filled, 20,
        reason: 'ten by the numbers plus five card days each');
    final note = _overtime(report).single;
    expect(note.code, 'overtimeLastResort',
        reason: 'the numbers could not cover the cover, so the card is the last resort');
    expect(note.params['value'], 10);
    expect(report.notes.where((n) => n.code == 'shortfall').single.params['value'], 8,
        reason: 'the requirement stayed at 28 and eight posts are still open');
  });

  test('rule 35: a per-doctor card raises that doctor by his own number', () {
    final report = _build(_department(perDoctor: 3));
    expect(report.filled, 16, reason: 'ten by the numbers plus three each');
    final note = _overtime(report).single;
    expect(note.code, 'overtimeLastResort');
    expect(note.params['value'], 6);
  });
}
