# Resus-Rota

Shift scheduling for any hospital department. A department's own setup - shift
codes and their hours, what each weekday asks for, the department's rules, and
the doctors with their monthly numbers - produces the month. Offline, on the
device, in Arabic or English.

## What is here

    lib/src/model/      the department, its doctors, rules, and a generated month (plain Dart)
    lib/src/engine/     the month generator and the rule checker (plain Dart)
    lib/src/export/     CSV for a spreadsheet, printable HTML page
    lib/src/store/      on-device storage (shared_preferences), no network
    lib/src/l10n/       every string, English and Arabic, one map per language
    lib/src/theme/      four palettes, each five colour roles, switchable in Settings
    lib/src/ui/         home, department setup (4 tabs), month view, settings
    test/               engine tests on real department numbers, and screen renders
    assets/fixtures/    the example department that ships with the app

## Run it

    flutter pub get
    flutter test                      # engine + screen renders
    flutter test --update-goldens     # re-render test/goldens/*.png
    flutter build apk --release       # needs the Android SDK

## How the generator works

1. Pinned shifts are placed first; they are the department's fixed points.
2. Each day's posts are filled hardest-first: the post fewest doctors can take
   goes first, so it is not starved by easy ones.
3. Every candidate is checked against the hard rules before it is chosen:
   leave, allowed shift codes, weekends, rest between shifts, no earlier start
   the next day without a day off, most days in a row, most nights in a row.
4. The choice among legal candidates prefers keeping the same shift as
   yesterday, the doctor furthest from their number, preferred shifts, weekend
   and night fairness.
5. Repair passes move a post off a doctor already working that day onto a free
   colleague, then pull over-target doctors back to their number, by a move or
   by exchanging two posts across two days.
6. The finished month is checked again by `validate()`. Any breach is reported,
   never hidden. The one-line report above the month says what it did.

The search is deterministic: the same seed and the same setup give the same
month, so a report can be reproduced.

## Known gaps (see NOTES.md)

- Four-doctor wards can end a few shifts short or land one doctor off their
  number. The real department fixture lands 128 of 129 with every rule held.
- Play Store packaging (app id, icon set, listing) is not done yet.
