#!/usr/bin/env python3
"""Record the model that ANSWERED, not the first one the engine built.

The engine does not always build one model. On his own January it builds a strict
one, gets INFEASIBLE from it, and rebuilds with the cover relaxed; the month comes
from the second. `record_model.py` swaps cp_model for a recorder and stops at the
first Solve, so what it emits is the model the engine was about to try - on that
department, the one it throws away. Solving that spec answers INFEASIBLE in half a
second, which is how this was found.

So this recorder keeps the real solver in place. It wraps CpModel only to remember
every model the engine builds, wraps CpSolver only to remember which model each
Solve was called on and what came back, and at the end emits the proto of the last
model whose solve produced an answer. ortools writes the proto, so the spec is the
engine's own model, serialised, not a transcription of it.

    PYTHONPATH=/workspace/pylibs:/workspace/fixes python3 record_answering_model.py \
        payload.json 2027 1 --emit spec.json --time 25
"""
import hashlib
import json
import sys
import types

from ortools.sat.python import cp_model


MODELS = []
SOLVES = []


class RecordingModel(cp_model.CpModel):
    def __init__(self, *a, **k):
        super().__init__(*a, **k)
        MODELS.append(self)


class LoggingSolver:
    """The real solver, with a note of which model it was asked about."""

    def __init__(self, *a, **k):
        self._solver = cp_model.CpSolver(*a, **k)

    def Solve(self, model, *a, **k):
        status = self._solver.Solve(model, *a, **k)
        SOLVES.append({'model': MODELS.index(model) if model in MODELS else None,
                       'status': int(status),
                       'name': self._solver.StatusName(status)})
        return status

    def __getattr__(self, name):
        return getattr(self._solver, name)


def main():
    payload_path = sys.argv[1]
    year, month = int(sys.argv[2]), int(sys.argv[3])
    emit = sys.argv[sys.argv.index('--emit') + 1] if '--emit' in sys.argv else None
    seconds = float(sys.argv[sys.argv.index('--time') + 1]) if '--time' in sys.argv else 20.0
    attempts = int(sys.argv[sys.argv.index('--attempts') + 1]) if '--attempts' in sys.argv else 1

    sys.path.insert(0, '/workspace/fixes')
    import cpsat_engine as engine

    engine.cp_model = types.SimpleNamespace(
        CpModel=RecordingModel, CpSolver=LoggingSolver,
        OPTIMAL=cp_model.OPTIMAL, FEASIBLE=cp_model.FEASIBLE,
        INFEASIBLE=cp_model.INFEASIBLE, UNKNOWN=cp_model.UNKNOWN,
        MODEL_INVALID=cp_model.MODEL_INVALID, CpSolverStatus=cp_model.CpSolverStatus)

    payload = json.load(open(payload_path))
    config = payload.get('config', payload)
    result = engine.solve(config, year, month, time_limit=seconds,
                          seed=payload.get('seed'), attempts=attempts,
                          carried_nights=payload.get('carriedNights') or None,
                          last_shift=payload.get('lastShift') or None)

    answered = [s for s in SOLVES if s['name'] in ('OPTIMAL', 'FEASIBLE')]
    chosen = (answered or SOLVES or [None])[-1]
    summary = {
        'engine_file_sha': hashlib.sha256(open(engine.__file__, 'rb').read()).hexdigest()[:12],
        'models_built': len(MODELS),
        'models': [{'vars': len(m.Proto().variables), 'constraints': len(m.Proto().constraints)}
                   for m in MODELS],
        'solves': SOLVES,
        'chosen_model': chosen['model'] if chosen else None,
        'engine_status': result.get('status'),
        'engine_shifts': len(result.get('assignments') or []),
        'engine_uncovered': result.get('uncoveredCount'),
    }
    print(json.dumps(summary, indent=1))

    if emit and chosen and chosen['model'] is not None:
        proto = MODELS[chosen['model']].Proto()
        # The engine expresses everything as a linear comparison, but say so with a
        # number instead of trusting it: anything that is not linear is counted and
        # reported, never dropped in silence.
        linear = [c for c in proto.constraints if list(c.linear.coeffs)]
        other = len(proto.constraints) - len(linear)
        spec = {
            'engine_file_sha': summary['engine_file_sha'],
            'source': 'ortools CpModelProto, recorded from the model that answered',
            'chosen_model': chosen['model'],
            'variables': [{'name': v.name, 'domain': list(v.domain)}
                          for v in proto.variables],
            'constraints': [{'vars': list(c.linear.vars), 'coeffs': list(c.linear.coeffs),
                             'domain': list(c.linear.domain)}
                            for c in linear],
            'objective': {'vars': list(proto.objective.vars),
                          'coeffs': list(proto.objective.coeffs),
                          'offset': proto.objective.offset}
            if proto.objective.vars else None,
        }
        json.dump(spec, open(emit, 'w'))
        print('spec written to', emit, len(spec['variables']), 'variables',
              len(spec['constraints']), 'linear constraints,',
              other, 'constraints that were not linear')


if __name__ == '__main__':
    main()
