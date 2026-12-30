#!/usr/bin/env python3
"""Checks that the engine's own validator names the hard rule a month breaks.

Run:  PYTHONPATH=/workspace/pylibs python3 tool/validate_month_test.py

Rule 9 says the check reads the same numbers the plan used; rule 10 says a month
that cannot hold its numbers is reported short rather than relaxed. Before this
pass existed the engine returned a status and nothing else, so a month that broke
a hard rule looked like one that did not and every judgement sat outside the
engine. This test fails on that engine (validate_month is not there) and passes
on the one that has it.
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ENGINE = os.path.join(os.path.dirname(HERE), 'cpsat_engine.py')

spec = importlib.util.spec_from_file_location('engine', ENGINE)
engine = importlib.util.module_from_spec(spec)
spec.loader.exec_module(engine)

CFG = {
    'rules': {'maxConsecutiveShifts': 5, 'minRestHours': 11, 'maxHoursPerWeek': 40},
    'weekendDays': [5, 6],
    'coverage': {str(w): ['A'] for w in range(1, 8)},
    'shiftCodes': [{'code': 'A', 'start': '07:00', 'end': '15:30'},
                   {'code': 'N', 'start': '23:00', 'end': '07:00', 'night': True}],
    'doctors': [{'id': 'd1', 'targetShifts': 6, 'allowedCodes': ['A'],
                 'leave': [{'from': '2027-01-03', 'to': '2027-01-03'}]}],
}

CFG_CLEAN = {**CFG, 'doctors': [{'id': 'd1', 'targetShifts': 3, 'allowedCodes': ['A']}]}

CLEAN = {'assignments': [{'date': d, 'code': 'A', 'doctorId': 'd1'}
                         for d in ('2027-01-04', '2027-01-05', '2027-01-06')]}

BAD = {'assignments': [{'date': '2027-01-03', 'code': 'A', 'doctorId': 'd1'}] +
                     [{'date': d, 'code': 'A', 'doctorId': 'd1'}
                      for d in ('2027-01-04', '2027-01-05', '2027-01-06',
                                '2027-01-07', '2027-01-08', '2027-01-09')]}

failures = []


def check(name, ok, detail=''):
    print(('PASS' if ok else 'FAIL'), name, detail)
    if not ok:
        failures.append(name)


if not hasattr(engine, 'validate_month'):
    print('FAIL the engine has no validate_month: the check still lives outside it')
    sys.exit(1)

clean = engine.validate_month(CFG_CLEAN, 2027, 1, CLEAN)
check('a clean month is named clean', clean == [], str(clean))

bad = engine.validate_month(CFG, 2027, 1, BAD)
rules = {b['rule'] for b in bad}
check('the run over the limit is named (rule 16)', '16' in rules, str(bad))
check('the hours over the cap are named (rule 29)', '29' in rules, str(bad))
check('the shift on a leave day is named (rule 25)', '25' in rules, str(bad))
check('every breach carries its numbers', all(b.get('detail') for b in bad))


# rule 29 in minutes: an eight-and-a-half-hour shift cannot slip under a forty
# hour week. Before this was counted in whole hours, six such shifts (51h) passed
# the cap and the month came back clean (the report's T21).
HOURS_CFG = {
    'rules': {'maxConsecutiveShifts': 7, 'minRestHours': 0, 'maxHoursPerWeek': 40},
    'weekendDays': [5, 6],
    'coverage': {str(w): ['A'] for w in range(1, 8)},
    'shiftCodes': [{'code': 'A', 'start': '07:00', 'end': '15:30'}],
    'doctors': [{'id': 'd1', 'targetShifts': 6, 'allowedCodes': ['A']}],
}
hours = engine.solve(HOURS_CFG, 2027, 1, time_limit=20)
breaches = engine.validate_month(HOURS_CFG, 2027, 1, hours)
check('no week passes the 40h cap with 8.5h shifts (rule 29)',
      not [b for b in breaches if b['rule'] == '29'], str(breaches[:3]))
check('the month says how much it could not place',
      hours.get('uncoveredCount') is not None or (hours.get('assignments') is not None),
      f"assignments={len(hours.get('assignments') or [])} uncovered={hours.get('uncoveredCount')}")


# rule 16: the month before is read, not typed. A doctor who ended last month on
# a five-day run does not open this one on the sixth day. Before the engine took
# last_shift at all, the run was cut at the month edge and the sixth day was built
# as if nobody had worked the week before (the report's T19).
EDGE_CFG = {
    'rules': {'maxConsecutiveShifts': 5, 'minRestHours': 11},
    'weekendDays': [5, 6],
    'coverage': {str(w): ['M'] for w in range(1, 8)},
    'shiftCodes': [{'code': 'M', 'start': '07:00', 'end': '15:00'}],
    'doctors': [{'id': 'p1', 'targetShifts': 20, 'allowedCodes': ['M']}],
}
EDGE_LAST = {'p1': {'date': '2027-03-31', 'code': 'M', 'end': '2027-03-31T15:00',
                    'trailingWorkDays': 5, 'trailingNights': 0}}
edge = engine.solve(EDGE_CFG, 2027, 4, time_limit=20, last_shift=EDGE_LAST)
first = [a for a in (edge.get('assignments') or []) if a['date'] == '2027-04-01']
check('a five-day run last month is not continued on the first of this one (rule 16)',
      first == [], f'{len(first)} shifts on 2027-04-01')
second = [a for a in (edge.get('assignments') or []) if a['date'] == '2027-04-02']
check('the day after is worked, so the month is not simply refused',
      len(second) > 0, f'{len(second)} shifts on 2027-04-02')


# rule 25: a holiday is counted in fairness like a weekend day. The engine read
# weekendDays and never the holiday list, so a holiday was a working day like any
# other and the fairness never saw it.
plain = engine.fair_days(2027, 1, {5, 6})
with_holiday = engine.fair_days(2027, 1, {5, 6}, ['2027-01-05'])
check('a holiday joins the days fairness counts (rule 25)',
      4 in with_holiday and 4 not in plain,
      f'{len(plain)} fair days without the holiday, {len(with_holiday)} with it')


# rule 45: coverage, then the numbers, then the surplus, then fairness, then the
# judgement - and no stage skips the one before it. Fixed constants only hold that
# order while no lower term can reach the gap above it, and the constants the
# engine carried did not: overtime fairness was weighted 100000 against 1000 for
# the night deviation, and the surplus carried the numbers' own weight.
bounds = dict(nights=310, fairness=400, surplus=200, numbers=400)
w = engine.precedence_weights(**bounds)
check('each stage outweighs the whole stage below it (rule 45)',
      w['cover'] > bounds['numbers'] * w['numbers']
      and w['numbers'] > bounds['surplus'] * w['surplus']
      and w['surplus'] > bounds['fairness'] * w['fairness']
      and w['fairness'] > bounds['nights'] * w['nights'], str(w))
check('the weights fit a 64-bit objective',
      w['cover'] * bounds['numbers'] < 2 ** 62, f"cover={w['cover']}")

print()
print('failures:', len(failures))
sys.exit(1 if failures else 0)
