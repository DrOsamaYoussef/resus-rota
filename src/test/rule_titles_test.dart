import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/build_stamp.dart';
import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/ui/rule_titles.dart';
import 'package:resus_rota/src/ui/shell.dart';
import 'package:resus_rota/src/validation/validator.dart';

/// A rule's heading is read first, so it is read in the reader's language, and
/// a row of parts keeps one order whatever scripts its parts are written in
/// (his report, 27 December 2026).
void main() {
  late L10n en;
  late L10n ar;

  setUpAll(() async {
    en = await const L10nDelegate().load(const Locale('en'));
    ar = await const L10nDelegate().load(const Locale('ar'));
  });

  test('every rule in the document has an Arabic title', () {
    final missing = [
      for (var rule = 1; rule <= BuildStamp.ruleCount; rule++)
        if (!hasRuleTitle(rule)) rule
    ];
    expect(missing, isEmpty,
        reason: 'an Arabic screen falls back to the document\'s English for a '
            'rule with no Arabic title, and a heading in English is a sentence '
            'the doctor cannot read');
  });

  test('the Arabic title is what an Arabic screen shows, the record is not', () {
    const record = 'Blocks: a ceiling that is reported';
    final arabic = ruleTitle(37, record, arabic: true);
    expect(arabic, isNot(record));
    expect(arabic, isNotEmpty);
    expect(ruleTitle(37, record, arabic: false), record);
  });

  test('a rule with no Arabic title falls back to the record, never to blank',
      () {
    expect(ruleTitle(999, 'Some future rule', arabic: true), 'Some future rule');
  });

  test('a row that starts with a Latin name is laid out in one order', () {
    final line = breachLines(ar, [
      const RuleBreach('19 consecutive days off', doctor: 'Dr Samir Khoury'),
    ]).single;
    expect(line.startsWith('\u2066') && line.endsWith('\u2069'), isTrue,
        reason: 'without one base direction the name lands at the far end of '
            'the row and the numbers on both sides of it stop meaning anything');
    expect(line.indexOf('Dr Samir Khoury'), lessThan(line.indexOf('19')));
  });

  test('a row that starts in Arabic is left with the page', () {
    final line = breachLines(ar, [
      const RuleBreach('19 consecutive days off', doctor: 'د. سمير'),
    ]).single;
    expect(line.startsWith('\u2066'), isFalse);
  });

  test('an English page is untouched', () {
    final line = breachLines(en, [
      const RuleBreach('19 consecutive days off', doctor: 'Dr Samir Khoury'),
    ]).single;
    expect(line, 'Dr Samir Khoury - 19 consecutive days off');
  });
}
