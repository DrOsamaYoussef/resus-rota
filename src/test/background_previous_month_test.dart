import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/background.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// The build left the screen's thread; it must not leave the month behind.
///
/// BackgroundGeneration did not carry previousMonth at all, and RosterEngine
/// uses it: rule 16 reads the tail of the month before so rest and run limits
/// are checked across the edge. A background build without it returns a
/// different month than the store used to produce - a silent change to the
/// roster, dressed up as a fix for a frozen screen. These two compare the paths
/// month for month through their own JSON, so a difference shows as a diff.
void main() {
  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-bg',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: [6, 7],
        coverage: {
          1: ['A', 'N'],
          2: ['A', 'N'],
          3: ['A', 'N'],
          4: ['A', 'N'],
          5: ['A', 'N'],
          6: ['A', 'N'],
          7: ['A', 'N'],
        },
        shiftCodes: [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
          ShiftCode(code: 'N', startMin: 20 * 60, endMin: 8 * 60, label: 'Night'),
        ],
        doctors: [
          Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
          Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
          Doctor(id: 'doc-three', name: 'Dr Three', targetShifts: 14),
          Doctor(id: 'doc-four', name: 'Dr Four', targetShifts: 14),
        ],
      );

  test('the background build is the same month as the direct build', () async {
    final previous =
        RosterEngine(department(), seed: 202611).generate(2026, 11);
    final direct = RosterEngine(department(),
            seed: 202612, previousMonth: previous)
        .generate(2026, 12);

    final background = await BackgroundGeneration()
        .run(department(), 2026, 12, seed: 202612, previousMonth: previous);

    expect(background, isNotNull,
        reason: 'the background build answered with nothing');
    expect(background!.toJson(), equals(direct.toJson()),
        reason: 'the month changed when the build left the screen thread: '
            'previousMonth did not travel with it');
  });

  test('with no month before, both paths still agree', () async {
    final direct =
        RosterEngine(department(), seed: 202612).generate(2026, 12);
    final background =
        await BackgroundGeneration().run(department(), 2026, 12, seed: 202612);

    expect(background, isNotNull);
    expect(background!.toJson(), equals(direct.toJson()));
  });
}
