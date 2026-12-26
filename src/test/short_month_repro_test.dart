import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

/// Reproduces the month the head found on the live site: eight doctors at 18,
/// a four-code daily core with five on Sunday, January 2027, built by the
/// offline engine the deployed bundle actually runs.
void main() {
  test('what local-greedy-1 places for eight doctors at eighteen', () {
    final names = [
      'Dr. Omar Farouk',
      'Dr. Samir Khoury',
      'Dr. Nadia Aziz',
      'Dr. Karim Mansour',
      'Dr. Rana Habib',
      'Dr. Yusuf Barakat',
      'Dr. Dina Saleh',
      'Dr. Hala Nassar',
    ];
    final doctors = [
      for (var i = 0; i < names.length; i++)
        Doctor(
          id: 'd${i + 1}',
          name: names[i],
          targetShifts: 18,
          allowedCodes: const ['A', 'B', 'C', 'A*', 'B*'],
        ),
    ];
    final config = DepartmentConfig(
      id: 'dept-repro',
      name: 'Accident and Emergency',
      hospital: 'Example Regional Hospital',
      shiftCodes: const [
        ShiftCode(code: 'A', label: 'Morning', startMin: 420, endMin: 900),
        ShiftCode(code: 'B', label: 'Evening', startMin: 900, endMin: 1380),
        ShiftCode(code: 'C', label: 'Night', startMin: 1380, endMin: 420, night: true),
        ShiftCode(code: 'A*', label: 'Morning long', startMin: 420, endMin: 1020),
        ShiftCode(code: 'B*', label: 'Evening long', startMin: 840, endMin: 1380),
      ],
      coverage: const {
        1: ['A', 'B', 'C', 'A*'],
        2: ['A', 'B', 'C', 'A*'],
        3: ['A', 'B', 'C', 'A*'],
        4: ['A', 'B', 'C', 'A*'],
        5: ['A', 'B', 'C', 'A*'],
        6: ['A', 'B', 'C', 'A*'],
        7: ['A', 'B', 'C', 'A*', 'B*'],
      },
      doctors: doctors,
    );

    final schedule = RosterEngine(config).generate(2027, 1);
    final counts = schedule.countByDoctor();
    final required = schedule.required;
    final filled = schedule.filled;
    final capacity = doctors.fold<int>(0, (s, d) => s + d.targetShifts);

    // ignore: avoid_print
    print('SOLVER ${schedule.solverVersion}');
    // ignore: avoid_print
    print('REQUIRED $required FILLED $filled OPEN ${required - filled} CAPACITY $capacity');
    for (final d in doctors) {
      // ignore: avoid_print
      print('DOCTOR ${d.name} ${counts[d.id] ?? 0} / ${d.targetShifts}');
    }
    // The assertions, not just the print: a diagnostic that cannot fail is
    // not a test. This month is the defect - the cover filled to the post with
    // every doctor short - and it fails the moment either half changes.
    expect(schedule.solverVersion, 'local-greedy-1');
    expect(schedule.required, 129);
    expect(schedule.filled, 129);
    final short = doctors.where((d) => (counts[d.id] ?? 0) < d.targetShifts).length;
    expect(short, doctors.length,
        reason: 'with nothing flagged to take the surplus, every doctor ends short');
    final placed = doctors.fold<int>(0, (sum, d) => sum + (counts[d.id] ?? 0));
    expect(placed, 129, reason: 'the posts placed are exactly the cover');

    final report = Validator(config).run(schedule);
    final rule23 = report.rules.where((r) => r.rule == 23).first;
    // 26 Dec 2026: this used to assert one rule-23 line per doctor, which was
    // the shape of the defect it was written against. The month is still short
    // by the same amount; what changed is that the shortfall is stated once with
    // both numbers instead of once per doctor, so this test asserts the amount
    // and the single line, not the per-doctor count. The count above - every
    // doctor below his number - is about the month and is untouched.
    final sum = doctors.fold<int>(0, (s, d) => s + d.targetShifts);
    expect(rule23.breaches, hasLength(1),
        reason: 'the shortfall is stated once, not once per doctor');
    final detail = rule23.breaches.single.detail;
    expect(detail.contains('$sum'), isTrue,
        reason: 'the line names the number the doctors add up to ($sum): '
            '$detail');
    expect(detail.contains('${schedule.required}'), isTrue,
        reason: 'and the number of posts the month holds '
            '(${schedule.required}): $detail');
    for (final r in report.rules) {
      if (r.breaches.isEmpty) continue;
      // ignore: avoid_print
      print('RULE ${r.rule} ${r.title} breaches=${r.breaches.length}');
      for (final b in r.breaches.take(8)) {
        // ignore: avoid_print
        print('   ${b.doctor ?? ''} ${b.date ?? ''} ${b.detail}');
      }
    }
  });
}
