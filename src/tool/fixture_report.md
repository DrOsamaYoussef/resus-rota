# The fixture set: what the suite builds, and what the engine did with it

Generated from `tool/fixture_registry.json` and `tool/fixture_measurements.json` on the tree at `fix/refusal-reason`.

## Counts, all counted from the files

- test files read: 222
- DepartmentConfig definitions read: 374
- fixtures written (one JSON per configuration): 343
- departments (distinct ids): 128
- builds resolved (RosterEngine(...).generate(y, m)): 184
- builds not resolved, each named below: 68
- definitions not resolved, each named below: 9

## The engine run

- fixtures run: 343
- months built clean (no failure reported): 79
- months with at least one failure: 264
- engine errors (the engine raised): 2
- statuses: {'ENGINE ERROR': 2, 'FEASIBLE': 24, 'OPTIMAL': 317}

| check | rule (as the engine cites it) | fixtures |
| --- | --- | --- |
| a doctor below his number | 23 | 64 |
| capacity below requirement | 30 to 32 (the arithmetic of the month, never the cover) | 195 |
| fairness gap between doctors | 44 (and 36 for weekends) | 17 |
| posts left empty | 32 (and 51: the search is exhausted before a post is left empty) | 246 |
| surplus posts left unplaced | 33 as amended | 3 |
| the engine refused this department | the engine raised | 2 |

## The engine errors, by name

- `dept-drag.json` (dept-drag, 2027-01, from `month_drag_mark_test.dart`): KeyError: 'A'
- `dept-swap.json` (dept-swap, 2027-01, from `swap_request_test.dart`): KeyError: 'A'

## Definitions that could not be read (named, not guessed)

- `cover_arithmetic_test.dart` · dept-example · call site of _department() at line 134: unknown name — `doctors`
- `manual_backup_test.dart` · doctor · call site of _department() at line 56: unknown name — `id`
- `new_code_starts_distributable_test.dart` · dept-new-code · call site of _department() at line 54: member .distributable — ``
- `number_cases_zero_to_eighteen_test.dart` · dept-cases · DepartmentConfig at line 24: member .entries — `) Doctor ( id : entry . key , name : 'Dr ${entry.key.split('`
- `rules_22_25_60_71_departments_own_test.dart` · dept-own · call site of _department() at line 144: unknown name — `logo`
- `rules_4_9_11_test.dart` · dept-ed · DepartmentConfig at line 70: unknown name — `everyDay`
- `rules_cover_and_numbers_test.dart` · dept-ed · call site of _department() at line 169: unknown name — `DateTime`
- `shift_delete_takes_its_posts_test.dart` · dept-codes · DepartmentConfig at line 16: member .isNotEmpty — `) const ShiftCode ( code : 'C' , startMin : 23 *`
- `short_month_repro_test.dart` · dept-repro · DepartmentConfig at line 49: unknown name — `doctors`

## Builds that could not be read (named, not guessed)

- `absence_and_joining_test.dart:309` unknown name — `RosterEngine(config, seed: 202702, existing: recorded)`
- `check_soft_rule_not_a_breach_test.dart:53` unknown name — `RosterEngine(config, seed: 202702)`
- `chunked_generation_test.dart:80` unknown name — `List<int>`
- `cover_fill_test.dart:36` the engine is given something that is not a department — `RosterEngine(config, seed: 7)`
- `engine_refusal_says_why_test.dart:81` the receiver is not a RosterEngine call — `_engine(400, _coverRefusal)`
- `engine_refusal_says_why_test.dart:91` the receiver is not a RosterEngine call — `_engine(400, _coverRefusal)`
- `engine_refusal_says_why_test.dart:110` the receiver is not a RosterEngine call — `_engine(400, _coverRefusal)`
- `engine_refusal_says_why_test.dart:123` the receiver is not a RosterEngine call — `_engine(500, 'internal error')`
- `engine_unreachable_test.dart:28` unknown name — `engine`
- `engine_waking_retry_test.dart:101` unknown name — `engine`
- `engine_waking_retry_test.dart:116` unknown name — `engine`
- `excel_workbook_flow_test.dart:77` unknown name — `read.dayColumns.map((e) => e.value), List`
- `export_device_month_test.dart:51` the receiver is not a RosterEngine call — `engine`
- `generate_stays_alive_test.dart:49` unknown name — `for (final w in waits) {
      await Future<void>.delayed(w);
    }
    return RosterEngine(config,
            seed: se`
