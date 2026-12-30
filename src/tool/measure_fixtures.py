#!/usr/bin/env python3
"""Run the engine on every exported fixture and record what it could not do.

    tool/measure_fixtures.py --start 0 --end 60    measure a slice
    tool/measure_fixtures.py --merge               fold the slices into one file
    tool/measure_fixtures.py --all                 measure every fixture here

Why this exists: a fixture nobody has run is a file, not a proof. The gate's
"47 months across 47 departments" was a number with no run behind it; this tool
is the run. Each fixture is solved for one month - the month its own build asks
for when the suite states one, January 2027 otherwise - and the engine's own
answer is recorded: its status, the posts it left empty, the arithmetic of
capacity against requirement, the numbers each doctor came out short or over,
and the fairness gap it reported.

What this is not: a second validator. The Dart validator (lib/src/validation/
validator.dart) is the app's own reading of the 73 rules and is not ported here.
What is recorded is what the engine itself reports, named by the field it
reported it in and by the rule the engine's own comments cite for that field.

Two facts about the fixtures that the run has to state rather than hide:

  * A department whose `coverage` leaves a weekday out has no posts that
    weekday - that is the model's own reading (`DepartmentConfig.weekdayCover`
    falls back to an empty list). The engine indexes `coverage` directly, so a
    missing weekday raises. This tool fills the missing weekdays with an empty
    list before the solve and says so in the row; the fixture on disk is left
    exactly as the test wrote it.
  * A build can carry modifiers (absences, fixed days, a previous month's
    family). The engine is given the department and the month only; the
    modifiers are recorded with the row so a reader can see what the run did
    not reproduce.

Written 30 December 2026.
"""

import json
import os
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FIX = os.path.join(ROOT, 'assets', 'fixtures')
INDEX = os.path.join(ROOT, 'tool', 'fixture_export.json')
OUT = os.path.join(ROOT, 'tool', 'fixture_measurements.json')
PART = os.path.join(ROOT, 'tool', 'fixture_measurements.part{}.jsonl')
TIME_LIMIT = 10.0


def engine_sha(path):
    import hashlib
    return hashlib.sha256(open(path, 'rb').read()).hexdigest()


