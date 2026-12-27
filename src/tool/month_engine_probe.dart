import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/month_engine.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

void main() {
  test('the server month for eight doctors at eighteen', () async {
    final names = [
      'Dr. Omar Farouk', 'Dr. Samir Khoury', 'Dr. Nadia Aziz', 'Dr. Karim Mansour',
      'Dr. Rana Habib', 'Dr. Yusuf Barakat', 'Dr. Dina Saleh', 'Dr. Tarek Nassif',
    ];
    final doctors = [
      for (var i = 0; i < names.length; i++)
        Doctor(id: 'd${i + 1}', name: names[i], targetShifts: 18,
            allowedCodes: const ['A', 'B', 'C', 'A*', 'B*']),
    ];
    final config = DepartmentConfig(
      id: 'dept-repro', name: 'Accident and Emergency', hospital: 'King Fahd Hospital',
      shiftCodes: const [
        ShiftCode(code: 'A', label: 'Morning', startMin: 420, endMin: 900),
        ShiftCode(code: 'B', label: 'Evening', startMin: 900, endMin: 1380),
        ShiftCode(code: 'C', label: 'Night', startMin: 1380, endMin: 420, night: true),
        ShiftCode(code: 'A*', label: 'Morning long', startMin: 420, endMin: 1020),
        ShiftCode(code: 'B*', label: 'Evening long', startMin: 840, endMin: 1380),
      ],
      coverage: const {
        1: ['A', 'B', 'C', 'A*'], 2: ['A', 'B', 'C', 'A*'], 3: ['A', 'B', 'C', 'A*'],
        4: ['A', 'B', 'C', 'A*'], 5: ['A', 'B', 'C', 'A*'], 6: ['A', 'B', 'C', 'A*'],
        7: ['A', 'B', 'C', 'A*', 'B*'],
      },
      doctors: doctors,
    );
    final made = await RemoteEngine(
            Uri.parse('https://resus-rota-engine.elbzar.workers.dev'))
        .generate(config, 2027, 1);
    final counts = made.countByDoctor();
    // ignore: avoid_print
    print('SOLVER ${made.solverVersion}');
    // ignore: avoid_print
    print('REQUIRED ${made.required} FILLED ${made.filled} OPEN ${made.required - made.filled}');
    for (final d in doctors) {
      // ignore: avoid_print
      print('DOCTOR ${d.name} ${counts[d.id] ?? 0} / ${d.targetShifts}');
    }
    expect(made.solverVersion, startsWith('ortools'));
    expect(made.required, 144);
    expect(made.filled, 144);
    final short = doctors.where((d) => (counts[d.id] ?? 0) < d.targetShifts).length;
    expect(short, 0, reason: 'with C flagged and the order set, nobody ends short');

    final report = Validator(config).run(made);
    for (final r in report.rules) {
      if (r.breaches.isEmpty) continue;
      // ignore: avoid_print
      print('RULE ${r.rule} ${r.title} breaches=${r.breaches.length}');
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('February: the same department over 28 days', () async {
    final names = [
      'Dr. Omar Farouk', 'Dr. Samir Khoury', 'Dr. Nadia Aziz', 'Dr. Karim Mansour',
      'Dr. Rana Habib', 'Dr. Yusuf Barakat', 'Dr. Dina Saleh', 'Dr. Tarek Nassif',
    ];
    final doctors = [
      for (var i = 0; i < names.length; i++)
        Doctor(id: 'd${i + 1}', name: names[i], targetShifts: 18,
            allowedCodes: const ['A', 'B', 'C', 'A*', 'B*']),
    ];
    final config = DepartmentConfig(
      id: 'dept-repro', name: 'Accident and Emergency', hospital: 'King Fahd Hospital',
      shiftCodes: const [
        ShiftCode(code: 'A', label: 'Morning', startMin: 420, endMin: 900),
        ShiftCode(code: 'B', label: 'Evening', startMin: 900, endMin: 1380),
        ShiftCode(code: 'C', label: 'Night', startMin: 1380, endMin: 420, night: true, distributable: true),
        ShiftCode(code: 'A*', label: 'Morning long', startMin: 420, endMin: 1020),
        ShiftCode(code: 'B*', label: 'Evening long', startMin: 840, endMin: 1380),
      ],
      coverage: const {
        1: ['A', 'B', 'C', 'A*'], 2: ['A', 'B', 'C', 'A*'], 3: ['A', 'B', 'C', 'A*'],
        4: ['A', 'B', 'C', 'A*'], 5: ['A', 'B', 'C', 'A*'], 6: ['A', 'B', 'C', 'A*'],
        7: ['A', 'B', 'C', 'A*', 'B*'],
      },
      rules: const DeptRules(surplusOrder: [
        SurplusRow(code: 'C', weekday: 5),
        SurplusRow(code: 'C', weekday: 6),
      ]),
      doctors: doctors,
    );
    final made = await RemoteEngine(
            Uri.parse('https://resus-rota-engine.elbzar.workers.dev'))
        .generate(config, 2027, 2);
    final counts = made.countByDoctor();
    // ignore: avoid_print
    print('FEB SOLVER ${made.solverVersion}');
    // ignore: avoid_print
    print('FEB REQUIRED ${made.required} FILLED ${made.filled} OPEN ${made.required - made.filled}');
    for (final d in doctors) {
      // ignore: avoid_print
      print('FEB DOCTOR ${d.name} ${counts[d.id] ?? 0} / ${d.targetShifts}');
    }
    // where the extra posts actually sit
    final extraByCodeDay = <String, int>{};
    for (final entry in made.days.entries) {
      final base = config.postsFor(DateTime.parse(entry.key)).length;
      if (entry.value.length > base) {
        final extras = entry.value.length - base;
        final code = entry.value.last.code;
        final wd = DateTime.parse(entry.key).weekday;
        final k = 'extra $code weekday $wd';
        extraByCodeDay[k] = (extraByCodeDay[k] ?? 0) + extras;
      }
    }
    final extraTotal =
        extraByCodeDay.values.fold<int>(0, (sum, v) => sum + v);
    expect(extraTotal, 28, reason: 'February carries 28 posts of surplus');
    // ignore: avoid_print
    print('FEB EXTRAS $extraByCodeDay');
    expect(made.solverVersion, startsWith('ortools'));
    expect(made.required, 144);
    expect(made.filled, 144);
    final short = doctors.where((d) => (counts[d.id] ?? 0) < d.targetShifts).length;
    expect(short, 0, reason: 'with C flagged and the order set, nobody ends short');

    final report = Validator(config).run(made);
    for (final r in report.rules) {
      if (r.breaches.isEmpty) continue;
      // ignore: avoid_print
      print('FEB RULE ${r.rule} ${r.title} breaches=${r.breaches.length}');
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
