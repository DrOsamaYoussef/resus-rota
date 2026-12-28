import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/generator.dart';

/// The search's deadline reaches the inner walk.
///
/// The deadline used to be checked between attempts only, while each attempt's
/// TABU walk had its own twenty-second ceiling. A search with one second left
/// spent twenty, so the last attempt could overrun the budget by nineteen
/// seconds - and on the page's own engine that is time the screen cannot paint.
/// One function answers the question now, and this is its four answers.
void main() {
  final now = DateTime(2026, 12, 28, 21, 0, 0);

  test('no deadline: the walk keeps its own twenty seconds', () {
    expect(innerWalkCapMs(null, now: now), 20000);
  });

  test('a deadline with less left than the ceiling wins', () {
    final deadline = now.add(const Duration(seconds: 5));
    expect(innerWalkCapMs(deadline, now: now), 5000);
  });

  test('a deadline further away than the ceiling does not extend the walk', () {
    final deadline = now.add(const Duration(minutes: 2));
    expect(innerWalkCapMs(deadline, now: now), 20000,
        reason: 'the budget may shorten a walk, never lengthen one');
  });

  test('a deadline already passed is zero, not a negative', () {
    final deadline = now.subtract(const Duration(seconds: 4));
    expect(innerWalkCapMs(deadline, now: now), 0);
  });
}