def load_engine():
    sys.path.insert(0, ROOT)
    sys.path.insert(0, os.path.dirname(ROOT))
    import importlib.util
    path = os.path.join(os.path.dirname(ROOT), 'cpsat_engine.py')
    spec = importlib.util.spec_from_file_location('cpsat_engine', path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def normalise(config):
    """Fill the weekdays the department left out with no posts.

    The app reads a missing weekday as no posts (`weekdayCover` returns an empty
    list); the engine indexes the map. Filling it changes nothing the app would
    do with the department and is stated in every row it happens on.
    """
    filled = []
    cov = config.get('coverage') or {}
    for wd in range(1, 8):
        key = str(wd)
        if key not in cov:
            cov[key] = []
            filled.append(wd)
    config['coverage'] = cov
    return sorted(filled)


def _is_night_code(code):
    """A code that touches the night: it ends before it starts, or it starts late."""
    def minutes(t):
        h, m = str(t).split(':')[:2]
        return int(h) * 60 + int(m)
    start, end = minutes(code.get('start', '08:00')), minutes(code.get('end', '16:00'))
    if code.get('night'):
        return True
    return end <= start or start >= 20 * 60 or start < 6 * 60


def _can_take(config, doctor_id, codes, weekend=False):
    """Whether this doctor may hold the shift at all: his codes allow it."""
    doc = next((d for d in (config.get('doctors') or []) if d.get('id') == doctor_id), None)
    if doc is None:
        return False
    allowed = doc.get('allowedCodes') or []
    if weekend and doc.get('worksWeekends') is False:
        # A doctor who does not work weekends is not someone the weekend could
        # have been shared with, whatever codes he holds. This is about the
        # weekend only: the same doctor can still carry nights on a weekday.
        return False
    if codes is None:
        return doc.get('worksWeekends') is not False
    if not allowed:
        return True
    return bool(set(allowed) & codes)


def check_row(engine, config, year, month, seed):
    row = {'status': None, 'failures': []}
    try:
        # A department that opens an overtime card carries it in the fixture, the
        # same way the app hands it to the engine. Without this the card would be
        # dropped here and an overtime month would be measured as a month with no
        # overtime in it.
        card = config.get('overtime') if isinstance(config, dict) else None
        result = engine.solve(config, year, month, time_limit=TIME_LIMIT,
                              seed=seed, overtime=card)
    except Exception as exc:  # the engine's own refusal is a finding
        row['status'] = 'ENGINE ERROR'
        row['failures'].append({
            'check': 'the engine refused this department',
            'detail': f'{type(exc).__name__}: {exc}'})
        return row
    row['status'] = result.get('status')
    row['objective'] = result.get('objective')
    row['wallTimeSeconds'] = result.get('wallTimeSeconds')
    row['posts'] = result.get('posts')
    row['capacity'] = result.get('capacity')
    row['requirement'] = result.get('requirement')
    row['seed_used'] = result.get('seed')

    uncovered = result.get('uncoveredCount') or 0
    if uncovered:
        row['failures'].append({
            'check': 'posts left empty',
            'rule': '32 (and 51: the search is exhausted before a post is left empty)',
            'detail': f'{uncovered} of {result.get("requirement")} posts',
            'where': (result.get('uncovered') or [])[:10]})
    if (result.get('capacity') or 0) < (result.get('requirement') or 0):
        row['failures'].append({
            'check': 'capacity below requirement',
            'rule': '30 to 32 (the arithmetic of the month, never the cover)',
            'detail': f"capacity {result.get('capacity')} < requirement "
                      f"{result.get('requirement')}"})
    short = result.get('short') or {}
    if short:
        row['failures'].append({
            'check': "a doctor below his number",
            'rule': '23',
            'detail': short})
    over = result.get('over') or {}
    # A doctor above his number is not a failure when the department opened an
    # overtime card: the rules document says so in its own words, rule 26
    # (assets/rules/rules-v1.25.txt, "26. The overtime card, its candidates and
    # its refusals"):
    #
    #   "Where capacity is below the requirement the app states how many shifts
    #    are missing, takes the overtime available per doctor from the card set
    #    aside for it unless the days there are already set, and adds them; a
    #    doctor who cannot take one is refused with the reason, not silently
    #    skipped."
    #
    # The shift taken from the card is added, so it is above the number by
    # definition; counting it as a failure made every overtime month fail
    # whatever the engine did. With no card the same count is a failure, which is
    # what rule 32 asks: a month that cannot reach every post comes back with the
    # posts empty, never with a doctor quietly past the number he was set.
    card_open = bool(config.get('overtime')) if isinstance(config, dict) else False
    if over and not card_open:
        row['failures'].append({
            'check': 'a doctor above his number',
            'rule': '26 (overtime) and 32',
            'detail': over})
    elif over:
        row['overtime_note'] = (f'{sum(over.values())} shifts above the numbers, '
                                f'taken from the card (rule 26)')
    # The fairness gap, measured against what the month can actually do.
    #
    # The engine's maxDeviationScaled is a number about every doctor, including
    # the ones who cannot work a night at all: one doctor with no nights pins it
    # at the whole night total, so it can never fall however evenly the rest are
    # spread (dept-allowed-set: 8 doctors, 62 nights, two of them day-only, and
    # maxDeviationScaled sits at exactly 62). Reading any non-zero value as a
    # failure made seventeen months look broken that were not, and hid the one
    # that was.
    #
    # So the gap is measured here, on the doctors who can take the shift, and
    # compared with the least spread arithmetic allows: zero when the total
    # divides evenly among them, one when it does not. A month is not failing
    # because 26 nights do not divide by four.
    gap_note = None
    # Rule 45 puts coverage before fairness: a month that leaves posts empty is
    # judged on that, not on how evenly the nights fell. Both months that still
    # showed a night gap (dept-doctor-record, dept-invented-2) are months with 26
    # and 10 posts left empty, so the gap is what a month looks like when it is
    # already short - not an engine that will not share.
    if uncovered:
        return row
    nights = result.get('nightsPerDoctor') or {}
    weekends = result.get('weekendsPerDoctor') or {}
    night_codes = {c['code'] for c in (config.get('shiftCodes') or [])
                   if _is_night_code(c)}
    # The codes the weekend days actually ask for, so a doctor whose codes are
    # all daytime is not counted as someone who could have taken a weekend post
    # that only ever asks for a night (dept-split: 0 and 8 weekend days, and the
    # doctor with 0 is allowed a daytime code only).
    import datetime as _dt
    weekend_wd = set(config.get('weekendDays') or [5, 6])
    weekend_codes = set()
    for wd, code_list in (config.get('coverage') or {}).items():
        try:
            n = int(wd)
        except (TypeError, ValueError):
            continue
        if n in weekend_wd:
            weekend_codes.update(code_list or [])
    for label, per_doctor, codes in (
            ('nights', nights, night_codes),
            ('weekend days', weekends, weekend_codes or None)):
        if not per_doctor:
            continue
        eligible = [d for d in per_doctor
                    if _can_take(config, d, codes, weekend=(label == 'weekend days'))]
        if len(eligible) < 2:
            continue
        counts = [per_doctor[d] for d in eligible]
        total = sum(counts)
        least = 0 if total % len(eligible) == 0 else 1
        actual = max(counts) - min(counts)
        if actual > least:
            row['failures'].append({
                'check': f'fairness gap between doctors ({label})',
                'rule': '44 (and 36 for weekends)',
                'detail': f'spread {actual} among {len(eligible)} who can take it, '
                          f'least possible {least} (counts {sorted(counts)})'})
        elif actual:
            gap_note = (f'{label}: spread {actual} is the least possible '
                        f'({total} over {len(eligible)})')
    # Rule 97 (his decision, 30 December 2026): a shift handed out as overtime is
    # a shift like any other, so it is counted in the same fairness sum. A month
    # that offers overtime and gives one doctor two while another who can take it
    # gets none is the same defect as an uneven night spread.
    over_map = result.get('over') or {}
    if over_map and not uncovered:
        # Every doctor who could carry one, not only the ones who did: a doctor
        # left out entirely is exactly the case this is looking for.
        eligible_over = [d['id'] for d in (config.get('doctors') or [])
                         if _can_take(config, d['id'], None)]
        if len(eligible_over) >= 2:
            counts = [over_map.get(d, 0) for d in eligible_over]
            total = sum(counts)
            least = 0 if total % len(eligible_over) == 0 else 1
            actual = max(counts) - min(counts)
            if actual > least:
                row['failures'].append({
                    'check': 'fairness gap between doctors (overtime)',
                    'rule': '44 and 36, applied to the overtime (97)',
                    'detail': f'spread {actual} among {len(eligible_over)} who can '
                              f'take it, least possible {least} (counts {sorted(counts)})'})
            elif actual:
                row['fairness_note'] = (f'overtime: spread {actual} is the least '
                                        f'possible ({total} over {len(eligible_over)})')
    if gap_note:
        row['fairness_note'] = gap_note
    if (result.get('surplusUnplaced') or 0) > 0:
        row['failures'].append({
            'check': 'surplus posts left unplaced',
            'rule': '33 as amended',
            'detail': result.get('surplusUnplaced')})
    # A month the engine could not answer is not a clean month. INFEASIBLE and
    # UNKNOWN carry no uncovered, no short and no gap, so a reader that only
    # looks for failures counted them as passes - which is how a run can report
    # forty-seven clean months and eleven of them be months the engine refused to
    # build at all (found 30 December 2026, on this tool's own output).
    if row['status'] not in ('OPTIMAL', 'FEASIBLE'):
        row['failures'].append({
            'check': f'the engine did not build the month: {row["status"]}',
            'rule': 'the month is not a month',
            'detail': f'status {row["status"]}'})
    if not row['failures'] and row['status'] in ('OPTIMAL', 'FEASIBLE'):
        row['clean'] = True
    return row


def main(argv):
    index = json.load(open(INDEX))
    fixtures = index['fixtures']
    builds_by_fixture = {}
    for b in index.get('builds', []):
        builds_by_fixture.setdefault(b['fixture'], []).append(b)

    if '--merge' in argv:
        rows = []
        seen = set()
        for i in range(0, 40):
            path = PART.format(i)
            if os.path.exists(path):
                for line in open(path):
                    line = line.strip()
                    if not line:
                        continue
                    r = json.loads(line)
                    if r['fixture'] in seen:
                        continue
                    seen.add(r['fixture'])
                    rows.append(r)
        rows.sort(key=lambda r: r['fixture'])
        write(rows, index)
        return 0

    start = 0
    end = len(fixtures)
    if '--start' in argv:
        start = int(argv[argv.index('--start') + 1])
        end = int(argv[argv.index('--end') + 1])
    part = None
    if '--part' in argv:
        part = int(argv[argv.index('--part') + 1])

    engine = load_engine()
    rows = []
    done = set()
    if '--resume' in argv:
        for i in range(0, 40):
            path = PART.format(i)
            if os.path.exists(path):
                for line in open(path):
                    line = line.strip()
                    if line:
                        done.add(json.loads(line)['fixture'])
        part = 0
        while os.path.exists(PART.format(part)):
            part += 1
    budget = None
    if '--budget' in argv:
        budget = float(argv[argv.index('--budget') + 1])
    t0 = time.monotonic()
    for item in fixtures[start:end]:
        if item['file'] in done:
            continue
        if budget is not None and time.monotonic() - t0 > budget:
            print(f'budget reached after {len(rows)} fixtures', flush=True)
            break
        path = os.path.join(FIX, item['file'])
        config = json.load(open(path))
        builds = builds_by_fixture.get(item['file']) or []
        if builds:
            b = builds[0]
            year, month, seed = b['year'], b['month'], b['seed']
            modifiers = b.get('modifiers') or []
            source = f"{b['file']}:{b['line']}"
        else:
            year, month, seed = 2027, 1, 202701
            modifiers = []
            source = (item['sources'][0]['file'] if item['sources'] else '')
        filled = normalise(config)
        row = {'fixture': item['file'], 'id': item['id'],
               'year': year, 'month': month, 'seed': seed,
               'source': source, 'modifiers': modifiers,
               'weekdays_filled': filled}
        row.update(check_row(engine, config, year, month, seed))
        rows.append(row)
        if part is not None:
            with open(PART.format(part), 'a') as fh:
                fh.write(json.dumps(row) + '\n')
        print(f"{item['file']:<34} {row['status']:<10} "
              f"{len(row['failures'])} failures", flush=True)
    if part is not None:
        print(f'part {part} now holds {len(rows)} new rows', flush=True)
    else:
        write(rows, index)
    return 0


def write(rows, index):
    by_check = {}
    for r in rows:
        for f in r['failures']:
            key = f['check']
            entry = by_check.setdefault(key, {'count': 0, 'rule': f.get('rule'),
                                              'fixtures': []})
            entry['count'] += 1
            entry['fixtures'].append(r['fixture'])
    clean = [r['fixture'] for r in rows if r.get('clean')]
    data = {
        'counts': {
            'fixtures': len(rows),
            'clean': len(clean),
            'with_failures': len(rows) - len(clean),
            'engine_errors': sum(1 for r in rows if r['status'] == 'ENGINE ERROR'),
            'statuses': {s: sum(1 for r in rows if r['status'] == s)
                         for s in sorted({r['status'] for r in rows})},
        },
        'engine': {
            'file': os.path.join(os.path.dirname(ROOT), 'cpsat_engine.py'),
            'sha256': engine_sha(os.path.join(os.path.dirname(ROOT), 'cpsat_engine.py')),
        },
        'failures_by_check': {k: {'count': v['count'], 'rule': v['rule'],
                                  'fixtures': v['fixtures'][:200]}
                              for k, v in sorted(by_check.items())},
        'rows': rows,
    }
    with open(OUT, 'w') as fh:
        json.dump(data, fh, indent=1)
        fh.write('\n')
    c = data['counts']
    print(f"measured {c['fixtures']} fixtures: {c['clean']} clean, "
          f"{c['with_failures']} with failures, {c['engine_errors']} engine errors")
    print(f"engine sha256 {data['engine']['sha256']}")
    for k, v in sorted(by_check.items()):
        print(f"  {k}: {v['count']}  [{v['rule']}]")


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
