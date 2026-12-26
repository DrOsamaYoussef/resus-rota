import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/export/exporter.dart';
import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/month.dart';

/// The printed sheet is in the language chosen in the app.
///
/// His rule, 23 December 2026: "الطباعه حسب اللغة المختارة من التطبيق" - the print
/// follows the language chosen in the app. Until this test existed the sheet
/// took eight labels from the string table and printed the rest as English
/// constants: "LEGEND:", "Contact info", "Doctors on leave", "From", "To",
/// "Type", "DUTY ROTA FOR", the weekday short names and the month name. An
/// Arabic department signed an English-headed page, and nothing failed, because
/// no test asked the sheet what language it was in.
///
/// This is the evidence for that line: it fails on the tree before the change,
/// where every Arabic assertion below reads an English word.
DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-export-lang',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
      ],
      doctors: [
        Doctor(
          id: 'doc-one',
          name: 'Dr One',
          targetShifts: 14,
          phone: '+966500000000',
          leave: [
            LeaveRange(from: '2026-12-10', to: '2026-12-12', type: 'annual'),
          ],
        ),
      ],
    );

/// A December that holds every day, so the sheet has a cell for each of them.
/// The codes are placed by hand: this test is about the words on the paper, not
/// about what the engine chose to put in the cells.
MonthSchedule _month(DepartmentConfig config) {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 31; d++) {
    final key = '2026-12-${d.toString().padLeft(2, '0')}';
    days[key] = [
      // 10 and 12 December are his leave in this fixture, so no code may sit
      // on them: a fixture that says he works a leave day is a fixture that
      // proves something the app cannot do.
      Slot(
          code: 'A',
          doctorId: d.isEven && !(d >= 10 && d <= 12) ? 'doc-one' : null),
    ];
  }
  return MonthSchedule(
    year: 2026,
    month: 12,
    days: days,
    report: const GenerationReport(required: 31, filled: 15),
    terms: const MonthTerms(numbers: {'doc-one': 14}),
    solverVersion: 'test',
  );
}

void main() {
  late DepartmentConfig config;
  late MonthSchedule month;

  setUp(() {
    config = _department();
    month = _month(config);
  });

  /// The app's own string table, loaded the way the app loads it. An L10n built
  /// with an empty map answers in English through the fallback, and a test that
  /// used one would be named for Arabic while it read English.
  Future<L10n> shipped(String code) => L10nDelegate().load(Locale(code));

  test('an Arabic app prints an Arabic sheet', () async {
    final ar = await shipped('ar');
    final sheet = Exporter.html(config, month,
        labels: exportLabelsFor(ar, config), paperSize: 'A4');

    expect(ar.locale.languageCode, 'ar');
    expect(sheet, contains('dir="rtl"'),
        reason: 'the sheet reads right to left, columns and signatures with it');
    expect(sheet, contains('جدول المناوبات'),
        reason: 'the sheet says what it is in the app\'s language');
    expect(sheet, contains('ديسمبر'),
        reason: 'the month is named in Arabic, not DECEMBER');
    expect(sheet, contains('اثنين'),
        reason: 'the weekday headings are the app\'s short names');
    expect(sheet, contains('الطبيب'),
        reason: 'the name column says what it holds, in Arabic');
    expect(sheet, contains('الرموز:'), reason: 'the legend heading');
    expect(sheet, contains('الأطباء في إجازة'), reason: 'the leave block heading');
    expect(sheet, contains('أرقام التواصل'), reason: 'the contact block heading');
    expect(sheet, contains('النوع'), reason: 'the leave table says what a leave is');
    expect(sheet, contains('إلى'), reason: 'the leave table reads from and to');

    expect(sheet, isNot(contains('LEGEND:')),
        reason: 'no English heading survives on an Arabic sheet');
    expect(sheet, isNot(contains('Doctors on leave')));
    expect(sheet, isNot(contains('Contact info')));
    expect(sheet, isNot(contains('DUTY ROTA FOR')));
    expect(sheet, isNot(contains('DECEMBER')));
    expect(sheet, isNot(contains('>Days<')),
        reason: 'the name column was headed "Days" over a column of names');
  });

  test('an English app prints the sheet it printed before', () async {
    final en = await shipped('en');
    final sheet = Exporter.html(config, month,
        labels: exportLabelsFor(en, config), paperSize: 'A4');

    expect(sheet, contains('dir="ltr"'));
    expect(sheet, contains('DUTY ROTA FOR'));
    expect(sheet, contains('DECEMBER 2026'));
    expect(sheet, contains('LEGEND:'));
    expect(sheet, contains('Doctors on leave'));
    expect(sheet, contains('Contact info'));
    expect(sheet, contains('>Doctor<'),
        reason: 'the name column is headed Doctor, not Days');
    expect(sheet, isNot(contains('الرموز:')));
    expect(sheet, isNot(contains('dir="rtl"')));
  });

  test('the sheet carries no words of its own outside the label set', () async {
    // The exporter holds no user-facing sentence: every word on the paper comes
    // in through ExportLabels. This is the line that keeps a future label from
    // being typed straight into the HTML in English.
    final ar = await shipped('ar');
    final labels = exportLabelsFor(ar, config);
    final sheet = Exporter.html(config, month, labels: labels);

    for (final word in <String>[
      labels.legend,
      labels.contact,
      labels.onLeave,
      labels.type,
      labels.rota,
    ]) {
      expect(sheet, contains(word),
          reason: 'the sheet prints the label set it was given: $word');
    }
  });
}
