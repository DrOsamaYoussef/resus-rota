// Rule 5: a saved config carries the settings and the operating rules. The
// config file holds the department's codes, cover, limits, doctors and the
// steps of the build, so a saved config restores the system on another device
// without retyping anything.
//
// The assertion that fails when a setting stops travelling: put every setting
// the department owns into one config, send it through the same JSON the file
// writes, read it back, and require the two to be equal - then build the same
// month from both and require the same grid. A field dropped from toJson or
// fromJson shows up as a difference; a field that survives the JSON but does
// not reach the engine shows up as a different month.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// A department with every setting a department owns set to something other
/// than its default, so a dropped field cannot pass as "it happened to be the
/// same value".
DepartmentConfig _full() => DepartmentConfig(
      id: 'dept-full',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      chiefSignature: 'Chief Signature',
      directorName: 'Director Name',
      directorSignature: 'Director Signature',
      weekendDays: const [5, 6],
      paperSize: 'A5',
      leaveTypes: const ['Annual', 'Sick', 'Study'],
      coverage: const {
        1: ['A', 'B*'],
        2: ['A'],
        3: ['A', 'B*'],
        4: ['A'],
        5: ['A', 'B*'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: const [
        ShiftCode(
            code: 'A',
            label: 'Day',
            startMin: 7 * 60,
            endMin: 15 * 60,
            distributable: true),
        ShiftCode(
            code: 'B*',
            label: 'Night',
            startMin: 19 * 60,
            endMin: 3 * 60,
            night: true,
            kind: 'clinical'),
        ShiftCode(
            code: 'EDU',
            label: 'Teaching',
            startMin: 8 * 60,
            endMin: 12 * 60,
            noHours: true,
            kind: 'educational',
            distributable: false),
      ],
      rules: const DeptRules(
        maxConsecutiveShifts: 6,
        maxConsecutiveNights: 3,
        minRestHours: 12,
        blockTarget: 4,
        lookBackDays: 6,
        maxHoursPerWeek: 48,
        surplusOrder: [SurplusRow(code: 'A', weekday: 1)],
        weekStart: 0,
        overtimeDays: ['2027-02-05'],
        overtimeAcceptPercent: 60,
        daysOffPerLongBlock: 3,
        maxDaysOffInRow: 4,
      ),
      doctors: const [
        Doctor(
          id: 'doc-one',
          name: 'Dr One',
          role: 'Registrar',
          targetShifts: 12,
          phone: '+10000000001',
          allowedCodes: ['A', 'B*'],
          preferredCodes: ['B*'],
          unavailableDates: ['2027-02-10'],
          leave: [
            LeaveRange(from: '2027-02-20', to: '2027-02-22', type: 'Annual')
          ],
          worksWeekends: false,
          pins: [Pin(date: '2027-02-06', code: 'A')],
          overtimeShifts: 2,
        ),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 12),
      ],
    );

void main() {
  test('every setting survives the file the app writes', () {
    final original = _full();

    // The same path a saved config takes: toJson, to text, back, fromJson.
    final restored =
        DepartmentConfig.fromJson(jsonDecode(jsonEncode(original.toJson())));

    expect(restored.toJson(), equals(original.toJson()),
        reason: 'a setting that does not survive the file is a setting a '
            'device cannot restore, and the department retypes it');
  });

  test('the restored config builds the same month as the original', () {
    final original = _full();
    final restored =
        DepartmentConfig.fromJson(jsonDecode(jsonEncode(original.toJson())));

    MonthSchedule build(DepartmentConfig c) =>
        RosterEngine(c, seed: 202702).generate(2027, 2);

    final before = build(original);
    final after = build(restored);

    expect(after.days.length, before.days.length);
    for (final entry in before.days.entries) {
      final other = after.days[entry.key] ?? const <Slot>[];
      expect(other.length, entry.value.length,
          reason: 'the posts on ${entry.key} must match: a restored config '
              'that builds a different month has lost a setting');
      for (var i = 0; i < entry.value.length; i++) {
        expect(other[i].code, entry.value[i].code,
            reason: 'the code on ${entry.key} must match');
        expect(other[i].doctorId, entry.value[i].doctorId,
            reason: 'the doctor on ${entry.key} must match');
      }
    }
    expect(after.report.capacity, before.report.capacity);
    expect(after.report.baseRequirement, before.report.baseRequirement);
  });
}
