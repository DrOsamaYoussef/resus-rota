#!/usr/bin/env python3
"""Record the engine's model as data instead of building it.

The device needs the same model the server builds, and main's rule is one engine,
not a port. The engine expresses everything through a small surface - 18 int
vars, 8 bool vars, 43 `m.Add(...)` linear constraints and one `Minimize` - so the
model can be *recorded* here and *replayed* by a small JS builder against the
CP-SAT already compiled to WebAssembly in the app. This file proves the recording
half: it swaps `cp_model` for a recorder, runs the engine on a department, and
prints what the model is made of.

    PYTHONPATH=/workspace/pylibs:/workspace/fixes python3 record_model.py dept.json 2027 1
"""
import json
import sys


class LinExpr:
    """A linear expression: coefficients over variable indices, plus a constant."""

    __slots__ = ('terms', 'const')

    def __init__(self, terms=None, const=0):
        self.terms = dict(terms or {})
        self.const = const

    def _coerce(self, other):
        if isinstance(other, LinExpr):
            return other
        if isinstance(other, Var):
            return LinExpr({other.index: 1})
        if isinstance(other, int):
            return LinExpr({}, other)
        raise TypeError(f'cannot use {type(other).__name__} in a linear expression')

    def __add__(self, other):
        o = self._coerce(other)
        terms = dict(self.terms)
        for k, v in o.terms.items():
            terms[k] = terms.get(k, 0) + v
        return LinExpr(terms, self.const + o.const)

    __radd__ = __add__

    def __sub__(self, other):
        return self + (self._coerce(other) * -1)

    def __rsub__(self, other):
        return self._coerce(other) + (self * -1)

    def __mul__(self, k):
        if not isinstance(k, int):
            raise TypeError('only integer scaling of a linear expression is recorded')
        return LinExpr({i: c * k for i, c in self.terms.items()}, self.const * k)

    __rmul__ = __mul__

    def __neg__(self):
        return self * -1

    def __ge__(self, other):
        return Constraint(self - self._coerce(other), '>=')

    def __le__(self, other):
        return Constraint(self - self._coerce(other), '<=')

    def __eq__(self, other):
        return Constraint(self - self._coerce(other), '==')

    def __hash__(self):
        return id(self)


class Constraint:
    __slots__ = ('expr', 'op')

    def __init__(self, expr, op):
        self.expr, self.op = expr, op


class Var(LinExpr):
    __slots__ = ('index', 'name', 'lb', 'ub', 'is_bool')

    def __init__(self, index, name, lb, ub, is_bool):
        super().__init__({index: 1})
        self.index, self.name, self.lb, self.ub, self.is_bool = index, name, lb, ub, is_bool


class ModelRecorded(Exception):
    pass


RECORDED = []


class CpModel:
    def __init__(self):
        RECORDED.append(self)
        self.vars = []
        self.constraints = []
        self.objective = None

    def NewIntVar(self, lb, ub, name):
        v = Var(len(self.vars), name, int(lb), int(ub), False)
        self.vars.append(v)
        return v

    def NewBoolVar(self, name):
        v = Var(len(self.vars), name, 0, 1, True)
        self.vars.append(v)
        return v

    def Add(self, constraint):
        if not isinstance(constraint, Constraint):
            raise TypeError(f'm.Add got {type(constraint).__name__}, not a comparison')
        self.constraints.append(constraint)

    def Minimize(self, expr):
        self.objective = ('min', expr if isinstance(expr, LinExpr) else LinExpr({}, expr))

    def Maximize(self, expr):
        self.objective = ('max', expr if isinstance(expr, LinExpr) else LinExpr({}, expr))


class _Params:
    def __setattr__(self, name, value):
        pass


class CpSolver:
    def __init__(self):
        self.model = None
        self.parameters = _Params()

    def Solve(self, model, *a, **k):
        self.model = model
        raise ModelRecorded()

    def Value(self, var):
        return 0

    def StatusName(self, status):
        return 'RECORDED'

    def ObjectiveValue(self):
        return 0


class Shim:
    CpModel = CpModel
    CpSolver = CpSolver
    OPTIMAL = 'OPTIMAL'
    FEASIBLE = 'FEASIBLE'
    INFEASIBLE = 'INFEASIBLE'


def main():
    path, year, month = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
    sys.path.insert(0, '/workspace/fixes')
    import cpsat_engine as engine
    engine.cp_model = Shim
    config = json.load(open(path))
    if 'config' in config and 'shiftCodes' not in config:
        config = config['config']
    model = None
    try:
        engine.solve(config, year, month, time_limit=5)
    except ModelRecorded:
        pass
    import os
    emit = None
    if '--emit' in sys.argv:
        emit = sys.argv[sys.argv.index('--emit') + 1]
    if not RECORDED:
        print('nothing recorded: the engine never asked cp_model for a model')
        return
    model = RECORDED[-1]
    obj = model.objective
    terms = len(obj[1].terms) if obj else 0
    print(json.dumps({
        'engine_file_sha': __import__('hashlib').sha256(
            open(engine.__file__, 'rb').read()).hexdigest()[:12],
        'year': year, 'month': month,
        'variables': len(model.vars),
        'bool_vars': sum(1 for v in model.vars if v.is_bool),
        'constraints': len(model.constraints),
        'objective': obj[0] if obj else None,
        'objective_terms': terms,
        'sense_counts': {op: sum(1 for c in model.constraints if c.op == op)
                         for op in ('>=', '<=', '==')},
    }, indent=1))
    if emit:
        spec = {
            'engine_file_sha': __import__('hashlib').sha256(
                open(engine.__file__, 'rb').read()).hexdigest(),
            'year': year, 'month': month,
            'variables': [{'name': v.name, 'lb': v.lb, 'ub': v.ub,
                           'is_bool': v.is_bool} for v in model.vars],
            'constraints': [{'op': c.op, 'const': c.expr.const,
                             'terms': sorted(c.expr.terms.items())}
                            for c in model.constraints],
            'objective': None if not obj else {
                'sense': obj[0], 'const': obj[1].const,
                'terms': sorted(obj[1].terms.items())},
        }
        with open(emit, 'w') as handle:
            json.dump(spec, handle)
        print('spec written to', emit, len(spec['constraints']), 'constraints')


if __name__ == '__main__':
    main()
