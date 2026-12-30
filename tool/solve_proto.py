#!/usr/bin/env python3
"""Solve a model that was built somewhere else, and read the month out of it.

The phone's model is built by rota_model.js against the WASM CP-SAT; the engine's
model is built by cpsat_engine.py against the Python one. Both are the same kind of
object - integer variables, linear constraints with a domain, one objective - so a
model dumped to JSON can be rebuilt here and solved with the real solver. That is
what makes "does the phone produce the engine's month?" a measurement instead of an
argument: the two models are solved by the same solver, with the same seed and the
same time limit, and the assignments are compared.

    python3 solve_proto.py <model.json> <out.json> [--time 60] [--seed 202701]
"""
import json
import sys

from ortools.sat.python import cp_model


LIMIT = 2 ** 62


def clamp(value):
    """Protobuf int64 bounds arrive as floats near 2**63, which the Python
    solver's Domain refuses. No rota variable needs a bound anywhere near it."""
    value = int(value)
    return max(-LIMIT, min(LIMIT, value))


def solve(path, out_path, seconds, seed, workers):
    spec = json.load(open(path))
    model = cp_model.CpModel()
    variables = []
    for v in spec['variables']:
        lb, ub = clamp(v['domain'][0]), clamp(v['domain'][-1])
        variables.append(model.NewIntVar(lb, ub, v['name']))
    for c in spec['constraints']:
        expr = sum(coef * variables[i] for i, coef in zip(c['vars'], c['coeffs']))
        lb, ub = clamp(c['domain'][0]), clamp(c['domain'][-1])
        if lb == ub:
            model.Add(expr == lb)
        else:
            model.AddLinearConstraint(expr, lb, ub)
    objective = spec.get('objective')
    if objective:
        terms = [coef * variables[i] for i, coef in zip(objective['vars'], objective['coeffs'])]
        if terms:
            model.Minimize(sum(terms) + int(objective.get('offset') or 0))

    solver = cp_model.CpSolver()
    solver.parameters.max_time_in_seconds = seconds
    solver.parameters.random_seed = seed
    solver.parameters.num_search_workers = workers
    status = solver.Solve(model)
    name = solver.StatusName(status)
    result = {
        'model': path,
        'status': name,
        'wallTimeSeconds': round(solver.WallTime(), 3),
        'objective': None,
        'variables': len(variables),
        'constraints': len(spec['constraints']),
        'assignments': [],
    }
    if name in ('OPTIMAL', 'FEASIBLE'):
        result['objective'] = solver.ObjectiveValue()
        names = [v['name'] for v in spec['variables']]
        for index, var_name in enumerate(names):
            if solver.Value(variables[index]) == 1 and var_name.startswith('x_'):
                result['assignments'].append(var_name)
        result['assignment_count'] = len(result['assignments'])
    json.dump(result, open(out_path, 'w'), indent=1)
    print(json.dumps({k: result[k] for k in
                      ('status', 'wallTimeSeconds', 'objective', 'variables', 'constraints')}))
    print('assignments:', result.get('assignment_count', 0), '->', out_path)


if __name__ == '__main__':
    args = sys.argv[1:]
    model_path, out_path = args[0], args[1]
    seconds = 60.0
    seed = 202701
    workers = 8
    if '--time' in args:
        seconds = float(args[args.index('--time') + 1])
    if '--seed' in args:
        seed = int(args[args.index('--seed') + 1])
    if '--workers' in args:
        workers = int(args[args.index('--workers') + 1])
    solve(model_path, out_path, seconds, seed, workers)
