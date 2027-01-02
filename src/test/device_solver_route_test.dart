// The device solver's route, its request and its answers - the three parts that
// decide whether a month is built on the phone, and what the app then says about
// it. None of them needs a WebView, a server or a phone, which is why they are
// tested here rather than by hand.
//
// What this does not prove: that the page loads in an Android WebView, that the
// wasm runtime compiles on his phone, and that a real month comes back in
// reasonable time. Those need the device, and he is the one who tests on it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/device_engine.dart';
import 'package:resus_rota/src/engine/device_solve.dart';
import 'package:resus_rota/src/engine/engine_route.dart';
import 'package:resus_rota/src/model/model.dart';

GenerationReport report() => const GenerationReport(required: 0, filled: 0);

MonthSchedule month() => MonthSchedule(
      year: 2027,
      month: 1,
      days: <String, List<Slot>>{},
      report: report(),
      solverVersion: 'device:test',
    );

DepartmentConfig department({List<Doctor>? doctors, String? logo}) =>
    DepartmentConfig(
      id: 'dept',
      name: 'Emergency',
      hospital: 'Example Hospital',
      coverage: const {
        1: ['A', 'C'],
        2: ['A', 'C'],
        3: ['A', 'C'],
        4: ['A', 'C'],
        5: ['A', 'C'],
        6: ['A', 'C'],
        7: ['A', 'C'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', label: 'Morning', startMin: 420, endMin: 900),
        ShiftCode(code: 'C', label: 'Night', startMin: 1380, endMin: 420),
      ],
      doctors: doctors ??
          const [
            Doctor(
              id: 'd1',
              name: 'Dr. One',
              targetShifts: 12,
              leave: [LeaveRange(from: '2027-01-05', to: '2027-01-07')],
            ),
            Doctor(id: 'd2', name: 'Dr. Two', targetShifts: 12),
          ],
      weekendDays: const [5, 6],
      logoDataUri: logo,
    );

Map<String, dynamic> doctorsOf(Map<String, dynamic> request) => {
      for (final row in ((request['config'] as Map)['doctors'] as List))
        (row as Map)['id'] as String: row.cast<String, dynamic>(),
    };

void main() {
  group('the route', () {
    test('the offline scaffold is not in the order at all', () {
      // His decision, 2 January 2027: «الغي قاعدة الاوف لاين». One engine builds
      // the app's months. The scaffold is not last in the list, it is not in it.
      expect(engineOrder(hasServer: false), [EnginePath.device]);
      expect(engineOrder(hasServer: true),
          [EnginePath.server, EnginePath.device]);
      expect(EnginePath.values, isNot(contains('offline')));
    });

    test('with a server the server is asked first', () {
      expect(engineOrder(hasServer: true).first, EnginePath.server);
    });

    test('an unreachable server selects the device, and the scaffold is never asked',
        () async {
      final asked = <EnginePath>[];
      final route = EngineRoute(identity: const EngineIdentity(device: 'x', server: 'x'), hasServer: true, run: (path) async {
        asked.add(path);
        if (path == EnginePath.server) return const EngineAttempt.unavailable();
        return EngineAttempt.month(month());
      });
      final result = await route.build();
      expect(result.path, EnginePath.device);
      expect(result.month, isNotNull);
      expect(asked, [EnginePath.server, EnginePath.device]);
    });

    test('no server at all builds on the device without trying the server',
        () async {
      final asked = <EnginePath>[];
      final route = EngineRoute(identity: const EngineIdentity(device: 'x', server: 'x'), hasServer: false, run: (path) async {
        asked.add(path);
        return EngineAttempt.month(month());
      });
      final result = await route.build();
      expect(result.path, EnginePath.device);
      expect(asked, [EnginePath.device]);
    });

    test('no engine at all is no month, and the screen gets a reason', () async {
      // The other half of the same decision: with the server unreachable and the
      // device engine not proven current, nothing is built. Not a scaffold, not
      // a draft - no month, and a sentence the head can read.
      final asked = <EnginePath>[];
      final route = EngineRoute(
          identity: const EngineIdentity(device: 'x', server: 'y'),
          hasServer: true,
          run: (path) async {
            asked.add(path);
            return const EngineAttempt.unavailable('the engine did not answer');
          });
      final result = await route.build();
      expect(result.month, isNull, reason: 'no engine, no month');
      expect(result.path, isNull);
      expect(asked, [EnginePath.server],
          reason: 'the device is skipped while its engine is not proven, and '
              'there is nothing after it');
      expect(result.unavailableReason, isNotNull,
          reason: 'the screen has to be able to say why there is no month');
    });

    test('a refusal ends the route and no other engine is asked', () async {
      final asked = <EnginePath>[];
      final route = EngineRoute(identity: const EngineIdentity(device: 'x', server: 'x'), hasServer: false, run: (path) async {
        asked.add(path);
        return const EngineAttempt.refused(
            'pin cannot be honoured: d1 is pinned to C');
      });
      final result = await route.build();
      expect(result.month, isNull);
      expect(result.refusal, contains('pin cannot be honoured'));
      expect(asked, [EnginePath.device]);
    });

    test('a solve stopped by the safety limit saves nothing and says why',
        () async {
      // The device engine has to be proven current for the device path to be
      // asked at all; this test is about the timeout verdict, not about that
      // check, so the identity says the two engines match.
      final route = EngineRoute(
          hasServer: false,
          identity: const EngineIdentity(device: 'x', server: 'x'),
          run: (path) async => const EngineAttempt.timedOut());
      final result = await route.build();
      expect(result.month, isNull);
      expect(result.timedOut, isTrue);
    });

    test('a month the head stopped saves nothing and falls to nothing',
        () async {
      final asked = <EnginePath>[];
      final route = EngineRoute(identity: const EngineIdentity(device: 'x', server: 'x'), hasServer: true, run: (path) async {
        asked.add(path);
        if (path == EnginePath.server) return const EngineAttempt.unavailable();
        return const EngineAttempt.stopped();
      });
      final result = await route.build();
      expect(result.month, isNull);
      expect(result.stopped, isTrue);
      expect(asked, [EnginePath.server, EnginePath.device]);
    });
  });

  group('the request the phone is given', () {
    test('leave becomes the dates the model reads, inside this month only', () {
      final request = deviceSolveRequest(department(), 2027, 1);
      final doctors = doctorsOf(request);
      expect(doctors['d1']!['unavailableDates'],
          ['2027-01-05', '2027-01-06', '2027-01-07']);
      // A doctor with no leave carries an empty list, not a missing one.
      expect(doctors['d2']!['unavailableDates'], isEmpty);
    });

    test('leave that starts before the month is clipped to it', () {
      final config = department(doctors: const [
        Doctor(
          id: 'd1',
          name: 'Dr. One',
          targetShifts: 12,
          leave: [LeaveRange(from: '2026-12-30', to: '2027-01-02')],
        ),
      ]);
      final request = deviceSolveRequest(config, 2027, 1);
      expect(doctorsOf(request)['d1']!['unavailableDates'],
          ['2027-01-01', '2027-01-02']);
    });

    test('the days already worked become pins, so rule 27 holds on the phone',
        () {
      final standing = MonthSchedule(
        year: 2027,
        month: 1,
        days: {
          '2027-01-01': [Slot(code: 'A', doctorId: 'd1')],
          '2027-01-02': [Slot(code: 'C', doctorId: 'd2')],
          '2027-01-03': [Slot(code: 'A', doctorId: 'd2')],
        },
        report: report(),
      );
      final request = deviceSolveRequest(department(), 2027, 1,
          existing: standing, frozenUntil: DateTime(2027, 1, 3));
      final doctors = doctorsOf(request);
      // 1 and 2 have passed; 3 has not, so it is not pinned.
      expect(doctors['d1']!['pins'], [
        {'date': '2027-01-01', 'code': 'A'}
      ]);
      expect(doctors['d2']!['pins'], [
        {'date': '2027-01-02', 'code': 'C'}
      ]);
    });

    test("the head's own pins survive alongside the frozen days", () {
      final config = department(doctors: const [
        Doctor(
          id: 'd1',
          name: 'Dr. One',
          targetShifts: 12,
          pins: [Pin(date: '2027-01-10', code: 'C')],
        ),
      ]);
      final standing = MonthSchedule(
        year: 2027,
        month: 1,
        days: {
          '2027-01-01': [Slot(code: 'A', doctorId: 'd1')],
        },
        report: report(),
      );
      final request = deviceSolveRequest(config, 2027, 1,
          existing: standing, frozenUntil: DateTime(2027, 1, 2));
      expect(doctorsOf(request)['d1']!['pins'], [
        {'date': '2027-01-10', 'code': 'C'},
        {'date': '2027-01-01', 'code': 'A'},
      ]);
    });

    test("the settings go in the model's own shape and the logo is not sent",
        () {
      final request = deviceSolveRequest(
          department(logo: 'data:image/png;base64,AAAA'), 2027, 1);
      final sent = request['config'] as Map<String, dynamic>;
      expect(sent.containsKey('logoDataUri'), isFalse);
      expect((sent['shiftCodes'] as List).first['start'], '07:00');
      expect((sent['coverage'] as Map)['1'], ['A', 'C']);
      expect(request['year'], 2027);
      expect(request['month'], 1);
      expect(request['seed'], 202701);
    });

    test("building the request never writes to the department's own settings",
        () {
      final config = department();
      final standing = MonthSchedule(
        year: 2027,
        month: 1,
        days: {
          '2027-01-01': [Slot(code: 'A', doctorId: 'd1')],
        },
        report: report(),
      );
      deviceSolveRequest(config, 2027, 1,
          existing: standing, frozenUntil: DateTime(2027, 1, 2));
      expect(config.doctors.first.pins, isEmpty);
      expect(config.doctors.first.unavailableDates, isEmpty);
    });
  });

  group('the answers the page gives', () {
    DeviceSolveSession answer(String payload) {
      final session = DeviceSolveSession(const {});
      session.onMessage('{"handler":"rotaResult","payload":$payload}');
      return session;
    }

    test('a proven month is a month and is not marked provisional', () async {
      final session = answer(
          '{"proven":true,"status":"OPTIMAL","solverVersion":"ortools-9.15.6755/cpsat-wasm-1",'
          '"assignments":[{"date":"2027-01-01","code":"A","doctorId":"d1"}]}');
      final outcome = await session.outcome;
      expect(outcome.kind, DeviceSolveKind.proven);
      final made = deviceSchedule(department(), 2027, 1, outcome.result!);
      expect(made.provisional, isFalse);
      expect(made.solverVersion, 'device:ortools-9.15.6755/cpsat-wasm-1');
      expect(made.days['2027-01-01']!.first.doctorId, 'd1');
    });

    test('a feasible month is kept and marked, not thrown away', () async {
      final session = answer(
          '{"proven":false,"status":"FEASIBLE","assignments":[{"date":"2027-01-01","code":"A","doctorId":"d1"}]}');
      final outcome = await session.outcome;
      expect(outcome.kind, DeviceSolveKind.partial);
      expect(outcome.carriesMonth, isTrue);
      final made = deviceSchedule(department(), 2027, 1, outcome.result!);
      expect(made.provisional, isTrue);
      expect(made.days['2027-01-01']!.first.doctorId, 'd1');
    });

    test("an infeasible answer is a refusal with the solver's reason", () async {
      final session = answer(
          '{"status":"INFEASIBLE","proven":false,"assignments":[],"reason":"no month satisfies these rules and pins"}');
      final outcome = await session.outcome;
      expect(outcome.kind, DeviceSolveKind.refused);
      expect(outcome.message, contains('no month satisfies'));
      expect(outcome.fallsBackToCloud, isFalse);
    });

    test('a page that never came up is a failure, which is the quiet path',
        () async {
      final session = DeviceSolveSession(const {});
      session.fail('the solver page did not load');
      final outcome = await session.outcome;
      expect(outcome.kind, DeviceSolveKind.failed);
      expect(outcome.fallsBackToCloud, isTrue);
    });
  });
}
