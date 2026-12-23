import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/month_engine.dart';
import 'package:resus_rota/src/ui/generate.dart';

/// What the banner beside a fallback month may say.
///
/// Split on 22 Dec 2026, at the sweep's reading of the live screen: a month
/// built offline after the request never got an answer was labelled with a Dart
/// exception -
///   "The engine could not be reached, so this month was built offline and is
///    provisional · ClientException: Failed to fetch,
///    uri=https://engine.resuspass.com/solve"
/// The engine's own words are the useful half and stay; the exception text is
/// not a sentence a doctor can use, so it goes to the console instead.
void main() {
  test('the engine\'s own words travel', () {
    expect(unavailableMessageFor(const EngineUnavailable('server said 503')),
        'server said 503');
  });

  test('a transport failure says nothing of its own', () {
    final transport = Exception(
        'ClientException: Failed to fetch, uri=https://engine.resuspass.com/solve');
    expect(unavailableMessageFor(transport), isNull);
  });

  test('no exception class name can reach the banner', () {
    for (final error in <Object>[
      Exception('boom'),
      StateError('Bad state: No element'),
      const FormatException('unexpected end of input'),
    ]) {
      final said = unavailableMessageFor(error);
      expect(said, isNull, reason: '${error.runtimeType} must not be shown');
    }
  });
}
