import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/model/model.dart';

/// Rule 19: "A code is night if and only if its start is at or after the
/// night-start setting ... there is no near-night category."
///
/// Nothing in this file has been run: there is no Dart or Flutter toolchain in
/// the environment it was written in. CI runs `flutter test` and is the proof.
///
/// What it proves: the department's setting decides what a night is, in both
/// directions - a start before the setting is not a night however late it looks,
/// and a code flagged night that starts before the setting is not one either.
/// Every case below is a case where the shift's own `isNight` guess and the
/// department's answer disagree, because a fixture they agree on would pass
/// under either definition and prove nothing.
/// What it does not prove: that the consecutive-night limit reads the setting -
/// that is `_edgeAllows` in the engine, which needs a hand-built previous month
/// to reach and is checked by review here, not by a test.
DepartmentConfig _dept({int nightStart = 19 * 60}) =>
    DepartmentConfig(
      id: 'dept-night',
      name: 'Night',
      hospital: 'Test',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
      },
      shiftCodes: const [
        // 07:00-19:00: a day, under any setting.
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 19 * 60),
        // 18:30-02:30: the shift's own guess calls this a night. A department
        // whose night starts at 19:00 does not.
        ShiftCode(code: 'B*', startMin: 18 * 60 + 30, endMin: 2 * 60 + 30),
        // 23:00-07:00: a night wherever the window falls.
        ShiftCode(code: 'N', startMin: 23 * 60, endMin: 7 * 60),
        // 03:00-11:00: a night only when the setting is at or before 03:00.
        ShiftCode(code: 'E', startMin: 3 * 60, endMin: 11 * 60),
        // 17:00-23:00, flagged night by the department. The rule's "if and only
        // if" means the flag cannot make it one.
        ShiftCode(code: 'F', startMin: 17 * 60, endMin: 23 * 60, night: true),
      ],
      doctors: const [
        Doctor(id: 'd1', name: 'Dr One', targetShifts: 10),
      ],
      rules: DeptRules(nightStartMin: nightStart),
    );

void main() {
  group('the setting decides, not the shift', () {
    test('an 18:30 start is not a night when the night starts at 19:00', () {
      final config = _dept();
      expect(config.isNightShift('B*'), isFalse);
      // The shift's own clock times would say otherwise, which is why nothing
      // may use a guess for a rule. This tree has no ShiftCode.isNight getter -
      // the night definition lives on the config - so the assertion is written
      // against the raw times the guess would have used.
      final guess = config.shiftByCode('B*')!;
      expect(guess.startMin >= 18 * 60, isTrue,
          reason: 'the clock-time guess would call this a night');
    });

    test('a night flag cannot make a code a night before the setting', () {
      final config = _dept();
      expect(config.isNightShift('F'), isFalse);
    });

    test('an old file\'s flag still loads and still decides nothing', () {
      // A department saved before the flag was retired carries `night: true`.
      // It must load, and it must not change the month.
      final old = ShiftCode.fromJson(const {
        'code': 'F',
        'start': '17:00',
        'end': '23:00',
        'night': true,
      });
      expect(old.night, isTrue);
      expect(_dept().isNightShift(old.code), isFalse);
    });

    test('the flag is not written back, so no engine can honour it', () {
      // The device model takes `night: true` over the department's setting.
      // Not writing it is what stops that, without touching the device model.
      const flagged =
          ShiftCode(code: 'F', startMin: 17 * 60, endMin: 23 * 60, night: true);
      expect(flagged.toJson().containsKey('night'), isFalse);
    });

    test('a start after the setting is a night', () {
      expect(_dept().isNightShift('N'), isTrue);
    });
  });

  group('the setting is the whole window, with no end', () {
    test('a 22:00 start makes 23:00 a night and 03:00 not', () {
      // G-25 and R-44: the window has no end, so a shift that starts before
      // the setting is not a night however far into the small hours it runs.
      final config = _dept(nightStart: 22 * 60);
      expect(config.isNightShift('N'), isTrue); // 23:00
      expect(config.isNightShift('E'), isFalse); // 03:00
      expect(config.isNightShift('A'), isFalse); // 07:00
    });

    test('a 01:00 start puts every later start on the night side', () {
      // Not an accident of the fixture: with no end to the window, a setting
      // of 01:00 makes every start in this department a night.
      final config = _dept(nightStart: 1 * 60);
      expect(config.isNightShift('E'), isTrue); // 03:00
      expect(config.isNightShift('A'), isTrue); // 07:00
      expect(config.isNightShift('N'), isTrue); // 23:00
    });
  });
}
