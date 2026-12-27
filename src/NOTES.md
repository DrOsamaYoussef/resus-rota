# State, 20 December 2026 (evening)

Rules reference: "Resus-Rota - the rules the engine is built on", version 1.4,
20 December 2026, rules, mechanism and settings sha256
3fe55a1c35f04c8fdb2cf1ab298348eb2e2295377c65c81e96e2dd6ec33191e4.

Verified by recomputation, not quoted: tool/verify_rules_hash.py reads the
document text and rebuilds the hash from sections 1 to 3 - the 65 rules, the
engine and verification mechanism line by line including its title, and the 36
settings rows with their cells joined by single spaces. 209 lines, and the
digest matches. Two traps worth knowing: the mechanism section's own title line
is inside the hash, and the appendix and the settings table's header row are
not.
Version 1.1 adds S35 (hospital logo) and S36 (logo position) to the document and
extends the hash to cover the settings table as well as the rules. The two rows
were read back from the document and match what the app builds: an optional
image picked from the device, stored inside the department's own config, shown
in the app header and on the printed sheet, nothing when unset; and a position of
left, centre or right that both headers follow.

The hash has NOT yet been recomputed from the document by this build. That is the
next verification step, and until it is done the build names the hash the
document states rather than one it has proved.

## What runs

- `flutter build web --release`: succeeds (23s). The app runs in a browser from
  `build/web`; the screenshot of the running app is the empty state.
- `flutter build web --release --no-wasm-dry-run`: succeeds (47s). The flag is
  named here because the build without it does not finish in this environment:
  the release build's wasm dry run kept it running past the 115s a single build
  call is given, and the call was killed before the output was written. The dry
  run is a Dart-to-wasm compile check this build does not ship - the app is
  built as JavaScript - so skipping it changes nothing in `build/web`, only how
  long the build takes. 47s with the flag, killed at 115s without it.
- Android project scaffolded, application id `com.resusrota.app` (not
  `com.example.*`). `flutter doctor` here has no Android toolchain and no Linux
  toolchain, so no APK has been built and none exists.
- `flutter test`: 21 passing, 1 skipped. Flutter 3.50.3 / Dart 3.14.3 at
  `/tmp/flutter` (`export PATH=/tmp/flutter/bin:$PATH`).
- `flutter analyze`: clean apart from framework deprecation notices.
- Six screen renders in `test/goldens/`: home (EN), home (AR), month (EN),
  month (AR), theme picker, department setup. Each one inspected by eye.

## Implemented against the reference

- Rule 13: draft, saved, approved, revert. A draft does not print, export or
  carry; approval locks; a revert marks earlier exports as a previous version.
  Test: `test/month_state_test.dart`.
- Rule 14: generating puts the month on screen as a preview before it is saved.
- Rule 16: the first day is checked against the tail of the previous month, the
  depth being `lookBackDays` (S22, five by default). Test:
  `test/continuity_test.dart`.
- Rule 19 (partly): codes carry their own start, end and label as data.
- Rule 25 (partly): weekend days are the department's setting (S23), empty by
  default so no weekday is assumed.
- Rule 37: block ceilings are settings, reported and never enforced. Blocks,
  single-day blocks, family switches and the longest block are measured per
  doctor.
- Rule 39: days off owed and taken, the debt between them and the longest run
  off are measured and reported, never enforced.
- Rule 41: rest between consecutive shifts, with the older no-earlier-start
  mode as a setting.
- Rule 42: night is defined by the department's night window (start, end).
- Rule 50: paper size is an export setting (S30), A4 by default.
- Item 50 of the build order - Arabic and English with one written rule for
  digits and dates (R-10 and G-20 of the product specification; the rules
  document states no language rule): the rule is written once in
  `lib/src/l10n/l10n.dart` above `t`. In Arabic every run of digits is laid out
  as a left-to-right run of its own, through `t` for a translated sentence and
  through `digits` for a number or a date a screen composes itself; English is
  untouched. The screens' numbers, dates and layout follow it: the month grid,
  Rota, Week, the analysis table, the arithmetic lines, the backup preview and
  the import preview; and the chevrons that mean back and forward are chosen by
  direction in one place. `test/item50_language_rule_test.dart` holds the line:
  the two maps carry the same keys, every key a screen asks for is in both, every
  file that carries Arabic outside the maps is registered in `L10n.inlineProse`,
  no screen writes a number straight into a `Text`, and no screen lays out by
  left and right.

