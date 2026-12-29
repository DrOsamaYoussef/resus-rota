# A copy carries every field it is not changing

The rule, and why it exists.

**Any copy that rebuilds an object must carry every field it does not mean to
change. A default is not innocent: it is a silent edit to every field that is not
named.**

## What it cost

The store rebuilds a month to change one thing - a number, a cell, an approval
reverted. Four of those copies named only some of the fields:

- `revertToDraft`, two edits and a number change each rebuilt the month and left
  `solverVersion`, `imported`, `overrides` and the rest to their defaults;
- so an edit turned a month built on the phone into `local-greedy-1`, and an
  imported month into one that had forgotten it was imported;
- and when `provisional` stopped defaulting to `false`, the same four copies
  would have turned every edited or reverted month provisional - an approved
  month claiming it had never been proven, the first time somebody changed a
  number on it.

## What to do

- Prefer `copyWith` when the copy is "the same thing with one field changed": it
  carries everything by construction.
- Where a field must be **cleared** (`approvedBy: null` on a revert), `copyWith`
  cannot be used - it reads null as "keep" - so name every field, and add the
  new field to that list when the model grows one.
- The test is not "the old field still works". The test is: **take a real object,
  change one thing, and require every other field to be identical.** A field that
  changes fails the test by name. `test/copy_keeps_provenance_test.dart` does
  this for a month built on the phone, an imported month, and a reverted approval.
