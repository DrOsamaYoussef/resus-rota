// Rule 75: on an approved month the department's own account edits, and anyone
// else sends a request.
//
// His decision of 28 December 2026: the rule is about WHO edits, not whether an
// approved month may be edited at all. Before this, the month's grid let anyone
// edit an approved month and the month's list refused everyone - two answers to
// one question. Both now ask this one function.
//
// And a department no account has claimed yet is the local case the app ships
// with: it stays editable, and the month screen says so out loud rather than
// allowing it in silence.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/month_edit.dart';
import 'package:resus_rota/src/ui/slot_edit.dart';

void main() {
  group('rule 75: who edits an approved month', () {
    test('the owner edits an approved month', () {
      expect(
          canEditMonthAs(
            state: MonthState.approved,
            owner: 'account-owner',
            signedInUserId: 'account-owner',
          ),
          isTrue);
    });

    test('anyone else is refused on an approved month', () {
      expect(
          canEditMonthAs(
            state: MonthState.approved,
            owner: 'account-owner',
            signedInUserId: 'account-other',
          ),
          isFalse,
          reason: 'rule 75 names the primary account, not every account');
      expect(
          canEditMonthAs(
            state: MonthState.approved,
            owner: 'account-owner',
            signedInUserId: null,
          ),
          isFalse,
          reason: 'a signed-out hand is not the owner either');
    });

    test('a month that is not approved is everyone\'s, as it was', () {
      for (final state in [
        MonthState.draft,
        MonthState.saved,
        MonthState.inReview
      ]) {
        expect(
            canEditMonthAs(
                state: state, owner: 'account-owner', signedInUserId: null),
            isTrue,
            reason: '$state is not a signed month');
      }
    });

    test('an approved month no account owns stays editable', () {
      expect(
          canEditMonthAs(
              state: MonthState.approved,
              owner: null,
              signedInUserId: 'anyone'),
          isTrue,
          reason: 'the app ships with an unclaimed department; making it read '
              'only would be a new rule, not this one');
    });
  });

  group('rule 75: the allowance is said out loud', () {
    test('an approved month with no owner carries the notice', () {
      expect(needsOwnerNoticeAs(state: MonthState.approved, owner: null),
          isTrue);
      expect(needsOwnerNoticeAs(state: MonthState.approved, owner: ''),
          isTrue);
    });

    test('an owned month, or an unapproved one, carries no notice', () {
      expect(
          needsOwnerNoticeAs(
              state: MonthState.approved, owner: 'account-owner'),
          isFalse);
      expect(needsOwnerNoticeAs(state: MonthState.draft, owner: null), isFalse);
    });
  });

  group('rule 75: one door for the grid and the list', () {
    test('both edit hooks in month.dart ask canEditMonth', () {
      final source = File('lib/src/ui/month.dart').readAsStringSync();
      final grid = source.contains('onEditCell: config == null || !canEditMonth(');
      final list = source.contains('onTapSlot: config == null || !canEditMonth(');
      expect(grid, isTrue,
          reason: 'the grid must ask who is editing, not only whether there is '
              'a department');
      expect(list, isTrue,
          reason: 'the list must ask the same question, not refuse every '
              'non-draft month');
      expect(source.contains('month.state != MonthState.draft'),
          isFalse,
          reason: 'the old list-only refusal is gone: it answered a different '
              'question than the grid');
    });
  });
}
