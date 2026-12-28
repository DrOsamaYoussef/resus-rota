// His instruction of 28 December 2026: a setting that changes a number the head
// reads on the month cannot stay off the screen.
//
// prorateTarget was the one that decided whether a number written on a month
// survived the build, and no screen showed it: it is not in lib/src/ui or the
// language table before this change.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/l10n/l10n.dart';

void main() {
  test('the proration switch has a name and a sentence in both languages',
      () async {
    final en = await const L10nDelegate().load(const Locale('en'));
    final ar = await const L10nDelegate().load(const Locale('ar'));
    expect(en.t('prorateTarget'), isNot('prorateTarget'),
        reason: 'an untranslated key reaches the screen as its own name');
    expect(ar.t('prorateTarget'), isNot('prorateTarget'));
    expect(en.t('prorateTargetNote').toLowerCase(), contains('default'),
        reason: 'the sentence has to say it governs the default, not a written '
            'month number');
    expect(ar.t('prorateTargetNote'), contains('الافتراضي'));
  });
}