- `generator_repair_reasons_test.dart:90` the receiver is not a RosterEngine call — `LocalGreedyEngine()`
- `generator_repair_reasons_test.dart:118` the receiver is not a RosterEngine call — `LocalGreedyEngine()`
- `import_roundtrip_test.dart:28` unknown name — `RosterEngine(config, seed: 7)`
- `leave_proration_probe_test.dart:71` the receiver is not a RosterEngine call — `_department.id,
        RosterEngine(_department, seed: 9301)`
- `leave_proration_probe_test.dart:76` the receiver is not a RosterEngine call — `_department.id,
        RosterEngine(_department, seed: 9302)`
- `line31_contract_ends_mid_month_test.dart:89` unknown name — `RosterEngine(config, seed: 202701)`
- `month_link_test.dart:108` unknown name — `header: const SizedBox.shrink(),
      store: store,
      config: department(),
      schedule: RosterEngine(department`
- `new_code_starts_distributable_test.dart:55` member .distributable — `RosterEngine(_department(distributable: fresh.distributable), seed: 7)`
- `number_cases_zero_to_eighteen_test.dart:62` unknown name — `RosterEngine(department(), seed: 3,
            existing: blank(const MonthTerms(numbers: cases)))`
- `number_cases_zero_to_eighteen_test.dart:83` the engine is given something that is not a department — `RosterEngine(config, seed: 3, existing: blank(const MonthTerms()))`
- `package3_overtime_least_covered_test.dart:120` the engine is given something that is not a department — `RosterEngine(config, seed: 202702)`
- `package3_overtime_least_covered_test.dart:149` the engine is given something that is not a department — `RosterEngine(config, seed: 202702)`
- `package3_overtime_least_covered_test.dart:163` the engine is given something that is not a department — `RosterEngine(config, seed: 202702)`
- `package5_day_cover_and_inputs_test.dart:68` unknown name — `RosterEngine(withDay, seed: 5)`
- `package5_day_cover_and_inputs_test.dart:163` unknown name — `RosterEngine(config, seed: 9)`
- `package5_day_cover_and_inputs_test.dart:164` unknown name — `RosterEngine(config, seed: 9)`
- `package5_day_cover_and_inputs_test.dart:197` unknown name — `RosterEngine(rebuiltConfig, seed: 9)`
- `panel_rules_reach_month_test.dart:62` the receiver is not a RosterEngine call — `LocalGreedyEngine()`
- `panel_rules_reach_month_test.dart:78` the receiver is not a RosterEngine call — `LocalGreedyEngine()`
- `panel_rules_reach_month_test.dart:80` the receiver is not a RosterEngine call — `LocalGreedyEngine()`
- `panel_rules_reach_month_test.dart:94` the receiver is not a RosterEngine call — `LocalGreedyEngine()`
- `rota_hash_test.dart:47` the receiver is not a RosterEngine call — `LocalGreedyEngine()`
- `rota_hash_test.dart:48` the receiver is not a RosterEngine call — `LocalGreedyEngine()`
- `rota_hash_test.dart:69` the receiver is not a RosterEngine call — `LocalGreedyEngine()`
- `rota_hash_test.dart:87` the receiver is not a RosterEngine call — `LocalGreedyEngine()`
- `rota_hash_test.dart:158` the receiver is not a RosterEngine call — `LocalGreedyEngine()`
- `rule67_68_absence_test.dart:78` the engine is given something that is not a department — `RosterEngine(config, seed: 202702)`
- `rule67_68_absence_test.dart:94` the engine is given something that is not a department — `RosterEngine(config, seed: 202702)`
- `rule67_68_absence_test.dart:105` the engine is given something that is not a department — `RosterEngine(config, seed: 202703)`
- `rule67_68_absence_test.dart:117` the engine is given something that is not a department — `RosterEngine(config, seed: 202702)`
- `rule_62_today_list_test.dart:52` unknown name — `RosterEngine(department, seed: 6202)`
- `rule_73_leave_flow_test.dart:89` the receiver is not a RosterEngine call — `_department.id, RosterEngine(_department, seed: 9101)`
- `rule_73_leave_flow_test.dart:133` the receiver is not a RosterEngine call — `_department.id, RosterEngine(_department, seed: 9102)`
- `rule_73_leave_flow_test.dart:155` the receiver is not a RosterEngine call — `_department.id, RosterEngine(_department, seed: 9103)`
- `rule_73_leave_flow_test.dart:192` the receiver is not a RosterEngine call — `_department.id, RosterEngine(_department, seed: 9104)`
- `rule_73_leave_flow_test.dart:194` the receiver is not a RosterEngine call — `_department.id, RosterEngine(_department, seed: 9105)`
- `rule_73_leave_flow_test.dart:232` the receiver is not a RosterEngine call — `_department.id, RosterEngine(_department, seed: 9106)`
- `rule_73_leave_flow_test.dart:260` the receiver is not a RosterEngine call — `_department.id, RosterEngine(_department, seed: 9107)`
- `rule_73_leave_request_test.dart:64` the receiver is not a RosterEngine call — `_department.id, RosterEngine(_department, seed: 7301)`
- `rule_73_leave_request_test.dart:129` unknown name — `RosterEngine(store.config!, seed: 7302)`
- `rule_73_proration_base_test.dart:61` the receiver is not a RosterEngine call — `_department.id, RosterEngine(_department, seed: 9201)`
- `rules_1_two_departments_test.dart:76` unknown name — `_year`
- `rules_1_two_departments_test.dart:77` unknown name — `_year`
- `rules_1_two_departments_test.dart:119` unknown name — `_year`
- `rules_1_two_departments_test.dart:120` unknown name — `_year`
- `rules_37_55_57_66_test.dart:132` unknown name — `RosterEngine(config, seed: 202701)`
- `rules_44_one_stretch_test.dart:107` unknown name — `RosterEngine(_department(),
              seed: seed, previousMonth: _previousNights())`
