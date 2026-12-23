import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/month_engine.dart';
import 'package:resus_rota/src/model/model.dart';

/// Item 1: a value set in the panel is a value the month is built with.
///
/// The two fields this test covers were read by the engine and settable
/// nowhere - overtimeAcceptPercent and overtimeDays went to the solver from a
/// stored default nobody could change. The panel now writes both, and this is
/// the proof that the write reaches the month rather than stopping at the
/// screen: the month carries the department's settings as they stood when it was
/// built, so the value is in the month's own terms, not only in the live
/// department.
///
/// What this does NOT prove, said plainly: that tapping the stepper calls this
/// path. That is one onChanged wired the same way as the field above it, and it
/// is checked by reading the page, not by this test.
DepartmentConfig _department({
  int? overtimeAcceptPercent,
  List<String> overtimeDays = const [],
}) {
  return DepartmentConfig(
    id: 'dept-ed',
    name: 'ED',
    hospital: 'Example Hospital',
    headName: 'Dr Alpha',
    headTitle: 'Consultant',
    weekendDays: const [5, 6],
    coverage: const {
      1: ['A', 'B*'],
      2: ['A', 'B*'],
      3: ['A', 'B*'],
      4: ['A', 'B*'],
      5: ['A', 'B*'],
      6: ['A', 'B*'],
      7: ['A', 'B*'],
    },
    shiftCodes: const [
      ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
      ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true),
    ],
    rules: DeptRules(
      overtimeAcceptPercent: overtimeAcceptPercent,
      overtimeDays: overtimeDays,
    ),
    doctors: const [
      Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 10),
      Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 10),
    ],
    settingsVersion: 2,
  );
}

void main() {
  test('a month carries the overtime share and days it was built with',
      () async {
    final config = _department(
      overtimeAcceptPercent: 60,
      overtimeDays: const ['2027-01-09', '2027-01-16'],
    );
    final month = await const LocalGreedyEngine().generate(config, 2027, 1);

    final settings = month.terms.settings;
    expect(settings, isNotNull,
        reason: 'the month keeps the settings it was built under');

    final rules = (settings!['rules'] as Map).cast<String, dynamic>();
    expect(rules['overtimeAcceptPercent'], 60,
        reason: 'the share set in the panel is in the month, not only in the '
            'live department');
    expect(rules['overtimeDays'], ['2027-01-09', '2027-01-16'],
        reason: 'the days set in the panel reach the month the engine builds');
  });

  test('a different value gives a different month record', () async {
    final one = await const LocalGreedyEngine()
        .generate(_department(overtimeAcceptPercent: 60), 2027, 1);
    final other = await const LocalGreedyEngine()
        .generate(_department(overtimeAcceptPercent: 80), 2027, 1);

    final a = ((one.terms.settings!['rules'] as Map)['overtimeAcceptPercent']);
    final b = ((other.terms.settings!['rules'] as Map)['overtimeAcceptPercent']);
    expect(a, 60);
    expect(b, 80);
    expect(a, isNot(b),
        reason: 'two departments that set different shares do not carry the '
            'same record of what they set');
  });

  test('unset stays unset, so the engine\'s own default is not overwritten',
      () async {
    final month =
        await const LocalGreedyEngine().generate(_department(), 2027, 1);
    final rules = (month.terms.settings!['rules'] as Map).cast<String, dynamic>();
    expect(rules['overtimeAcceptPercent'], isNull,
        reason: 'a panel that has not been touched writes nothing');
    expect(rules['overtimeDays'], isEmpty);
  });
}
