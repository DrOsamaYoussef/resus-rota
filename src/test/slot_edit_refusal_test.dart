// A refusal is said as a refusal, not as a save.
//
// Measured on the build of 27 December 2026 at 13:25: saving a cell in an
// approved month answered "Saved. Approval will record this: that month is
// approved and locked", and the grid still held the old shift. The refusal and
// the breach came back as one string, so the sheet could not tell them apart.
//
// A breach (rule 1 and up) is "saved, and this is what it cost". A refusal
// (rule 0) is "not saved, and here is why".

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/slot_edit.dart';

void main() {
  const english = L10n(Locale('en'), {});

  test('a refusal is not dressed as a save', () {
    final said = formatBreach(
        english,
        const SlotEditBreach.refusal(
            'an approved month is edited by the department account alone'));
    expect(said, 'an approved month is edited by the department account alone');
    expect(said.contains(english.t('editSavedRecorded')), isFalse);
    expect(said.contains(english.t('saved')), isFalse);
  });

  test('a breach still reads as a save with its cost', () {
    final said = formatBreach(
        english, const SlotEditBreach(20, 'the day is short of a doctor'));
    expect(said, contains(english.t('ruleWarning').split('{').first.trim()),
        reason: 'the rule line the sheet writes');
    expect(said.contains(english.t('editSavedRecorded').trim()), isFalse,
        reason: 'the prefix is the sheet\'s job, not the formatter\'s');
  });
}
