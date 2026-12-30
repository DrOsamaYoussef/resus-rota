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

if __name__=='__main__': unittest.main()