- Rule 13/14 state machine, rule 16 tail read, rule 37/39 measurement, rule 50
  paper size: tests in `test/month_state_test.dart`, `test/continuity_test.dart`,
  `test/engine_test.dart`.
- The engine emits facts, not sentences: `ReportNote(code, params)` and
  `CeilingHit(measure, value, cap)`. The screen writes them in the active
  language with the numbers isolated. A test fails if any note code contains a
  space, so a sentence cannot creep back into the engine.
- The export takes its words from `ExportLabels` and its summary line from the
  caller, so a file is written in the language the app is in.
- The month screen is the week grid: seven days across, the shift codes down the
  side, one cell per post with the doctor's initials, a week pager, and a day
  sheet with the full names on tap. At 430pt logical width the label column is
  38pt and each day column about 51pt, which fits two initials and does not fit
  a full name - hence the tap-through. A grid/list toggle keeps the day list.

- Rules 30-33: the plan is computed before anything is distributed - capacity
  (the numbers the doctors must achieve), requirement (the cover summed over
  the days), and the surplus or shortfall between them. A surplus is placed on
  the days where cover is thinnest, up to `extrasPerDay` a day, so a department
  that sets more shifts than its cover still gets every doctor their number.
  The month screen shows the arithmetic: "Capacity 129 · Requirement 129 · cover
  and numbers meet". Test: a 34-shift ward against 30 posts fills 34 of 34 with
  every doctor on their number.

## Named gaps

- Rule 33 in full: the surplus goes to the thinnest days, but not to codes
  marked as extras first, and there is no least-covered pass (rule 34).
- Rule 35: when capacity is below requirement the month is reported short and
  the arithmetic is shown, but there is no overtime card to make up the
  difference and no per-doctor overtime acceptance.
- Rule 17: fairness is by count only. Night, weekend and holiday shares are not
  computed as the doctor's own share.
- Rules 36, 43, 44: families are derived and switches counted, but blocks are
  not gathered by family and the month does not turn on the family it ended on.
- Rules 19-22: a code has no kind (clinical, educational, administrative,
  supervision); a day cannot set its own posts; cover is not counted as clinical
  posts only.
- Rules 23-26, 46: no leave types, no holidays list, no per-month number
  override, no overtime card, no mid-month join or departure arithmetic.
- Rule 27: the lock on days that have passed is not built.
- Settings fields: the Rules tab now carries 18 controls - most days in a row,
  most nights in a row, rest hours, tolerance (0), look-back depth (S22), extras
  a day may take, the night window with its start and end, preferred run, four
  days-off numbers, four block ceilings (each can stay "not set", because the
  app never invents a number the department did not choose), the no-earlier-
  start switch, and the weekend-day chips (S23). The remaining settings belong
  to features that are not built yet - leave types, holidays, the overtime
  card, code kinds, the export screen with S30 - and will be named against the
  register as those features land.
- The week grid shows initials, not full names, because a full name does not fit
  a 51pt column. If the department wants full names in the cells the grid has to
  scroll horizontally; that is a design decision, not a bug.
- The week pager label in Arabic reads "الأسبوع 1 / 5" with the numbers isolated;
  worth one more look on a device with a real Arabic font stack.
- No Android SDK here: no APK, nothing run on a device. Export files are written
  but have not been opened in Excel or a browser.

## The search, and what did not work

The attempt score now refuses a hard-rule breach outright: a month that breaks
rest, a run limit, leave or an allowed code never wins over a month that fills
one more cell (rule 45 puts the cover first and the doctors' numbers second, and
the numbers are already priced into the score).

