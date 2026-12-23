// Diagnostic only: it asserts nothing and it never fails a build.
//
// It prints what the compiler resolved for the two defines the release build
// passes. The build stamp is the positive witness: if it reads 'unstamped',
// the defines did not reach the compiler at all, and a zero engine count in
// the bundle proves nothing about the code.
import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/config.dart';
import 'package:resus_rota/src/store/store.dart';

void main() {
  test('engine probe', () {
    // ignore: avoid_print
    print('ENGINE_PROBE engineUrl.length=${AppConfig.engineUrl.length} '
        'hasServer=${AppConfig.hasServer} '
        'buildStamp=${AppStore.buildStamp}');
  });
}
