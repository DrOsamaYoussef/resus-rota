/// Who has the right to change a shift, and what the sheet offers them.
///
/// The owner decided this on 29 December 2026, in five lines:
///   1. a draft month: the head edits directly.
///   2. a doctor asks for a change to his own shift; the head approves.
///   3. a swap between two doctors: the colleague agrees first, then the head.
///   4. an approved month: every edit goes through the head, and the grid marks
///      the cell as edited.
///   5. approval is not the engine: approval says who may, the engine says
///      whether the edit broke a rule. Nothing here reads a rule.
///
/// This file holds only who-may. It never refuses an edit for a rule, and it
/// never decides what the store writes.
library;

/// What the sheet offers the person who opened it.
enum EditRight {
  /// Saved as made: the head, on a draft month.
  direct,

  /// Not saved until the head takes it. A doctor on his own shift, and any
  /// edit on an approved month by someone who is not the head.
  askHead,

  /// A swap: the colleague on the other side agrees first, then the head.
  askColleagueThenHead,

  /// No right in this sheet: a doctor on a cell that is not his.
  none,
}

/// Who is holding the phone. The app already carries this as the store's
/// identity; the sheet takes it as a value so it can be tested without a store.
class EditSeat {
  /// True when the person is the department head (the owner of the month).
  final bool isHead;

  /// The doctor's id when the person is a doctor; empty when they are the head.
  final String actorId;

  const EditSeat({required this.isHead, required this.actorId});

  const EditSeat.head() : isHead = true, actorId = '';
  const EditSeat.doctor(String id) : isHead = false, actorId = id;
}

/// The right this seat has over this cell, before any rule is consulted.
///
/// [slotDoctorId] is who holds the shift now, [newDoctorId] who it is being
/// given to. Both are null for an open cell.
EditRight editRightFor({
  required EditSeat seat,
  required bool monthApproved,
  required String? slotDoctorId,
  required String? newDoctorId,
}) {
  // 1 and 4: the head always may, draft or approved. On an approved month the
  // cell is marked; that is [marksTheCell], not a different right.
  if (seat.isHead) return EditRight.direct;

  // From here the person is a doctor. A cell that is not his is not his to ask
  // for: rule 2 says his own shift, and rule 3 is the only way a shift moves to
  // another doctor.
  final owns = slotDoctorId != null && slotDoctorId == seat.actorId;
  if (!owns) return EditRight.none;

  final givingAway = newDoctorId != null && newDoctorId != slotDoctorId;
  if (givingAway) return EditRight.askColleagueThenHead; // 3
  return EditRight.askHead; // 2, and 4 for a doctor on an approved month
}

/// Whether the grid learns that this cell was changed (rule 4).
///
/// The mark belongs to the month, not to the seat: an edit that lands while the
/// month is approved is marked whichever route brought it in.
bool marksTheCell({required bool monthApproved}) => monthApproved;

/// The button the sheet shows for a right.
enum EditAction { save, sendToHead, askColleague, none }

EditAction actionFor(EditRight right) => switch (right) {
      EditRight.direct => EditAction.save,
      EditRight.askHead => EditAction.sendToHead,
      EditRight.askColleagueThenHead => EditAction.askColleague,
      EditRight.none => EditAction.none,
    };