- `rules_48_74_76_test.dart:110` the engine is given something that is not a department — `RosterEngine(one(const DeptRules()), seed: 202701)`
- `rules_48_74_76_test.dart:126` the engine is given something that is not a department — `RosterEngine(one(const DeptRules(emptyPostPriority: ['B*', 'A'])),
             `
- `rules_4_9_11_test.dart:82` unknown name — `RosterEngine(config, seed: 202701)`
- `rules_4_9_11_test.dart:129` unknown name — `RosterEngine(config, seed: 202701)`
- `short_month_repro_test.dart:72` unknown name — `RosterEngine(config)`
- `today_bar_names_today_test.dart:46` unknown name — `engine`
- `today_reads_month_of_today_test.dart:56` unknown name — `engine`

## Failures per fixture (fixtures that reported any)

- `d`: 3 fixture(s) with failures — posts left empty (3), capacity below requirement (3)
- `dept`: 3 fixture(s) with failures — posts left empty (3), capacity below requirement (3)
- `dept-1`: 9 fixture(s) with failures — posts left empty (9), a doctor below his number (6), capacity below requirement (3)
- `dept-2`: 2 fixture(s) with failures — posts left empty (2), capacity below requirement (2)
- `dept-49`: 1 fixture(s) with failures — posts left empty (1), a doctor below his number (1)
- `dept-a`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-absence`: 8 fixture(s) with failures — posts left empty (8), capacity below requirement (8)
- `dept-ahead`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-alive`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-allowed-set`: 1 fixture(s) with failures — fairness gap between doctors (1)
- `dept-analysis`: 2 fixture(s) with failures — posts left empty (2), a doctor below his number (2)
- `dept-answered`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-b`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-bar`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-bg`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-blank`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-cap`: 3 fixture(s) with failures — posts left empty (3), capacity below requirement (2), a doctor below his number (1)
- `dept-capacity`: 5 fixture(s) with failures — posts left empty (5), capacity below requirement (5)
- `dept-card`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-chunk`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-claim`: 1 fixture(s) with failures — posts left empty (1), a doctor below his number (1)
- `dept-closed`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-confirm`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-daysoff`: 1 fixture(s) with failures — posts left empty (1), a doctor below his number (1)
- `dept-del`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-determinism`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-diff`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-doctor-record`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1), fairness gap between doctors (1)
- `dept-door`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-drag`: 2 fixture(s) with failures — posts left empty (1), capacity below requirement (1), the engine refused this department (1)
- `dept-duty`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-ed`: 82 fixture(s) with failures — posts left empty (82), capacity below requirement (60), a doctor below his number (31)
- `dept-edge`: 1 fixture(s) with failures — posts left empty (1), a doctor below his number (1), fairness gap between doctors (1)
- `dept-edit`: 3 fixture(s) with failures — posts left empty (3), capacity below requirement (3)
- `dept-ended`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-example`: 8 fixture(s) with failures — posts left empty (8), capacity below requirement (5), a doctor below his number (3)
- `dept-export`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-export-lang`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-family`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-first`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1), a doctor below his number (1)
- `dept-five`: 4 fixture(s) with failures — posts left empty (4), capacity below requirement (3), a doctor below his number (1)
- `dept-full`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-geometry`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-his-own`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-icu`: 2 fixture(s) with failures — posts left empty (2), a doctor below his number (2)
- `dept-inbox`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-invented`: 2 fixture(s) with failures — posts left empty (2), a doctor below his number (2)
- `dept-item50`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-item9`: 2 fixture(s) with failures — posts left empty (2), a doctor below his number (2)
- `dept-item9-print`: 1 fixture(s) with failures — posts left empty (1), a doctor below his number (1)
- `dept-kind`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-layout`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-leave`: 2 fixture(s) with failures — posts left empty (2), capacity below requirement (2)
- `dept-leave-flow`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-leave-probe`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-line2`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-line59`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-line79`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-lines`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-night`: 7 fixture(s) with failures — posts left empty (7), capacity below requirement (7)
- `dept-number`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-numbers`: 2 fixture(s) with failures — posts left empty (2), a doctor below his number (2)
- `dept-over`: 1 fixture(s) with failures — posts left empty (1), a doctor below his number (1)
- `dept-own`: 3 fixture(s) with failures — posts left empty (3), capacity below requirement (3)
- `dept-pin`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-pool`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-preference`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-proration-base`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-r73`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-real-shape`: 1 fixture(s) with failures — fairness gap between doctors (1)
- `dept-refresh`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-requests`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-restrictions`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1), fairness gap between doctors (1)
- `dept-rights`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-rule23`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-rule35`: 3 fixture(s) with failures — posts left empty (3), capacity below requirement (3)
- `dept-rule36`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-rule42`: 2 fixture(s) with failures — posts left empty (2), capacity below requirement (2)
- `dept-rule51`: 2 fixture(s) with failures — posts left empty (2), capacity below requirement (2)
- `dept-rule67`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-second`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-short`: 10 fixture(s) with failures — posts left empty (10), capacity below requirement (9), a doctor below his number (1)
- `dept-split`: 1 fixture(s) with failures — posts left empty (1), a doctor below his number (1), fairness gap between doctors (1)
- `dept-spread`: 1 fixture(s) with failures — fairness gap between doctors (1)
- `dept-status`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-strip`: 2 fixture(s) with failures — posts left empty (2), capacity below requirement (2)
- `dept-swap`: 1 fixture(s) with failures — the engine refused this department (1)
- `dept-sweep`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-target`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-test`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-today`: 2 fixture(s) with failures — posts left empty (2), capacity below requirement (2)
- `dept-today-list`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-today-month`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-unreachable`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-views`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `dept-weekdays`: 3 fixture(s) with failures — posts left empty (3), capacity below requirement (3)
- `dept-width`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `ed`: 13 fixture(s) with failures — fairness gap between doctors (10), posts left empty (2), capacity below requirement (2), a doctor below his number (1), surplus posts left unplaced (1)
- `export-dept`: 1 fixture(s) with failures — posts left empty (1), capacity below requirement (1)
- `icu`: 1 fixture(s) with failures — a doctor below his number (1), surplus posts left unplaced (1)
- `legacy`: 1 fixture(s) with failures — a doctor below his number (1), surplus posts left unplaced (1)

## Open: the privacy allowlist

`test/fixture_privacy_test.dart` reads every JSON in `assets/fixtures` and requires every
hospital, headName and `name` starting with "Dr" to be on its invented lists. The exported
fixtures now materialise names the Dart scanner never saw as literals, because the tests
generate them:

- `Dr 0` .. `Dr 12` (from `'Dr $i'` loops in the test files)
- `Dr. [Alpha, Beta, Gamma, Delta, Epsilon, Zeta, Eta, Theta, Iota, Kappa, Lambda]` (a name
  built by interpolating a whole list; Dart prints a list that way, so the fixture is what
  the test builds)

These are invented, not real. Adding them to `inventedPeople` is the deliberate act that
test asks for; it was not done here because that list is a review trail, not a formality.
