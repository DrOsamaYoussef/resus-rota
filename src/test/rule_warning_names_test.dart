// A broken rule reaches the head with its number AND its name.
//
// His decision of 28 December 2026, item 1 of three: the warning that follows a
// hand edit named the rule by its number only ("rule 20: ..."), while the
// validator has carried a title table since rule 74 shipped without one. The
// name is looked up where it is shown, from that table, so a rule with no title
// fails here instead of reaching a screen.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/slot_edit.dart';
import 'package:resus_rota/src/build_stamp.dart';
import 'package:resus_rota/src/validation/validator.dart';

void main() {
  const english = L10n(Locale('en'), {});
  const arabic = L10n(Locale('ar'), {});

  test('the warning carries the number, the name and the sentence', () {
    final said = formatBreach(
        english, const SlotEditBreach(20, 'the day is short of a doctor'));

    expect(said, contains('20'));
    expect(said, contains(Validator.titleFor(20)));
    expect(said, contains('the day is short of a doctor'));
    expect(said.contains('rule 20:'),
        isFalse,
        reason: 'the number alone is the defect this replaces');
  });

  test('the Arabic warning carries the same three parts', () {
    final said = formatBreach(
        arabic, const SlotEditBreach(57, 'the cell was changed by hand'));

    expect(said, contains(Validator.titleFor(57)),
        reason: 'the rule name is not translated by the app yet; it is the '
            'same table in both languages and must not vanish in Arabic');
    expect(said, contains('the cell was changed by hand'));
    expect(said.contains('\u2066'), isTrue,
        reason: 'the rule number goes through the digit rule');
  });

  test('a refusal is not dressed as a rule', () {
    expect(formatBreach(english, const SlotEditBreach.refusal('no such cell')),
        'no such cell');
  });

  test('every rule in the title table has a name', () {
    final missing = <int>[];
    for (var rule = 1; rule <= BuildStamp.ruleCount; rule++) {
      if (Validator.titleFor(rule) == 'rule $rule') missing.add(rule);
    }
    expect(missing, isEmpty,
        reason: 'a rule shown as "rule N" is a rule nobody can look up; rule 74 '
            'shipped that way once already');
  });
}
