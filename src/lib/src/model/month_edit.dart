import 'model.dart';

/// Rule 75: on an approved month the department's own account edits, and anyone
/// else sends a request instead.
///
/// His decision of 28 December 2026: the rule is about WHO edits, not whether an
/// approved month may be edited at all. The build before this refused every hand
/// edit on an approved month, because it had no identity to ask; the month's grid
/// and its list answered the same question two different ways. Both now ask this.
///
/// A department no account has claimed yet is the local case the app ships with:
/// it stays editable, and the month screen says so out loud ([needsOwnerNoticeAs])
/// rather than allowing it in silence.
bool canEditMonthAs({
  required MonthState state,
  required String? owner,
  required String? signedInUserId,
}) {
  if (state != MonthState.approved) return true;
  final claimed = owner ?? '';
  if (claimed.isEmpty) return true;
  return signedInUserId == claimed;
}

/// True when an approved month is editable only because no account owns the
/// department. The screen shows this, so the allowance is visible.
bool needsOwnerNoticeAs({required MonthState state, required String? owner}) =>
    state == MonthState.approved && (owner ?? '').isEmpty;
