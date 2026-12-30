"""python3 test_engine.py  (needs ortools)"""
import copy, unittest
import cpsat_engine as e

def cfg(n=5, **rules):
    codes=[{'code':'D','start':'07:00','end':'19:00'},{'code':'E','start':'19:00','end':'07:00'},
           {'code':'X','start':'09:00','end':'17:30'}]
    return {'shiftCodes':codes,'weekendDays':[5,6],
            'coverage':{str(d):['D','E'] for d in range(1,8)},
            'rules':dict({'minRestHours':11},**rules),
            'doctors':[{'id':f'p{i}','targetShifts':12} for i in range(n)]}

def run(c,**kw):
    return e.solve(c,2027,2,time_limit=12,seed=1,**kw)

def hard(r): return [b for b in r['breaches'] if b['severity']=='hard' and b['rule']!=23]

class T(unittest.TestCase):
    def ok(self,r):
        self.assertIn(r['status'],('OPTIMAL','FEASIBLE')); self.assertEqual(hard(r),[])
    def test_basic(self): self.ok(run(cfg()))
    def test_left_and_leave(self):
        c=cfg(6); c['doctors'][0]['leftDate']='2027-02-09'
        c['doctors'][1]['leave']=[{'from':'2027-02-05','to':'2027-02-14'}]
        r=run(c); self.ok(r)
        for a in r['assignments']:
            if a['doctorId']=='p0': self.assertLessEqual(a['date'],'2027-02-09')
            if a['doctorId']=='p1': self.assertFalse('2027-02-05'<=a['date']<='2027-02-14')
    def test_surplus_outside_cover(self):
        c=cfg(6)
        for d in c['doctors']: d['targetShifts']=10
        r=run(c,surplus={'distributable':['X'],'order':[{'code':'X','weekday':w} for w in range(1,8)]})
        self.ok(r)
        self.assertEqual(sum(a['code']=='X' for a in r['assignments']),4)
    def test_edge_kept_when_relaxed(self):
        # The month edge is kept: rest and the run are read from the tail (rules
        # 41 and 38). What changed on 30 December is rule 44's family: the family
        # a month opens on is a preference, not a prohibition, so this asserts the
        # rest and the run, not the absence of every shift on the first day.
        c=cfg(4)
        tail={f'p{i}':{'date':'2027-01-31','code':'E','end':'2027-02-01T07:00',
                       'trailingWorkDays':5,'trailingNights':4} for i in range(4)}
        r=run(c,last_shift=tail)
        self.assertIn(r['status'],('OPTIMAL','FEASIBLE'))
        # Rest is what keeps the first day: the tail ends at 07:00 on 1 February,
        # so a day shift at 07:00 that morning has no rest behind it. Every doctor
        # here carries that tail, so the D post on the first day is empty and is
        # reported (rule 20) - the family rule is no longer the thing that does it.
        self.assertFalse([a for a in r['assignments']
                          if a['date']=='2027-02-01' and a['code']=='D'])
        self.assertTrue([b for b in r['breaches'] if b['rule']==20
                         and b.get('date')=='2027-02-01'])
    def test_pin_inside_leave(self):
        c=cfg(); c['doctors'][0]['absent']=[{'from':'2027-02-03'}]
        c['doctors'][0]['pins']=[{'date':'2027-02-03','code':'D'}]
        with self.assertRaises(ValueError): run(c)
    def test_unknown_code(self):
        c=cfg(); c['coverage']['1']=['Z']
        with self.assertRaisesRegex(ValueError,'Z'): run(c)
    def test_backward_setting(self):
        c=cfg(noBackwardShiftWithoutDayOff=False,minRestHours=8)
        c['doctors'][0]['pins']=[{'date':'2027-02-02','code':'X'},{'date':'2027-02-03','code':'D'}]
        self.ok(run(c))
    def test_week_hours_in_minutes(self):
        c=cfg(8,maxHoursPerWeek=36)
        for d in c['doctors']: d['targetShifts']=7
        self.ok(run(c))
    def test_block_settings_never_make_it_fail(self):
        self.ok(run(cfg(maxSingleDayBlocks=0,maxBlocks=2,blockMaxDays=3,maxFamilySwitches=1,
                        daysOffPerLongBlock=2,daysOffBlockThreshold=3)))

    def test_hours_ceiling_never_blocks_the_month(self):
        # A ceiling of hours is a setting: rules 11 and 39 keep ceilings reported
        # and out of the hard set, and the document sets no maximum of hours. A
        # month that a ceiling would make impossible still builds, and the ceiling
        # is named by its own setting in the report.
        c=cfg(6,maxHoursPerMonth=20)
        for d in c['doctors']: d['targetShifts']=12
        r=run(c)
        self.ok(r)
        over=[b for b in r['breaches'] if b.get('setting')=='maxHoursPerMonth']
        self.assertTrue(over)
        self.assertTrue(all(b['severity']=='soft' for b in over))

    def test_hours_floor_is_a_warning(self):
        # Rule 29: a floor in hours is a check on the number, reported as a
        # warning when a doctor falls under it - never a hard breach.
        c=cfg(minHoursPerMonth=5000)
        r=run(c)
        self.ok(r)
        under=[b for b in r['breaches'] if b['rule']==29]
        self.assertTrue(under)
        self.assertTrue(all(b['severity']=='soft' for b in under))

    def test_rule44_is_a_preference(self):
        # Rule 44: a month that ended on nights opens on nights - where fairness
        # allows. The cover comes first (rule 45), so a doctor whose previous
        # month ended on a night may still take the day shift the cover needs on
        # the first day, and the switch is counted and reported.
        # Two doctors, one day post every day of February (28 posts), a number of
        # 14 each: the month is only full if the doctor whose January ended on a
        # night can take the day shift the cover needs on the first.
        c=cfg(2,maxFamilySwitches=0)
        c['coverage']={str(d):['D'] for d in range(1,8)}
        for d in c['doctors']: d['targetShifts']=14
        tail={'p0':{'date':'2027-01-30','code':'E','end':'2027-01-31T07:00'}}
        r=run(c,last_shift=tail)
        self.ok(r)
        self.assertFalse([b for b in r['breaches'] if b['rule']==20])
        switches=[b for b in r['breaches'] if b['rule']==44]
        self.assertTrue(all(b['severity']=='soft' for b in switches))

    def test_search_budget_attempts(self):
        # Rule 74 clause 3: the department's attempt ceiling is read. One attempt
        # means one arrangement, not the engine's fixed three.
        c=cfg(searchBudgetAttempts=1)
        r=run(c)
        self.ok(r)
        self.assertEqual(len(r.get('arrangements') or []),1)

    def test_search_budget_minutes(self):
        # The same clause from the other side: a budget of a second ends the
        # search after the first arrangement, and the month still comes back.
        c=cfg(searchBudgetMinutes=0.02,searchBudgetAttempts=200)
        r=run(c)
        self.ok(r)
        self.assertLessEqual(len(r.get('arrangements') or []),2)

    def test_empty_post_priority_nights_last(self):
        # Rule 74 clause 4: where a post must stay empty, the nights are the last
        # to be left. Five doctors with a number of 11 give a capacity of 55
        # against 56 posts in February, so exactly one post is empty - and it must
        # be the night code, not the day one.
        c=cfg(5)
        for d in c['doctors']: d['targetShifts']=11
        r=run(c)
        self.assertIn(r['status'],('OPTIMAL','FEASIBLE'))
        empty=[(u['date'],u['code']) for u in r.get('uncovered') or []]
        self.assertEqual(len(empty),1)
        self.assertEqual(empty[0][1],'E')

    def test_empty_post_priority_is_read(self):
        # The department may say the other way round: with the night code asked
        # first, the empty post is the day one.
        c=cfg(5,emptyPostPriority=['E','D'])
        for d in c['doctors']: d['targetShifts']=11
        r=run(c)
        empty=[(u['date'],u['code']) for u in r.get('uncovered') or []]
        self.assertEqual(len(empty),1)
        self.assertEqual(empty[0][1],'D')

    def test_least_covered_walk_when_the_order_is_empty(self):
        # Rule 34: where the department's priority list is empty, the surplus walks
        # the least-covered days first. Stage three of plan_surplus is that walk;
        # this fails if the branch is unreachable (surplusFallback stays 0) and if
        # the surplus is dropped instead of placed.
        c=cfg(8)
        for d in c['doctors']: d['targetShifts']=14
        r=run(c,surplus={'distributable':['D','E'],'order':[]})
        self.ok(r)
        self.assertGreater(r.get('surplusFallback') or 0,0)
        self.assertEqual(len(r['surplusPerDay'])>0,True)

    def test_leave_lowers_the_number(self):
        # A decision of 30 December 2026, approved by the head in his own words:
        # leave days lower the number exactly as a late start and an early exit do.
        # This is Enas's real record - maternity leave 26 Oct to 17 Jan and a number
        # of 18 - on January 2027, where 14 of the 31 days are left. The engine must
        # arrive at 8 on its own; before the change it returned 18 and paid for the
        # gap with ten empty posts.
        doc={'id':'x','targetShifts':18,
             'leave':[{'from':'2026-10-26','to':'2027-01-17'}]}
        dates=e.month_dates(2027,1)
        blocked=e.absent_days(doc,2027,1,dates)
        self.assertEqual(len([d for d in dates if d not in blocked]),14)
        self.assertEqual(e.doctor_quota(doc,2027,1,dates,blocked,False),8)
        # A number the app already reduced is not reduced a second time.
        self.assertEqual(e.doctor_quota(doc,2027,1,dates,blocked,True),18)
        # A doctor with no leave and no start or exit keeps the number he was given.
        self.assertEqual(e.doctor_quota({'id':'y','targetShifts':18},2027,1,dates,set(),False),18)

    def test_keep_full_share_on_leave_reports_the_shortfall(self):
        # The exception is the department's setting and it is off by default. With it
        # on, the number stays where it was written and the month reports the
        # shortfall (rule 23) instead of hiding it behind an empty post.
        doc={'id':'x','targetShifts':18,
             'leave':[{'from':'2026-10-26','to':'2027-01-17'}]}
        dates=e.month_dates(2027,1)
        blocked=e.absent_days(doc,2027,1,dates)
        self.assertEqual(e.doctor_quota(doc,2027,1,dates,blocked,False,
                                        keep_share_on_leave=True),18)
        self.assertEqual(e.doctor_quota(doc,2027,1,dates,blocked,False),8)
        # The wiring is measured, not asserted here: on his real department the
        # engine derives Enas's 8 by itself from this same record, and with
        # keepFullShareOnLeave set the month reports her shortfall as rule 23.

    def test_pin_on_a_leave_day_is_refused_by_name(self):
        # T07/T13. A pin is a hard record, so a pin on a day the doctor is on leave
        # must be refused with the doctor named - not executed, and not dropped in
        # silence. The same pin on a working day is still honoured.
        c=cfg(4)
        c['doctors'][0]['leave']=[{'from':'2027-02-03','to':'2027-02-05'}]
        with self.assertRaises(ValueError) as caught:
            e.normalize_fixed(c,2027,2,[{'date':'2027-02-04','code':'D','doctorId':'p0'}])
        self.assertIn('p0',str(caught.exception))
        self.assertIn('unavailable',str(caught.exception))
        self.assertEqual(len(e.normalize_fixed(c,2027,2,
                         [{'date':'2027-02-09','code':'D','doctorId':'p0'}])),1)

    def test_holidays_are_counted_like_a_weekend_day(self):
        # T29. Rule 25: a holiday is counted in fairness like a weekend day. Monday
        # 4 January 2027 is a working day by the calendar, so without the holiday
        # list it is not a fair day; with it, it is.
        plain=e.fair_days(2027,1,{5,6})
        self.assertNotIn(3,plain)
        with_holiday=e.fair_days(2027,1,{5,6},['2027-01-04'])
        self.assertIn(3,with_holiday)

    def test_a_broken_config_says_what_is_wrong(self):
        # T27. A bad config is refused with a sentence, not a KeyError from a line
        # number the head cannot read.
        for bad, words in (({}, 'shiftCodes'), ({'shiftCodes':[]}, 'shiftCodes')):
            with self.assertRaises(ValueError) as caught:
                e.validate_config(bad)
            self.assertIn(words,str(caught.exception))

    def test_last_shift_reaches_the_relaxed_attempt(self):
        # T18/T19. When the month cannot be built as asked, the second attempt lets
        # posts stay empty - and it must still carry the previous month's tail, or
        # the relaxed month silently drops the boundary and breaks the run cap.
        tail={'p0':{'date':'2027-01-31','code':'E','end':'2027-02-01T07:00',
                    'trailingNights':1,'trailingWorkDays':1}}
        r=e._solve_once(cfg(4),2027,2,time_limit=8,seed=1,allow_uncovered=True,
                        last_shift=tail)
        entry=[b for b in (r.get('boundary') or []) if b.get('doctorId')=='p0']
        self.assertTrue(entry, 'the relaxed attempt dropped last_shift entirely')
        self.assertTrue(entry[0].get('known'))
        self.assertEqual(entry[0].get('date'),'2027-01-31')

    def test_a_refusal_names_its_rule(self):
        # T14. A refusal that says what happened but not which rule it answers to
        # leaves the head guessing at a policy. Rule 51 requires the reason to be
        # named when a month is short; rule 40 requires the app to try more than one
        # arrangement and say which was fairest. Both must appear by number.
        c=cfg(1)
        for d in c['doctors']: d['targetShifts']=12
        r=run(c)
        reasons=[a.get('reason') or '' for a in (r.get('arrangements') or [])]
        self.assertTrue(reasons)
        self.assertTrue(any('rule 51' in x or 'rule 40' in x or 'rule 32' in x
                            for x in reasons), reasons)
        for x in reasons:
            self.assertIn('rule ', x, f'a reason with no rule number: {x!r}')

    def test_hours_are_minutes_not_truncated(self):
        # T21. Hours were said to be truncated. They are not: the month counts
        # minutes and only prints hours, and the ceiling is reported against its own
        # setting name without ever making the month unclean (rules 11 and 39).
        c=cfg(4)
        for d in c['doctors']: d['targetShifts']=4
        c['rules']['maxHoursPerDay']=11
        r=run(c)
        self.assertIn(r['status'],('OPTIMAL','FEASIBLE'))
        over=[b for b in r['breaches'] if b.get('setting')=='maxHoursPerDay']
        self.assertTrue(over)
        self.assertTrue(all(b['severity']=='soft' for b in over))
        self.assertIn('12.0h', over[0]['detail'])

    def test_contract_fields_agree_with_the_live_service(self):
        # The live service is the oracle for values, not for rules. On the same
        # department it returned these values; ours must match the ones that are a
        # function of the input, and must differ - deliberately - on the number.
        import json as _json
        p=_json.load(open('/workspace/oracleB2.json'))
        live=_json.load(open('/workspace/oracleB2_out.json'))['result']
        r=e.solve(p['config'],2027,2,time_limit=15,seed=202702)
        self.assertEqual(r['holidayDays'],live['holidayDays'])
        self.assertEqual(r['fixedAssignments'],live['fixedAssignments'])
        self.assertEqual(r['maxDaysOffSetting'],live['maxDaysOffSetting'])
        self.assertEqual(r['edgeApplied'],live['edgeApplied'])
        # The one deliberate difference: a2 is on leave 4-5 February. The live
        # service keeps his 14 and calls it the record; this engine lowers it, by
        # the head's own decision, and says so in the sentence.
        self.assertEqual(live['quotaPerDoctor']['a2'],14)
        self.assertEqual(r['quotaPerDoctor']['a2'],13)
        self.assertIn('30 December 2026',r['quotaBasis']['a2'])
        self.assertNotIn('the number is the record',r['quotaBasis']['a2'])
        self.assertEqual(r['quotaBasis']['a1'],'flat: the number is the record (rule 17)')

    def test_family_order_follows_the_last_shift(self):
        # The family a doctor carries comes from the code of his last shift, and a
        # night is the evening family. No last shift, no order - an invented one
        # would be a claim about a month we were never told.
        import json as _json
        p=_json.load(open('/workspace/oracleB2.json'))
        self.assertNotIn('familyOrder',e.solve(p['config'],2027,2,time_limit=12,seed=202702))
        tail={'a1':{'date':'2027-01-31','code':'E','end':'2027-02-01T07:00',
                    'trailingNights':1,'trailingWorkDays':1}}
        r=e.solve(p['config'],2027,2,time_limit=12,seed=202702,last_shift=tail)
        self.assertTrue(r['edgeApplied'])
        self.assertEqual(r['familyOrder']['a1']['carried'],'evening')
        self.assertIn(r['familyOrder']['a1']['opensWith'],('morning','evening'))
        self.assertIn('a1',r['familyOrderOk'])

    def test_surplus_and_days_off_match_the_live_service(self):
        # Two more fields read from the oracle on a department built to force them:
        # sixty numbers against fifty-six posts, a surplus order in the rules, and
        # the days-off setting at 2.
        import json as _json
        p=_json.load(open('/workspace/oracleF.json'))
        live=_json.load(open('/workspace/oracleF_out.json'))['result']
        r=e.solve(p['config'],2027,2,time_limit=12,seed=202704)
        self.assertEqual(r['surplusPlanned'],live['surplusPlanned'])
        self.assertEqual(r['surplusFilled'],live['surplusFilled'])
        self.assertEqual(r['maxDaysOffSetting'],live['maxDaysOffSetting'])
        self.assertEqual(r['uncoveredCount'],live['uncoveredCount'])

    def test_days_off_arithmetic_is_the_one_the_oracle_showed(self):
        # The count is not invented: with the setting at 1 the live service named 21
        # days for a doctor working three days in February, and that is the sum of
        # (run length - 1) over his runs of days off, taken from each run's first
        # day. The same arithmetic here, on a month whose answer is known by hand.
        dates=e.month_dates(2027,2)
        assignments=[{'date':'2027-02-04','code':'D','doctorId':'x'},
                     {'date':'2027-02-13','code':'D','doctorId':'x'},
                     {'date':'2027-02-24','code':'D','doctorId':'x'}]
        total, by = e._days_off_breaches(assignments,dates,1)
        self.assertEqual(total,21)
        self.assertEqual(by['x'],[f'2027-02-{d:02d}' for d in (1,2,5,6,7,8,9,10,11,14,15,16,17,18,19,20,21,22,25,26,27)])
        self.assertEqual(e._days_off_breaches(assignments,dates,None),(0,{}))

    def test_a_fixed_post_that_breaks_the_order_is_reported(self):
        # The live service honours a fixed post the head wrote himself and reports
        # the rule it broke instead of refusing the month. Rule 41, named.
        cfg={'shiftCodes':[{'code':'D','start':'07:00','end':'19:00'},
                           {'code':'E','start':'19:00','end':'07:00'}],
             'weekendDays':[5,6],'coverage':{'1':['D','E']},'rules':{},'doctors':[]}
        out=e._fixed_breaches(cfg,[{'date':'2027-02-01','code':'E','doctorId':'a1'},
                                   {'date':'2027-02-02','code':'D','doctorId':'a1'}])
        self.assertEqual(len(out),1)
        self.assertEqual(out[0]['rule'],41)
        self.assertEqual(out[0]['doctorId'],'a1')
        self.assertEqual(out[0]['date'],'2027-02-02')

    def test_a_fixed_post_that_breaks_rest_still_builds_the_month(self):
        # Rule 27: a fixed post is a hard record, not a hint - the head wrote it
        # himself. The live service honours it and reports the rule it broke; this
        # engine used to make the month impossible instead, which is the one thing
        # a record must never do. On the oracle's own department (a night on 1 Feb
        # and a day on 2 Feb for the same doctor) the month must build and the
        # breach must be named.
        import json as _json
        p=_json.load(open('/workspace/oracleG.json'))
        live=_json.load(open('/workspace/oracleG_out.json'))['result']
        r=e.solve(p['config'],2027,2,time_limit=15,seed=p.get('seed',202705))
        self.assertIn(r['status'],('OPTIMAL','FEASIBLE'))
        self.assertGreater(len(r.get('assignments') or []),0)
        mine=[b for b in (r.get('fixedBreaches') or []) if b['rule']==41]
        theirs=[b for b in (live.get('fixedBreaches') or []) if b['rule']==41]
        self.assertEqual(len(mine),len(theirs))
        self.assertEqual(mine[0]['doctorId'],theirs[0]['doctorId'])
        self.assertEqual(mine[0]['date'],theirs[0]['date'])

if __name__=='__main__': unittest.main()
