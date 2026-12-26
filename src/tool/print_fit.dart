// Rule 50, measured: how many doctors a month really prints on one page.
//
// The app's own pagination is a constant (doctorsPerPage), and a constant that
// nothing checks is how a document prints two pages while the app says one.
// This tool writes the real page - Exporter.html, the same function the app
// calls - for a department of 6 to 20 doctors by default, or for the counts
// given on the command line so thirty is measurable, so a renderer can count the
// pages the paper actually takes.
//
// It does not render anything itself: rendering needs a browser, and the
// browser is the thing being measured. .github/workflows/print-fit.yml prints
// each file with headless Chrome and counts the pages of the PDF.
//
// Run: dart run tool/print_fit.dart /tmp/printfit
//      dart run tool/print_fit.dart /tmp/printfit 6 13 20 30
import 'dart:io';

import 'package:resus_rota/src/export/exporter.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department(int doctors) {
  final list = <Doctor>[
    for (var i = 0; i < doctors; i++)
      Doctor(
        id: 'd$i',
        name: 'Dr. Doctor Number ${i + 1} Al-Hussain',
        targetShifts: 8,
        phone: '05512345${i.toString().padLeft(2, '0')}',
      ),
  ];
  return DepartmentConfig(
    id: 'dept-printfit',
    name: 'DEPARTMENT OF ACCIDENT AND EMERGENCY',
    hospital: 'NORTHERN AREA ARMED FORCES HOSPITAL - HAFR AL BATIN',
    headName: 'Dr. Head Of Department',
    headTitle: 'Consultant',
    directorName: 'DR. DIRECTOR OF MEDICAL ADMINISTRATION',
    weekendDays: const [6, 7],
    coverage: const {
      1: ['A', 'A*', 'B'],
      2: ['A', 'A*', 'B'],
      3: ['A', 'A*', 'B'],
      4: ['A', 'A*', 'B'],
      5: ['A', 'A*', 'B'],
      6: ['A', 'B'],
      7: ['A', 'B'],
    },
    shiftCodes: const [
      ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
      ShiftCode(code: 'A*', startMin: 11 * 60, endMin: 19 * 60),
      ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60),
      ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true),
      ShiftCode(code: 'C', startMin: 23 * 60, endMin: 7 * 60, night: true),
      ShiftCode(code: 'S', startMin: 8 * 60, endMin: 14 * 60, noHours: true),
    ],
    doctors: list,
  );
}

/// A month with every post filled, round-robin, so the grid is dense the way a
/// real month is. Layout is what is being measured, not fairness.
MonthSchedule _month(DepartmentConfig config, int year, int month) {
  final days = <String, List<Slot>>{};
  final last = DateTime(year, month + 1, 0).day;
  var rot = 0;
  for (var d = 1; d <= last; d++) {
    final date = DateTime(year, month, d);
    final posts = config.coverage[date.weekday] ?? const <String>[];
    days[dateKey(date)] = [
      for (final code in posts)
        Slot(code: code, doctorId: config.doctors[rot++ % config.doctors.length].id),
    ];
  }
  final posts = days.values.fold<int>(0, (a, day) => a + day.length);
  return MonthSchedule(
    year: year,
    month: month,
    days: days,
    report: GenerationReport(
      required: posts,
      filled: posts,
      targets: {for (final d in config.doctors) d.id: d.targetShifts},
      capacity: config.doctors.fold<int>(0, (a, d) => a + d.targetShifts),
      baseRequirement: posts,
      requirement: posts,
    ),
    seed: year * 100 + month,
    solverVersion: 'print-fit',
  );
}

void main(List<String> args) {
  final out = Directory(args.isEmpty ? '/tmp/printfit' : args.first)
    ..createSync(recursive: true);
  // Which departments to render is an argument, not a fixed sweep. The loop
  // used to stop at twenty, so a thirty-doctor department - the size rule 50 is
  // hardest on, and the one the sheet is most likely to break on - was never
  // measured at all. With no counts given the sweep below runs, so a caller
  // that passes only a directory keeps working.
  final asked = <int>[
    for (final a in args.skip(1))
      if (int.tryParse(a) != null) int.parse(a),
  ];
  // The default sweep is the original 6 to 20 plus 30, because the workflow
  // that prints these files loops over 6..20 and 30 and treats a missing 30 as
  // a warning: leaving 30 out of the default would mean the largest department
  // is measured only by a warning that says it was not measured. Passing counts
  // on the command line still overrides this entirely.
  final counts = asked.isEmpty
      ? [for (var n = 6; n <= 20; n++) n, 30]
      : asked;
  for (final n in counts) {
    final config = _department(n);
    final schedule = _month(config, 2027, 1);
    final file = File('${out.path}/doctors-$n.html')
      ..writeAsStringSync(Exporter.html(config, schedule, title: 'DUTY ROTA'));
    stdout.writeln('$n\t${Exporter.pageCount(config, schedule)}\t${file.path}');
  }
}
