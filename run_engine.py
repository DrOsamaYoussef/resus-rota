import json, sys, time
sys.path.insert(0, '/workspace/pylibs')
sys.path.insert(0, '.')
import cpsat_engine as E
p = json.load(open('payload.json'))
cfg = p['config']
surplus = {'order': (cfg.get('rules') or {}).get('surplusOrder') or []}
t0 = time.time()
print("starting", flush=True)
r = E.solve(cfg, 2027, 1, time_limit=float(sys.argv[1]) if len(sys.argv) > 1 else 60.0, surplus=surplus)
print('wall', round(time.time()-t0, 1))
print('status', r.get('status'), 'posts', r.get('posts'), 'uncovered', r.get('uncoveredCount'), 'capacity', r.get('capacity'))
print('surplus', r.get('surplusPlanned'), r.get('surplusFilled'), r.get('surplusPerCode'))
print('breaches', len(r.get('breaches') or []))
print('open', [(u['date'], u['code'], u['reason']) for u in (r.get('uncovered') or [])][:12])
print('arrangementsTried', r.get('arrangementsTried'), 'refused', r.get('arrangementsRefused'))
print('retargeted', [a for a in (r.get('arrangements') or []) if a.get('surplusRetargeted')])
print('arrangements', [(a.get('attempt'), a.get('uncovered'), a.get('accepted'),
                        a.get('surplusRetargeted'), (a.get('reason') or '')[:60])
                       for a in (r.get('arrangements') or [])])
