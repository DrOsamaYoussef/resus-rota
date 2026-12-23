import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/month_engine.dart';
import 'package:resus_rota/src/model/model.dart';

/// An engine that cannot be reached must not answer with a month.
///
/// The defect that cost this evening was a client that asked for a month that
/// could not be complete and then showed it. This is the other half of that
/// guard: when the engine is not there at all, the client must fail rather than
/// quietly hand back a coverage-only month dressed as the answer. The address
/// below resolves nowhere, so the test needs no working network and no server.
void main() {
  test('an unreachable engine throws instead of returning a month', () async {
    final config = DepartmentConfig(
      id: 'dept-unreachable',
      name: 'Accident and Emergency',
      hospital: 'Example Regional Hospital',
      shiftCodes: const [
        ShiftCode(code: 'A', label: 'Morning', startMin: 420, endMin: 900),
      ],
      coverage: const {1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A']},
      doctors: const [
        Doctor(id: 'd1', name: 'Dr Omar Farouk', targetShifts: 18, allowedCodes: ['A']),
      ],
    );
    final engine = RemoteEngine(Uri.parse('https://engine.invalid'));
    await expectLater(
      engine.generate(config, 2027, 1),
      throwsA(anything),
      reason: 'no month may come back from an engine that was never reached',
    );
  }, timeout: const Timeout(Duration(minutes: 1)));
}
