// Measures the printed sheet against the department's own sheet: doctors as
// rows, one code per day cell, a single shifts column, the blocks below the
// grid, and the type sizes fixed (rule 50). Pure Dart, no device:
//   dart run tool/sheet_probe.dart
import 'dart:convert';
import 'dart:io';

import 'package:resus_rota/src/export/exporter.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig fixture(String path) => DepartmentConfig.fromJson(
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>);

MonthSchedule synthetic(DepartmentConfig c, int year, int month) {
  final days = <String, List<Slot>>{};
  final count = DateTime.utc(year, month + 1, 0).day;
  var n = 0;
  for (var d = 1; d <= count; d++) {
    final key = '$year-${month.toString().padLeft(2, '0')}-'
        '${d.toString().padLeft(2, '0')}';
    final slots = <Slot>[];
    for (final code in c.postsFor(DateTime.utc(year, month, d))) {
      slots.add(Slot(
          code: code,
          doctorId:
              c.doctors.isEmpty ? null : c.doctors[n++ % c.doctors.length].id));
    }
    days[key] = slots;
  }
  return MonthSchedule(
    year: year,
    month: month,
    days: days,
    report: const GenerationReport(required: 0, filled: 0),
    seed: 1,
    solverVersion: 'probe',
  );
}

/// A department of [n] doctors whose numbers add up to the posts the month has,
/// so the sheet never prints a difference next to a name.
int monthPosts(DepartmentConfig c, int year, int month) {
  var n = 0;
  for (var d = 1; d <= DateTime.utc(year, month + 1, 0).day; d++) {
    n += c.postsFor(DateTime.utc(year, month, d)).length;
  }
  return n;
}

DepartmentConfig withDoctors(DepartmentConfig base, int n, int posts) {
  final per = posts ~/ n;
  final extra = posts - per * n;
  return base.copyWith(doctors: [
    for (var i = 0; i < n; i++)
      base.doctors[i % base.doctors.length].copyWith(
        id: 'x$i',
        name: 'Dr. Test ${i + 1}',
        targetShifts: per + (i < extra ? 1 : 0),
        pins: const [],
        unavailableDates: const [],
      ),
  ]);
}

var failures = 0;
void check(String what, bool ok, [String detail = '']) {
  if (!ok) failures++;
  stdout.writeln('${ok ? 'PASS' : 'FAIL'} $what'
      '${detail.isEmpty ? '' : ' - $detail'}');
}

void main() {
  final base = fixture('assets/fixtures/example_department.json');
  final nine = withDoctors(base, 9, monthPosts(base, 2027, 1));
  final thirty = withDoctors(base, 30, monthPosts(base, 2027, 1));
  final s9 = synthetic(nine, 2027, 1);
  final s30 = synthetic(thirty, 2027, 1);
  File('/tmp/sheet_nine.html')
      .writeAsStringSync(Exporter.html(nine, s9, paperSize: 'A4'));
  File('/tmp/sheet_thirty.html')
      .writeAsStringSync(Exporter.html(thirty, s30, paperSize: 'A4'));

  final h9 = File('/tmp/sheet_nine.html').readAsStringSync();
  final h30 = File('/tmp/sheet_thirty.html').readAsStringSync();

  Set<String> sizesIn(String html) =>
      RegExp(r'font-size: ([0-9.]+pt)').allMatches(html).map((m) => m.group(1)!).toSet();

  final p9 = Exporter.pageCount(nine, s9);
  final p30 = Exporter.pageCount(thirty, s30);

  check('nine doctors fit one page', p9 == 1, '$p9');
  check('thirty doctors fit within two pages', p30 <= 2, '$p30');
  check('the type sizes are the declared set, whatever the doctor count',
      sizesIn(h9).containsAll(Exporter.typeSizes) &&
          sizesIn(h30).containsAll(Exporter.typeSizes),
      '${sizesIn(h9)} vs ${sizesIn(h30)}');
  check('the month reconciles', Exporter.reconcile(thirty, s30).isEmpty,
      '${Exporter.reconcile(thirty, s30)}');

  final divs = h30.split('<div class="page">').skip(1).toList();
  check('the page count is the number of pages written', divs.length == p30);
  for (var i = 0; i < divs.length; i++) {
    final div = divs[i];
    check('page ${i + 1} carries hospital, department and month',
        div.contains(base.hospital) &&
            div.contains(base.name) &&
            div.contains('JANUARY 2027'));
    check('page ${i + 1} carries the column headings',
        div.contains('No.') && div.contains('Days') && div.contains('Shifts'));
    check('page ${i + 1} says page ${i + 1} of ${divs.length}',
        div.contains('page ${i + 1} of ${divs.length}'));
    check('page ${i + 1} has no row split across the break',
        '<tr'.allMatches(div).length == '</tr>'.allMatches(div).length);
  }
  final last = divs.last;
  check('the legend closes the sheet', last.contains('LEGEND:'));
  check('the leave block closes the sheet', last.contains('Doctors on leave'));
  check('the contact block closes the sheet', last.contains('Contact info'));
  check('the signature lines close the sheet',
      last.contains('Chief') && last.contains('Director'));
  final names = RegExp(r'<td class="name">').allMatches(h30).length;
  check('every doctor appears exactly once', names == 30, '$names rows');

  stdout.writeln('nine doctors: pages A4=$p9');
  stdout.writeln('thirty doctors: pages A4=$p30, A3='
      '${Exporter.pageCount(thirty, s30, paperSize: 'A3')}');
  stdout.writeln(failures == 0 ? 'ALL PASS' : '$failures FAILURES');
  exit(failures == 0 ? 0 : 1);
}