Rule 51 is honoured by measurement, not by omission. It asks for a retry with the
blocks in a different order; that was built, run and measured. It is off because
the measurement says it does not help, and the flag carries the number and the
reason so a later reader does not mistake it for a rule nobody wrote.

A varied walk order per attempt - rule 51's "retry with the blocks in a different
order" - was tried and turned off: on the emergency example it moved the month
from 129 of 129 with every doctor on their number to 128 of 129 with one doctor
short. The flag is in the engine, the reason is in the comment, and it goes back
on when the repair passes can carry it.

## Logo, accounts and the web build

- The hospital logo is optional and lives in the department config as a data
  URI, so it travels with the config and needs no network. Its position (left,
  centre, right) is a second setting, and both the app header and the printed
  sheet follow it. No logo means no frame at all. Register numbers: S35 is the
  hospital logo, S36 is its position (assigned by main, 20 Dec 21:52).
- The printed sheet carries no rules version or hash, by his decision; the hash
  belongs in an About/diagnostics screen, which is not built yet.
- The web build works (`flutter build web --release`, runs in a browser) but is
  not hosted. rota.resuspass.com is not set up.
- Accounts, groundwork done, no auth and no sync:
  (1) months are keyed by department id and month, so two departments' Januarys
      cannot collide; (2) the store holds a collection of departments and
      implements RosterStore (lib/src/store/roster_store.dart) - load the
      departments, save one, load a month, save a month, preview - with the
      local implementation behind it; (3) every department and every month now
      carries a revision and an updated-at, so a local copy and an account copy
      can be compared instead of one silently overwriting the other. A device
      holding the old single-department config is migrated on load, not reset.
      Tests: test/store_test.dart.
  Language and theme stay on the concrete store on purpose: they belong to the
  device, not to the account. The department and month surface is the part that
  moves behind an account.
- Accounts: the model does not yet support them. Done: a unique department id
  (it was a constant) and an owner field that is null for the local case. Still
  to do before auth: months keyed by department and month rather than month
  alone; a collection of departments instead of a single config; a storage
  interface the screens depend on so an account-backed store can replace the
  local one; and a revision or updated-at per department and per month so a
  local edit and an account edit can be compared instead of overwritten.

## Holidays and hours

- Holidays are dates the department enters (rule 25). They are counted in
  fairness exactly like a weekend day, and they do not remove a day's cover -
  the ward's holiday days are still fully covered in the test.
- Hours are the department's own numbers: most in a day, in a week, in a month,
  and fewest in a month. Left unset, nothing is checked; when set they are hard
  rules in the independent validator under rule 29, naming the doctor and the
  hours. No article number and no legal claim anywhere - grep for jurisdiction,
  labour law and country profile returns nothing in the repository.
- Every month stores the solver version beside its seed and shows both on the
  month screen, because a rota regenerated on another solver is a different
  arrangement and the stored table is the product.

## Feasibility before generation

lib/src/engine/feasibility.dart answers one question before anything is built:
with these numbers, this cover and this leave, can every post be covered and
every number met? It reports capacity against requirement, every day with more
posts than available doctors, and every code on every day with more posts than
the doctors who may take it, each with its date and shortfall, plus the smallest
change that would make the month possible. It never edits a number: a test
asserts the config is untouched after an infeasible check. The app shows the
issues and the suggestion in a dialog and lets the head decide; the dialog has
not been seen on a screen yet.

Still to build from the red team: a mid-month departure, a doctor shared across
two departments (needs an identity beyond the department file), holidays as a
setting with dates, and a leave that does not move the days before it.

## The warden's list, 20 December 22:01 (rules v1.2)

Closed tonight:
1. Approval re-checks the hard rules and refuses a table that breaks one; the
   refusal names the breach and nothing is stored. Test in test/store_test.dart.
3. The seed is stored with the month, survives a reload, and is shown on the
   month screen. Test: same seed, same JSON, byte for byte.
