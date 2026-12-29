# Editing a shift: who has the right, and what the sheet records

His decision, 29 December 2026 12:01. This is the rule the editing interface is
built on, and the reason `editSlot`'s current behaviour is a defect: it takes an
edit to an approved month and leaves the month approved with no trace that
anything changed.

## The four cases

1. **The month is a draft.** The head of department edits directly.
2. **A doctor.** He asks for a change to his own shift; the head approves it.
3. **A swap between two doctors.** The colleague agrees first, then the head.
4. **The month is approved.** Any edit passes through the head, and the sheet
   **records that it was edited**.

## The separation that has to hold in the code

**Approval says who has the right. The engine says whether the edit broke a rule.
They are not the same thing.**

- The head may break a rule by his own decision - that is the standing rule
  ("the head can break any rule with a warning").
- The sheet prints, and says what was broken.
- So an edit carries two independent answers: who was entitled to make it, and
  what it broke. Neither can stand in for the other, and neither may be skipped.

## What this means for the build

- Editing by dragging is a delivery item: it was in his order of 29 December
  00:47 ("drag rather than week arrows"), and the interface does not exist.
- `editSlot` must leave a mark on the month, and must pass through the holder of
  the right for that case.
- The approval rule stays configurable: he has not been asked which rule the
  right is granted under, and the path must take that answer without a rewrite.
