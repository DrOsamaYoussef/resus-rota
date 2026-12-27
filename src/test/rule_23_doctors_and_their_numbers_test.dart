// Rule 23: the doctors and their numbers.
//
// The assertion, as the compliance table states it: a department of eight
// doctors with their numbers set in the panel, the month is built, and each
// doctor's count equals his number exactly - and any excess is marked overtime.
// It fails when a doctor takes more than his number without that marking.
// This file measures it rather than repeating the note that it breaks: the
// numbers come from the report's own perDoctor and targets, and the overtime
// marking is read from the report notes (code + params), not from a comment.
//
// Written 27 December 2026 on branch rule36-share, for the rule-numbered suite.

import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => DepartmentConfig(
      id: 'dept-rule23',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: {
        for (var weekday = 1; weekday <= 7; weekday++)
          weekday: const ['A', 'A*', 'N', 'B'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 8 * 60, endMin: 20 * 60, label: 'Day', distributable: true),
        ShiftCode(code: 'A*', startMin: 11 * 60, endMin: 23 * 60, label: 'Late', distributable: true),
        ShiftCode(code: 'B', startMin: 15 * 60, endMin: 3 * 60, label: 'Evening', distributable: true),
        ShiftCode(code: 'N', label: 'Night', startMin: 20 * 60, endMin: 8 * 60, night: true),
      ],
      doctors: [
        for (var i = 1; i <= 8; i++)
          Doctor(id: 'doc-$i', name: 'Dr $i', targetShifts: 14),
      ],
    );

/// Every note on the report, flattened to one searchable string per note, so a
/// doctor named inside a list param (doctors: [doc-1, doc-2]) is still found.
List<String> _flattenedNotes(GenerationReport report) => [
      for (final note in report.notes)
        '${note.code} ${note.params.values.map((v) => '$v').join(' ')}',
    ];

void main() {
  test('rule 23: every doctor gets his number, and an excess is marked overtime', () {
    final department = _department();
    final month = RosterEngine(department, seed: 2301).generate(2026, 12);
    final report = month.report;
    final notes = _flattenedNotes(report);

    final table = <String>[];
    final unmarkedExcess = <String>[];
    final silentShort = <String>[];

    for (final doctor in department.doctors) {
      final target = report.targets[doctor.id] ?? doctor.targetShifts;
      final counted = report.perDoctor[doctor.id] ?? 0;
      final overtimeMarked = notes.any((n) =>
          n.toLowerCase().contains('overtime') && n.contains(doctor.id));
      final namedAtAll = notes.any((n) => n.contains(doctor.id));

      table.add('${doctor.id}: $counted of $target'
          '${overtimeMarked ? ' (overtime marked)' : ''}');
      if (counted > target && !overtimeMarked) {
        unmarkedExcess.add('${doctor.id}: $counted of $target, no overtime note');
      }
      if (counted < target && !namedAtAll) {
        silentShort.add('${doctor.id}: $counted of $target, not named on the report');
      }
    }

    final detail = 'counts: ${table.join(' · ')}\n'
        'notes: ${notes.isEmpty ? '(none)' : notes.join(' | ')}';

    expect(unmarkedExcess, isEmpty,
        reason: 'rule 23: a doctor over his number with no overtime marking.\n$detail');
    expect(silentShort, isEmpty,
        reason: 'rule 23: a doctor under his number and the report never names him.\n$detail');
  });
}