6. Manual edits and their log: a cell can be changed by hand from the day sheet,
   the hard rules are re-run, and the attempt is logged either way - who, when,
   which day and code, from whom to whom, and the breach if there was one. An
   approved month is locked and must go back to a draft first. Tests in
   test/store_test.dart; the picker dialog is built but has not been seen on a
   screen yet.

Still open, in the warden's order:
2. The engine is a greedy fill with repair passes, not variables under
   constraints with local search. The chain repair (depth three) is built and
   in the repair path; the four-doctor ward is still lost, and the reason is
   measured: its month is full at 90 of 90, so the loss is distribution, not
   coverage.
4. No yearly ledger and no doctor's balance; fairness is measured per month.
5. Partly closed. lib/src/validation/validator.dart is separate code that reads
   the finished month and re-derives each rule from the settings; it reports all
   65 rules, each with how many times it was evaluated and every breach with its
   doctor and date, and names the rules it does not implement instead of passing
   them. Approval and the manual-edit check now both call it, so the generator's
   own report is no longer the gate. Six rules are implemented so far (20, 23,
   25, 38, 41 hard; 37 soft); the other 59 are listed as not implemented.
   Tests: test/validator_test.dart.

   The consequence, measured: with rule 23 hard, a month where one doctor is a
   shift off their number cannot be approved. The generator still misses on
   some months, so approval now refuses months the app itself produced. That is
   the honest behaviour and it is also the clearest evidence that the engine,
   not the app, is what blocks a real month.

   Probe over four months of the emergency fixture (seed 202700 + month):
   January 129/129 clean, February 128/129 with one rule 23 breach, March and
   April 129/129 clean. So it is a coverage miss on some months, not a
   systematic one - and still enough to refuse a month.

   The refusal explains itself in the head of department's terms and shows in a
   dialog, not a toast: "Rule 23 (Dr. Rana Habib - 15 shifts against a number of
   16)". Tested for the presence of the rule number, the doctor and the gap. The
   dialog itself has not been seen on a screen yet.
7. The engine moves to a server behind the store interface, with the app
   keeping the last month and refusing to generate offline. Not started, by
   order.

## Next: chained moves

The target is fixed: every doctor exactly on his number, every asked post
covered, and the hard rules never broken. A month that cannot reach it must name
the open posts and the doctor who is short - which it now does, and a test holds
it to that.

The repair passes today move one post off a doctor already working that day, or
exchange two posts across two days. That is not enough: a doctor whose free days
are all blocked by rest and run limits stays short even when the month has room.
The next build is a bounded chain: from an open post, try to walk a path of
doctors and posts of depth three - doctor A takes the open post, doctor B takes
the post A gave up, doctor C takes the post B gave up - accepting the first path
that leaves every hard rule holding. Depth two is what exists now; depth three is
where the four-doctor ward is lost.

## The generator, measured

- Emergency example (8 fictional doctors, 129 posts, January 2027): 129 of 129
  filled, every doctor exactly on their number, zero hard-rule breaches. Days
  off in a row reach 11 for one doctor against a cap of 5 - reported, not
  enforced, and the first thing the block work should improve.
- Ward example (4 doctors, one post a day, April 2027): 30 of 30, every doctor
  on their number.
- Four-doctor, three-posts-a-day synthetic ward: fills 86-90 of 90 with no rule
  breach, but one doctor can land 4 shifts off. Skipped spec, kept visible.

## Demo data

Both examples are fictional: Example Hospital, Dr. Layla Haddad, Dr. Omar
Farouk, Dr. Samir Khoury, Dr. Nadia Aziz, Dr. Karim Mansour, Dr. Rana Habib,
Dr. Yusuf Barakat, Dr. Dina Saleh; the ward adds Dr. Maya Rahal, Dr. Tarek
Nassif, Dr. Huda Kamal, Dr. Fadi Qasim. No real department's names, numbers or
roster are in the app, the fixtures, the tests or the screenshots.
