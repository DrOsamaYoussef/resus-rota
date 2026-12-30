#!/usr/bin/env python3
"""Put the engine's month and the phone's month side by side.

The engine's model is solved by cpsat_engine.py; the phone's model is dumped by
tool/phone_model_dump.mjs and solved by tool/solve_proto.py. Both are solved by the
same solver with the same seed and the same time limit, so a difference between the
two months is a difference in the model, not in the solver.

    python3 tool/compare_months.py <payload.json> <phone_out.json> [--time 60]

The phone's assignments are x_<doctorIndex>_<dayIndex>_<code>, which is how
rota_model.js names them; the day index is 0-based and the doctor index follows
config.doctors.
"""
import json
import sys

sys.path.insert(0, '/workspace/fixes')
import cpsat_engine as engine  # noqa: E402


def engine_month(payload, seconds, seed):
    config = payload['config']
    result = engine.solve(config, int(payload['year']), int(payload['month']),
                          time_limit=seconds, seed=seed,
                          carried_nights=payload.get('carriedNights') or None,
                          last_shift=payload.get('lastShift') or None)
    cells = {(a['doctorId'], a['date'], a['code']) for a in result.get('assignments') or []}
    return result, cells


def phone_month(payload, path):
    spec = json.load(open(path))
    year, month = int(payload['year']), int(payload['month'])
    doctors = [d['id'] for d in payload['config']['doctors']]
    cells = set()
    for name in spec['assignments']:
        _, i, d, c = name.split('_', 3)
        day = int(d) + 1
        cells.add((doctors[int(i)], f'{year:04d}-{month:02d}-{day:02d}', c))
    return spec, cells


def main():
    payload_path, phone_path = sys.argv[1], sys.argv[2]
    seconds = 60.0
    seed = 202701
    if '--time' in sys.argv:
        seconds = float(sys.argv[sys.argv.index('--time') + 1])
    if '--seed' in sys.argv:
        seed = int(sys.argv[sys.argv.index('--seed') + 1])
    payload = json.load(open(payload_path))
    result, engine_cells = engine_month(payload, seconds, seed)
    spec, phone_cells = phone_month(payload, phone_path)

    only_engine = sorted(engine_cells - phone_cells)
    only_phone = sorted(phone_cells - engine_cells)
    report = {
        'payload': payload_path,
        'engine': {
            'engine_file_sha': __import__('hashlib').sha256(
                open(engine.__file__, 'rb').read()).hexdigest()[:12],
            'status': result.get('status'),
            'objective': result.get('objective'),
            'shifts': len(engine_cells),
            'uncovered': result.get('uncoveredCount'),
            'seconds': result.get('wallTimeSeconds'),
        },
        'phone': {
            'model': phone_path,
            'status': spec['status'],
            'objective': spec['objective'],
            'shifts': len(phone_cells),
            'seconds': spec['wallTimeSeconds'],
        },
        'same_month': not only_engine and not only_phone,
        'cells_only_engine': len(only_engine),
        'cells_only_phone': len(only_phone),
        'sample_only_engine': only_engine[:10],
        'sample_only_phone': only_phone[:10],
    }
    per_doctor = {}
    for doctor, date, code in engine_cells:
        per_doctor.setdefault(doctor, {'engine': 0, 'phone': 0})['engine'] += 1
    for doctor, date, code in phone_cells:
        per_doctor.setdefault(doctor, {'engine': 0, 'phone': 0})['phone'] += 1
    report['per_doctor'] = per_doctor
    print(json.dumps(report, indent=1, default=str))


if __name__ == '__main__':
    main()
