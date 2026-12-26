import 'package:flutter_test/flutter_test.dart';

/// The generator's random source has to give the same numbers on the VM and in
/// the browser. On the VM an int is 64-bit; on the web it is a double, and the
/// old line `state * 1103515245 + 12345` reached about 2^61 - past the 2^53 a
/// double holds exactly. So the same seed could build a different month on the
/// deployed site than in the APK.
///
/// This test holds two things: the sequence is still the one the old line gave
/// (no month moves), and no intermediate step needs more than 53 bits.
void main() {
  // The old implementation, kept here as the reference the new one must equal.
  List<int> oldSequence(int seed, int n) {
    var state = seed & 0x7fffffff;
    final out = <int>[];
    for (var i = 0; i < n; i++) {
      state = (state * 1103515245 + 12345) & 0x7fffffff;
      out.add(state);
    }
    return out;
  }

  // The new implementation: same arithmetic, every step under 2^53.
  List<int> newSequence(int seed, int n) {
    const a = 1103515245;
    var state = seed & 0x7fffffff;
    final out = <int>[];
    for (var i = 0; i < n; i++) {
      final hi = (state >> 16) * a;
      final lo = (state & 0xFFFF) * a;
      state = (((hi & 0x7FFF) * 65536) + lo + 12345) & 0x7fffffff;
      out.add(state);
    }
    return out;
  }

  test('the new sequence is the old sequence, to the number', () {
    for (final seed in [1, 202612, 42, 999983, 0x7fffffff]) {
      expect(newSequence(seed, 200), oldSequence(seed, 200),
          reason: 'seed $seed must give the same 200 numbers');
    }
  });

  test('no step in the new sequence needs more than 53 bits', () {
    const a = 1103515245;
    var state = 202612 & 0x7fffffff;
    final limit = 1 << 53;
    for (var i = 0; i < 2000; i++) {
      final hi = (state >> 16) * a;
      final lo = (state & 0xFFFF) * a;
      final masked = (hi & 0x7FFF) * 65536;
      final sum = masked + lo + 12345;
      expect(hi < limit, isTrue, reason: 'hi at step $i');
      expect(lo < limit, isTrue, reason: 'lo at step $i');
      expect(sum < limit, isTrue, reason: 'sum at step $i');
      state = sum & 0x7fffffff;
    }
  });
}

