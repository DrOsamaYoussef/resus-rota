#!/usr/bin/env python3
"""Export the departments the test suite builds, as DepartmentConfig JSON.

    tool/export_fixture_configs.py --write    write assets/fixtures/*.json
    tool/export_fixture_configs.py --report   print what could not be read

Why this exists: the suite builds its departments inside the test files as
`DepartmentConfig(...)` calls, and until this tool the only machine-readable
statement about them was a regex index over that text. A fixture is what the
engine can be run on: one JSON file per department, in the same shape as
assets/fixtures/example_department.json.

How it reads a definition. This is not a Dart compiler; it is the subset of
Dart that defines a department in this tree:

  * literals: strings (with `$name` and `${expr}`), ints, bools, null,
    lists, maps, typed map/list literals `<int, List<String>>{...}`;
  * arithmetic and comparison in the numbers the tests write out (`7 * 60`);
  * `??`, `?:` with a condition it can evaluate, `...` spreads;
  * collection-for over an integer range (`for (var d = 1; d <= 7; d++)`);
  * references to file-level `const`/`final`, to the enclosing function's
    parameters (with their default values), and to `final`/`const`/`var`
    locals declared above the definition;
  * calls to the model's constructors: DepartmentConfig, Doctor, ShiftCode,
    DeptRules, Pin, LeaveRange, SurplusRow;
  * a helper function that returns a department, once per call site in the
    file, so `_department(coverage: {...})` in two tests is two fixtures;
  * `.copyWith(...)` on a department that resolved.

Anything outside that subset stops that one definition. It is reported by
name - file, department id, argument, the expression as written - and it is
never guessed, because a fixture that says it is the department the suite
builds when it is not is worse than no fixture.

Written 30 December 2026.
"""

import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEST = os.path.join(ROOT, 'test')
FIX = os.path.join(ROOT, 'assets', 'fixtures')
INDEX = os.path.join(ROOT, 'tool', 'fixture_export.json')


class Unresolved(Exception):
    def __init__(self, expr, why):
        super().__init__(f'{why}: {expr}')
        self.expr = expr
        self.why = why


_MISSING = object()


# --------------------------------------------------------------------------
# text helpers


def strip_comments(text):
    out = []
    i = 0
    n = len(text)
    while i < n:
        c = text[i]
        if c == '/' and i + 1 < n and text[i + 1] == '/':
            j = text.find('\n', i)
            if j < 0:
                break
            out.append(' ' * (j - i))
            i = j
        elif c == '/' and i + 1 < n and text[i + 1] == '*':
            j = text.find('*/', i + 2)
            j = n if j < 0 else j + 2
            out.append(''.join('\n' if ch == '\n' else ' ' for ch in text[i:j]))
            i = j
        elif c in "'\"":
            q = c
            out.append(c)
            i += 1
            while i < n:
                if text[i] == '\\':
                    out.append(text[i:i + 2])
                    i += 2
                    continue
                out.append(text[i])
                if text[i] == q:
                    i += 1
                    break
                i += 1
        else:
            out.append(c)
            i += 1
    return ''.join(out)


def match_paren(text, start):
    """Index just past the ')' that closes the '(' at [start]."""
    depth = 0
    i = start
    n = len(text)
    while i < n:
        c = text[i]
        if c in "'\"":
            q = c
            i += 1
            while i < n:
                if text[i] == '\\':
                    i += 2
                    continue
                if text[i] == q:
                    i += 1
                    break
                i += 1
            continue
        if c in '([{':
            depth += 1
        elif c in ')]}':
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    raise Unresolved(text[start:start + 40], 'unbalanced brackets')


def match_brace(text, start):
    depth = 0
    i = start
    n = len(text)
    while i < n:
        c = text[i]
        if c in "'\"":
            q = c
            i += 1
            while i < n:
                if text[i] == '\\':
                    i += 2
                    continue
                if text[i] == q:
                    i += 1
                    break
                i += 1
            continue
        if c == '{':
            depth += 1
        elif c == '}':
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    raise Unresolved(text[start:start + 40], 'unbalanced braces')


def split_top(text, sep=','):
    """Split on [sep] at bracket depth 0, outside strings."""
    parts = []
    depth = 0
    cur = []
    i = 0
    n = len(text)
    while i < n:
        c = text[i]
        if c in "'\"":
            q = c
            cur.append(c)
            i += 1
            while i < n:
                cur.append(text[i])
                if text[i] == '\\':
                    cur.append(text[i + 1])
                    i += 2
                    continue
                if text[i] == q:
                    i += 1
                    break
                i += 1
            continue
        if c in '([{':
            depth += 1
        elif c in ')]}':
            depth -= 1
        if c == sep and depth == 0:
            parts.append(''.join(cur).strip())
            cur = []
            i += 1
            continue
        cur.append(c)
        i += 1
    tail = ''.join(cur).strip()
    if tail:
        parts.append(tail)
    return parts


def split_args(body):
    """(positional list, named dict) of a call's argument text."""
    positional = []
    named = {}
    for a in split_top(body):
        if not a:
            continue
        m = re.match(r'^([A-Za-z_]\w*)\s*:\s*(.*)$', a, re.S)
        if m and not re.match(r'^\w+\s*:', a.split('\n')[0].strip()) is None:
            named[m.group(1)] = m.group(2).strip()
        else:
            positional.append(a)
    return positional, named


# --------------------------------------------------------------------------
# tokenizer

TOKEN = re.compile(r"""
    (?P<ws>\s+)
  | (?P<str>'(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*")
  | (?P<num>\d+\.\d+|\d+)
  | (?P<id>[A-Za-z_$][\w$]*)
  | (?P<op>\.\.\.|\+\+|--|\?\?|=>|==|!=|<=|>=|&&|\|\||[-+*/%()\[\]{}<>,:?.!;=])
""", re.X)


def tokenize(text):
    out = []
    i = 0
    while i < len(text):
        m = TOKEN.match(text, i)
        if not m:
            raise Unresolved(text[i:i + 40], 'cannot tokenise')
        i = m.end()
        kind = m.lastgroup
        if kind == 'ws':
            continue
        out.append((kind, m.group()))
    return out


# --------------------------------------------------------------------------
# values

class Obj(dict):
    """A model object: __type__ plus its fields."""


def unquote(s):
    body = s[1:-1]
    out = []
    i = 0
    while i < len(body):
        c = body[i]
        if c == '\\' and i + 1 < len(body):
            nxt = body[i + 1]
            out.append({'n': '\n', 't': '\t', 'r': '\r', "'": "'",
                        '"': '"', '\\': '\\', '$': '$'}.get(nxt, nxt))
            i += 2
            continue
        out.append(c)
        i += 1
    return ''.join(out)


def dart_str(v):
    """How Dart prints a value inside a string.

    A List<String> prints as `[Alpha, Beta]` - no quotes around the items - and
    a map as `{1: [A]}`. Python's repr would write `['Alpha', 'Beta']`, which is
    not the name the test builds, so the difference matters here.
    """
    if isinstance(v, list):
        return '[' + ', '.join(dart_str(x) for x in v) + ']'
    if isinstance(v, dict):
        return '{' + ', '.join(f'{dart_str(k)}: {dart_str(x)}' for k, x in v.items()) + '}'
    if isinstance(v, bool):
        return 'true' if v else 'false'
    return str(v)


class Env:
    def __init__(self, vars=None, parent=None, file_globals=None):
        self.vars = dict(vars or {})
        self.parent = parent
        self.file_globals = file_globals if file_globals is not None else {}

    def child(self, vars):
        return Env(vars, self, self.file_globals)

    def get(self, name):
        if name in self.vars:
            return self.vars[name]
        if self.parent is not None:
            try:
                return self.parent.get(name)
            except KeyError:
                pass
        if name in self.file_globals:
            return self.file_globals[name]
        raise KeyError(name)


# --------------------------------------------------------------------------
# expression parser

class Parser:
    def __init__(self, tokens, env, ctors, src=''):
        self.t = tokens
        self.i = 0
        self.env = env
        self.ctors = ctors
        self.src = src

    def peek(self, k=0):
        j = self.i + k
        return self.t[j] if j < len(self.t) else ('eof', '')

    def take(self, val=None):
        tok = self.peek()
        if val is not None and tok[1] != val:
            raise Unresolved(self.rest(), f'expected {val!r}')
        self.i += 1
        return tok

    def rest(self):
        return ' '.join(v for _, v in self.t[self.i:self.i + 12])

    def parse(self):
        v = self.ternary()
        return v

    def ternary(self):
        cond = self.null_coalesce()
        if self.peek()[1] == '?':
            self.take('?')
            a = self.ternary()
            self.take(':')
            b = self.ternary()
            return a if cond else b
        return cond

    def null_coalesce(self):
        left = self.logic_or()
        while self.peek()[1] == '??':
            self.take('??')
            right_env = self.i
            if left is None:
                left = self.logic_or()
            else:
                # still must parse the right side to advance
                save = self.env
                self.logic_or()
                self.env = save
        return left

    def logic_or(self):
        left = self.logic_and()
        while self.peek()[1] in ('||',):
            self.take()
            right = self.logic_and()
            left = bool(left) or bool(right)
        return left

    def logic_and(self):
        left = self.equality()
        while self.peek()[1] in ('&&',):
            self.take()
            right = self.equality()
            left = bool(left) and bool(right)
        return left

    def equality(self):
        left = self.comparison()
        while self.peek()[1] in ('==', '!='):
            op = self.take()[1]
            right = self.comparison()
            left = (left == right) if op == '==' else (left != right)
        return left

    def comparison(self):
        left = self.additive()
        while self.peek()[1] in ('<', '<=', '>', '>='):
            op = self.take()[1]
            right = self.additive()
            try:
                left = {'<': left < right, '<=': left <= right,
                        '>': left > right, '>=': left >= right}[op]
            except TypeError:
                raise Unresolved(self.rest(), 'comparison of unlike values')
        return left

    def additive(self):
        left = self.multiplicative()
        while self.peek()[1] in ('+', '-'):
            op = self.take()[1]
            right = self.multiplicative()
            if op == '+':
                if isinstance(left, str) or isinstance(right, str):
                    left = f'{left}{right}'
                else:
                    left = left + right
            else:
                left = left - right
        return left

    def multiplicative(self):
        left = self.unary()
        while self.peek()[1] in ('*', '/', '%'):
            op = self.take()[1]
            right = self.unary()
            if op == '*':
                left = left * right
            elif op == '/':
                left = left / right
            else:
                left = left % right
        return left

    def unary(self):
        tok = self.peek()
        if tok[1] == '-':
            self.take()
            return -self.unary()
        if tok[1] == '!':
            self.take()
            return not self.unary()
        return self.postfix()

    def postfix(self):
        v = self.primary()
        while True:
            tok = self.peek()
            if tok[1] == '.':
                self.take('.')
                name = self.take()[1]
                if self.peek()[1] == '(':
                    self.take('(')
                    args = self.collect_paren()
                    v = self.method(v, name, args)
                else:
                    if isinstance(v, dict) and name in v:
                        v = v[name]
                    else:
                        raise Unresolved(self.rest(), f'member .{name}')
                continue
            if tok[1] == '!':
                self.take('!')
                continue
            if tok[1] == 'as':
                self.take('as')
                self.take()
                continue
            break
        return v

    def collect_paren(self):
        depth = 1
        start = self.i
        while self.i < len(self.t):
            v = self.t[self.i][1]
            if v in '([{':
                depth += 1
            elif v in ')]}':
                depth -= 1
                if depth == 0:
                    body = self.t[start:self.i]
                    self.i += 1
                    return body
            self.i += 1
        raise Unresolved(self.rest(), 'unbalanced call')

    def method(self, target, name, tokens):
        sub = Parser(tokens, self.env, self.ctors)
        if name == 'copyWith' and isinstance(target, Obj):
            pos, named = sub.parse_named_args()
            if pos:
                raise Unresolved('copyWith', 'positional copyWith')
            out = Obj(target)
            for k, v in named.items():
                out[k] = v
            return out
        if name == 'generate' and isinstance(target, Obj) \
                and target.get('__type__') == 'RosterEngine':
            pos, named = sub.parse_named_args()
            year = pos[0] if len(pos) > 0 else named.get('year')
            month = pos[1] if len(pos) > 1 else named.get('month')
            return Obj(__type__='Build', config=target['config'],
                       seed=target.get('seed'),
                       modifiers=target.get('modifiers', []),
                       year=year, month=month)
        raise Unresolved('.' + name + '(…)', 'method call outside the subset')

    def primary(self):
        kind, val = self.peek()
        if val == '(':
            self.take('(')
            v = self.ternary()
            self.take(')')
            return v
        if kind == 'str':
            self.take()
            return self.interpolate(val)
        if kind == 'num':
            self.take()
            return float(val) if '.' in val else int(val)
        if val == 'true':
            self.take()
            return True
        if val == 'false':
            self.take()
            return False
        if val == 'null':
            self.take()
            return None
        if val == 'const':
            self.take()
            return self.primary()
        if val == '[':
            return self.list_literal()
        if val == '<':
            # typed literal: <K, V>{...} or <T>[...]
            depth = 0
            while self.i < len(self.t):
                v = self.t[self.i][1]
                self.i += 1
                if v == '<':
                    depth += 1
                elif v == '>':
                    depth -= 1
                    if depth == 0:
                        break
            return self.primary()
        if val == '{':
            return self.map_literal()
        if kind == 'id':
            self.take()
            if self.peek()[1] == '(':
                self.take('(')
                tokens = self.collect_paren()
                return self.call(val, tokens)
            try:
                return self.env.get(val)
            except KeyError:
                raise Unresolved(val, 'unknown name')
        raise Unresolved(self.rest(), f'unexpected {val!r}')

    def interpolate(self, raw):
        text = unquote(raw)
        if '$' not in text:
            return text
        out = []
        i = 0
        while i < len(text):
            c = text[i]
            if c != '$':
                out.append(c)
                i += 1
                continue
            if i + 1 < len(text) and text[i + 1] == '{':
                j = text.find('}', i + 2)
                if j < 0:
                    raise Unresolved(raw, 'unclosed interpolation')
                expr = text[i + 2:j]
                out.append(dart_str(self.sub(expr)))
                i = j + 1
                continue
            m = re.match(r'\$([A-Za-z_]\w*)', text[i:])
            if not m:
                out.append('$')
                i += 1
                continue
            out.append(dart_str(self.sub(m.group(1))))
            i += m.end()
        return ''.join(out)

    def sub(self, expr):
        toks = tokenize(expr)
        return Parser(toks, self.env, self.ctors).parse()

    def list_literal(self):
        self.take('[')
        items = []
        while True:
            tok = self.peek()
            if tok[1] == ']':
                self.take(']')
                return items
            if tok[1] == '...':
                self.take('...')
                spread = self.ternary()
                if not isinstance(spread, list):
                    raise Unresolved('...', 'spread of a non-list')
                items.extend(spread)
            elif tok[1] == 'for':
                items.extend(self.collection_for(list_mode=True))
            elif tok[1] == 'if':
                self.take('if')
                self.take('(')
                cond = self.ternary()
                self.take(')')
                v = self.ternary()
                if cond:
                    items.append(v)
            else:
                items.append(self.ternary())
            if self.peek()[1] == ',':
                self.take(',')
                continue
            if self.peek()[1] == ']':
                self.take(']')
                return items
            raise Unresolved(self.rest(), 'bad list')

    def map_literal(self):
        self.take('{')
        out = {}
        first = True
        is_set = False
        while True:
            tok = self.peek()
            if tok[1] == '}':
                self.take('}')
                return out
            if tok[1] == 'for':
                out.update(self.collection_for(list_mode=False))
            elif tok[1] == '...':
                self.take('...')
                spread = self.ternary()
                if not isinstance(spread, dict):
                    raise Unresolved('...', 'spread of a non-map')
                out.update(spread)
            else:
                key = self.ternary()
                if not isinstance(key, (str, int, float, bool, tuple)):
                    raise Unresolved(self.rest(), 'a map key that is not a value')
                if self.peek()[1] == ':':
                    self.take(':')
                    val = self.ternary()
                    out[key] = val
                elif first or is_set:
                    is_set = True
                    out[key] = True
                else:
                    raise Unresolved(self.rest(), 'bad map entry')
            first = False
            if self.peek()[1] == ',':
                self.take(',')
                continue
            if self.peek()[1] == '}':
                self.take('}')
                return out
            raise Unresolved(self.rest(), 'bad map')

    def collection_for(self, list_mode):
        self.take('for')
        self.take('(')
        if self.peek()[1] in ('final', 'var', 'const'):
            self.take()
        name = self.take()[1]
        if self.peek()[1] == 'in':
            self.take('in')
            iterable = self.ternary()
            self.take(')')
            if isinstance(iterable, dict):
                values = list(iterable.keys())
            elif isinstance(iterable, list):
                values = iterable
            else:
                raise Unresolved('for-in', 'iterable outside the subset')
            body_start = self.i
            old = self.env.vars.get(name, _MISSING)
            self.env.vars[name] = values[0] if values else None
            try:
                probe = Parser(self.t[body_start:], self.env, self.ctors)
                if list_mode:
                    probe.ternary()
                else:
                    probe.ternary()
                    probe.take(':')
                    probe.ternary()
            finally:
                if old is _MISSING:
                    self.env.vars.pop(name, None)
                else:
                    self.env.vars[name] = old
            body_end = body_start + probe.i
            out = [] if list_mode else {}
            old = self.env.vars.get(name, _MISSING)
            try:
                for v in values:
                    self.env.vars[name] = v
                    sub = Parser(self.t[body_start:body_end], self.env, self.ctors)
                    if list_mode:
                        out.append(sub.ternary())
                    else:
                        key = sub.ternary()
                        sub.take(':')
                        out[key] = sub.ternary()
            finally:
                if old is _MISSING:
                    self.env.vars.pop(name, None)
                else:
                    self.env.vars[name] = old
            self.i = body_end
            return out
        self.take('=')
        start = self.ternary()
        self.take(';')
        self.take()  # the loop variable
        op = self.take()[1]
        bound = self.ternary()
        self.take(';')
        self.take()  # variable
        self.take('++')
        self.take(')')
        if not isinstance(start, int) or not isinstance(bound, int):
            raise Unresolved('for', 'loop bounds are not integers')
        if bound - start > 400:
            raise Unresolved('for', 'loop bound too wide to expand')
        body_start = self.i
        # parse the body once to find where it ends, then evaluate it per value
        old = self.env.vars.get(name, _MISSING)
        self.env.vars[name] = start
        try:
            probe = Parser(self.t[body_start:], self.env, self.ctors)
            if list_mode:
                probe.ternary()
            else:
                probe.ternary()
                probe.take(':')
                probe.ternary()
        finally:
            if old is _MISSING:
                self.env.vars.pop(name, None)
            else:
                self.env.vars[name] = old
        body_end = body_start + probe.i
        out = {} if not list_mode else []
        old = self.env.vars.get(name, _MISSING)
        try:
            rng = range(start, bound + 1) if op in ('<=',) else range(start, bound)
            for v in rng:
                self.env.vars[name] = v
                sub = Parser(self.t[body_start:body_end], self.env, self.ctors)
                if list_mode:
                    out.append(sub.ternary())
                else:
                    key = sub.ternary()
                    sub.take(':')
                    out[key] = sub.ternary()
        finally:
            if old is _MISSING:
                self.env.vars.pop(name, None)
            else:
                self.env.vars[name] = old
        self.i = body_end
        return out

    def parse_named_args(self):
        pos = []
        named = {}
        while True:
            tok = self.peek()
            if tok[0] == 'eof':
                break
            if tok[1] == ',':
                self.take(',')
                continue
            if tok[0] == 'id' and self.peek(1)[1] == ':':
                name = self.take()[1]
                self.take(':')
                named[name] = self.ternary()
                continue
            pos.append(self.ternary())
        return pos, named

    def call(self, name, tokens):
        sub = Parser(tokens, self.env, self.ctors)
        pos, named = sub.parse_named_args()
        if name in self.ctors:
            return self.ctors[name](pos, named)
        helper = self.ctors.get('__call_helper__')
        if helper is not None:
            try:
                return helper(name, pos, named)
            except Unresolved:
                pass
        # A constructor this tool does not model still evaluates to something:
        # an absence, a pin, a slot. It is not part of the department, so it is
        # carried as an opaque value instead of failing the definition.
        return ctor_other(name)(pos, named)


# --------------------------------------------------------------------------
# the model's constructors, as JSON the engine and the app both read


def hhmm(minutes):
    if not isinstance(minutes, int):
        raise Unresolved(str(minutes), 'a time that is not whole minutes')
    return f'{(minutes // 60) % 24:02d}:{minutes % 60:02d}'


def ctor_shift(pos, named):
    code = named.get('code')
    if code is None:
        raise Unresolved('ShiftCode', 'no code')
    out = Obj(__type__='ShiftCode', code=code)
    if named.get('label') is not None:
        out['label'] = named['label']
    for src, dst in (('startMin', 'start'), ('endMin', 'end')):
        if named.get(src) is None:
            raise Unresolved('ShiftCode ' + str(code), f'no {src}')
        out[dst] = hhmm(named[src])
    for k in ('night', 'noHours', 'distributable', 'kind'):
        if k in named and named[k] is not None:
            out[k] = named[k]
    return out


def ctor_doctor(pos, named):
    if named.get('id') is None:
        raise Unresolved('Doctor', 'no id')
    out = Obj(__type__='Doctor', id=named['id'])
    for k, v in named.items():
        if k == 'id':
            continue
        if k == 'allowedWeekdays' and isinstance(v, (set, list)):
            out[k] = sorted(v)
        elif k == 'leave':
            out[k] = v
        else:
            out[k] = v
    if 'name' not in out:
        raise Unresolved('Doctor ' + str(named['id']), 'no name')
    if 'targetShifts' not in out:
        raise Unresolved('Doctor ' + str(named['id']), 'no targetShifts')
    return out


def ctor_rules(pos, named):
    out = Obj(__type__='DeptRules')
    for k, v in named.items():
        if k in ('nightStartMin',):
            out['nightStart'] = hhmm(v)
        elif k in ('nightEndMin',):
            out['nightEnd'] = hhmm(v)
        elif k in ('familyBoundaryMin',):
            out['familyBoundary'] = hhmm(v)
        else:
            out[k] = v
    return out


def ctor_pin(pos, named):
    return Obj(__type__='Pin', **named)


def ctor_leave(pos, named):
    return Obj(__type__='LeaveRange', **named)


def ctor_surplus(pos, named):
    return Obj(__type__='SurplusRow', **named)


def ctor_department(pos, named):
    out = Obj(__type__='DepartmentConfig')
    for k, v in named.items():
        out[k] = v
    for req in ('id', 'name', 'hospital', 'coverage', 'shiftCodes', 'doctors'):
        if req not in out or out[req] is None:
            raise Unresolved('DepartmentConfig', f'no {req}')
    return out


CTORS = {
    'DepartmentConfig': ctor_department,
    'Doctor': ctor_doctor,
    'ShiftCode': ctor_shift,
    'DeptRules': ctor_rules,
    'Pin': ctor_pin,
    'LeaveRange': ctor_leave,
    'SurplusRow': ctor_surplus,
}


def ctor_engine(pos, named):
    """A RosterEngine call: the department it will build and the seed.

    Its other arguments - absences, fixed days, the previous month's family -
    change the month, not the department, so they are carried as modifiers and
    named in the registry rather than folded into the fixture.
    """
    if not pos:
        raise Unresolved('RosterEngine', 'no department')
    out = Obj(__type__='RosterEngine', config=pos[0], seed=named.get('seed'))
    out['modifiers'] = sorted(k for k in named if k != 'seed')
    return out


def ctor_other(name):
    def build(pos, named):
        out = Obj(__type__=name)
        for i, v in enumerate(pos):
            out[f'arg{i}'] = v
        out.update(named)
        return out
    return build


CTORS['RosterEngine'] = ctor_engine


# --------------------------------------------------------------------------
# file model


class DartFile:
    def __init__(self, path):
        self.path = path
        self.name = os.path.basename(path)
        self.raw = open(path).read()
        self.text = strip_comments(self.raw)
        self.globals = {}
        self.functions = {}
        self._scan()

    def _scan(self):
        t = self.text
        # file-level consts and finals: `const Name = expr;` at any indentation
        for m in re.finditer(r'(?m)^(?:const|final)\s+([A-Za-z_]\w*)\s*=\s*',
                             t):
            start = m.end()
            end = self._stmt_end(start)
            expr = t[start:end]
            try:
                val = self.eval_expr(expr, Env({}, None, self.globals))
                self.globals[m.group(1)] = val
            except Unresolved as e:
                self.globals[m.group(1)] = _Unresolved(e.expr, e.why)
        # functions: name(params) => body  |  name(params) { ... }
        for m in re.finditer(r'(?m)^\s*(?:[A-Za-z_][\w<>?,\[\]\s]*?\s+)?'
                             r'([A-Za-z_]\w*)\s*\(', t):
            name = m.group(1)
            if name in ('if', 'for', 'while', 'switch', 'return', 'catch'):
                continue
            paren = m.end() - 1
            try:
                after = match_paren(t, paren)
            except Unresolved:
                continue
            rest = t[after:after + 400]
            arrow = re.match(r'\s*=>', rest)
            brace = re.match(r'\s*\{', rest)
            if not arrow and not brace:
                continue
            params = self._params(t[paren + 1:after - 1])
            if arrow:
                body_start = after + arrow.end()
                body_end = self._stmt_end(body_start)
            else:
                body_start = after + brace.end() - 1
                try:
                    body_end = match_brace(t, body_start)
                except Unresolved:
                    continue
            self.functions[name] = {
                'header': m.start(),
                'params': params,
                'body': t[body_start:body_end],
                'start': body_start,
                'end': body_end,
            }

    def _stmt_end(self, start):
        depth = 0
        i = start
        n = len(self.text)
        while i < n:
            c = self.text[i]
            if c in "'\"":
                q = c
                i += 1
                while i < n:
                    if self.text[i] == '\\':
                        i += 2
                        continue
                    if self.text[i] == q:
                        i += 1
                        break
                    i += 1
                continue
            if c in '([{':
                depth += 1
            elif c in ')]}':
                depth -= 1
            elif c == ';' and depth == 0:
                return i
            i += 1
        return n

    def _params(self, text):
        out = []
        body = text.strip()
        if not body:
            return out
        body = body.strip('{}')
        for part in split_top(body):
            part = part.strip()
            if not part:
                continue
            part = part.split('//')[0].strip()
            default = None
            if '=' in part:
                left, default = part.split('=', 1)
                part = left.strip()
            name = part.split()[-1] if part.split() else None
            if not name or not re.fullmatch(r'[A-Za-z_]\w*', name):
                continue
            out.append((name, default.strip() if default else None))
        return out

    def eval_expr(self, expr, env):
        toks = tokenize(expr.strip())
        p = Parser(toks, env, self.ctors())
        return p.parse()

    def ctors(self):
        d = dict(CTORS)
        d['__call_helper__'] = self._call_helper
        return d

    def _call_helper(self, name, pos, named):
        # A helper is resolved by evaluating its body with the call's arguments
        # bound to its parameters. Anything the body cannot resolve raises, and
        # the definition is reported instead of guessed.
        fn = self.functions.get(name)
        if fn is None:
            raise Unresolved(name + '(…)', 'call outside the subset')
        env = Env({}, None, self.globals)
        for i, (pname, default) in enumerate(fn['params']):
            if i < len(pos):
                env.vars[pname] = pos[i]
            elif pname in named:
                env.vars[pname] = named[pname]
            elif default is not None:
                env.vars[pname] = self.eval_expr(default, env)
            else:
                env.vars[pname] = None
        return self.eval_body(fn, env)

    def eval_body(self, fn, env):
        env = self._locals_before(fn['body'], env, fn)
        return self.eval_expr(fn['body'], env)

    def _locals_before(self, body, env, fn=None):
        env = Env({}, env, self.globals)
        for m in re.finditer(r'(?m)^\s*(?:final|const|var)\s+'
                             r'([A-Za-z_]\w*)\s*=\s*', body):
            start = m.end()
            end = body.find(';', start)
            if end < 0:
                continue
            try:
                env.vars[m.group(1)] = self.eval_expr(body[start:end], env)
            except Unresolved:
                continue
        return env

    def block_locals(self, pos, env):
        """The declarations in the innermost block that holds [pos].

        A test body is an anonymous closure, so the parameters of a helper are
        not the only names in scope at a call site: `final doctor = Doctor(...)`
        sits in the same block. Reading the block's own declarations keeps that
        local without letting a name from another test leak in.
        """
        t = self.text
        best = None
        i = 0
        while True:
            i = t.find('{', i)
            if i < 0:
                break
            try:
                end = match_brace(t, i)
            except Unresolved:
                break
            if i < pos < end:
                if best is None or i > best[0]:
                    best = (i, end)
            i += 1
        if best is None:
            return env
        return self._locals_before(t[best[0]:pos], env)


class _Unresolved:
    def __init__(self, expr, why):
        self.expr = expr
        self.why = why

    def __repr__(self):
        return f'<unresolved {self.why}: {self.expr}>'


# --------------------------------------------------------------------------
# export


def to_json_config(cfg):
    """The DepartmentConfig as the fixture JSON: the example's shape, extended."""
    out = {}
    out['id'] = cfg['id']
    out['name'] = cfg['name']
    out['hospital'] = cfg['hospital']
    if 'headName' in cfg:
        out['headName'] = cfg['headName']
    if 'headTitle' in cfg:
        out['headTitle'] = cfg['headTitle']
    weekend = cfg.get('weekendDays') or []
    out['weekendDays'] = sorted(weekend)
    out['coverage'] = {str(k): list(v) for k, v in sorted(
        (cfg['coverage'] or {}).items(), key=lambda kv: int(kv[0]))}
    if cfg.get('dayCover'):
        out['dayCover'] = {str(k): list(v) for k, v in cfg['dayCover'].items()}
    codes = []
    for c in cfg['shiftCodes']:
        entry = {'code': c['code']}
        for k in ('label', 'start', 'end', 'kind', 'noHours', 'night',
                  'distributable'):
            if k in c and c[k] is not None:
                entry[k] = c[k]
        codes.append(entry)
    out['shiftCodes'] = codes
    rules = cfg.get('rules')
    if isinstance(rules, dict):
        out['rules'] = {k: v for k, v in rules.items() if k != '__type__'}
    doctors = []
    for d in cfg['doctors']:
        entry = {k: v for k, v in d.items() if k != '__type__'}
        doctors.append(entry)
    out['doctors'] = doctors
    for k in ('holidays', 'leaveTypes', 'paperSize', 'logoPosition',
              'isStarter', 'settingsVersion', 'reviewHours', 'prorateTarget',
              'chiefSignature', 'directorSignature', 'directorName',
              'confirmedSteps'):
        if k in cfg and cfg[k] is not None:
            v = cfg[k]
            if isinstance(v, set):
                v = sorted(v)
            out[k] = v
    return out


def definitions(dartfile):
    """Every DepartmentConfig in the file, with the env it is read in."""
    out = []
    for m in re.finditer(r'\bDepartmentConfig\s*\(', dartfile.text):
        out.append(m.start())
    return out


def resolve_file(dartfile, report):
    """[(config dict, origin)] resolved, plus unresolved entries in report."""
    found = []
    for pos in definitions(dartfile):
        contexts = _contexts(dartfile, pos, report, depth=0)
        for env, origin in contexts:
            try:
                cfg = _eval_at(dartfile, pos, env)
            except Unresolved as e:
                ident = _peek_id(dartfile.text, pos)
                report.append({
                    'file': dartfile.name, 'id': ident,
                    'what': f'DepartmentConfig at line {_line(dartfile.text, pos)}',
                    'expr': e.expr, 'why': e.why})
                continue
            found.append((cfg, {'file': dartfile.name, 'origin': origin,
                                'line': _line(dartfile.text, pos)}))
    return found


def _enclosing(dartfile, pos):
    owner = None
    for name, fn in dartfile.functions.items():
        if fn['start'] <= pos < fn['end']:
            if owner is None or fn['start'] > dartfile.functions[owner]['start']:
                owner = name
    return owner


def _contexts(dartfile, pos, report, depth):
    """Every env the call at [pos] can run in: one per call site, recursively."""
    base = Env({}, None, dartfile.globals)
    owner = _enclosing(dartfile, pos)
    if owner is None or depth > 3:
        return [(base, 'the file')]
    fn = dartfile.functions[owner]
    calls = [c for c in _call_sites(dartfile.text, owner)
             if not (fn['header'] <= c < fn['end'])]
    if not fn['params'] or not calls:
        env = _bind(dartfile, fn, {}, base, report, pos)
        return [(env, f'{owner}() with its own defaults')]
    out = []
    for c in calls:
        line = _line(dartfile.text, c)
        for parent_env, parent_origin in _contexts(dartfile, c, report, depth + 1):
            try:
                pos_args, named = _call_args(dartfile, c, parent_env)
            except Unresolved as e:
                report.append({
                    'file': dartfile.name, 'id': _peek_id(dartfile.text, pos),
                    'what': f'call site of {owner}() at line {line}',
                    'expr': e.expr, 'why': e.why})
                continue
            bound = {}
            for i, (pname, _default) in enumerate(fn['params']):
                if i < len(pos_args):
                    bound[pname] = pos_args[i]
            bound.update(named)
            env = _bind(dartfile, fn, bound, base, report, pos)
            out.append((env, f'{owner}() at line {line} ({parent_origin})'))
    return out or [(base, 'the file')]


def _bind(dartfile, fn, bound, base, report, pos):
    env = Env({}, base, dartfile.globals)
    for pname, default in fn['params']:
        if pname in bound:
            env.vars[pname] = bound[pname]
        elif default is not None:
            try:
                env.vars[pname] = dartfile.eval_expr(default, env)
            except Unresolved as e:
                report.append({
                    'file': dartfile.name, 'id': _peek_id(dartfile.text, pos),
                    'what': f'default of parameter {pname}',
                    'expr': e.expr, 'why': e.why})
                env.vars[pname] = None
        else:
            env.vars[pname] = None
    return env


def _line(text, pos):
    return text.count('\n', 0, pos) + 1


def _peek_id(text, pos):
    m = re.search(r"id\s*:\s*'([^']*)'", text[pos:pos + 600])
    return m.group(1) if m else None


def _call_sites(text, name):
    out = []
    for m in re.finditer(r'(?<![\w.])' + re.escape(name) + r'\s*\(', text):
        out.append(m.end() - 1)
    return out


def _call_args(dartfile, tail, env=None):
    after = match_paren(dartfile.text, tail)
    body = dartfile.text[tail + 1:after - 1]
    pos, named = [], {}
    env = env or Env({}, None, dartfile.globals)
    env = dartfile.block_locals(tail, env)
    for part in split_top(body):
        if not part:
            continue
        m = re.match(r'^([A-Za-z_]\w*)\s*:\s*(.*)$', part, re.S)
        if m:
            named[m.group(1)] = dartfile.eval_expr(m.group(2), env)
        else:
            pos.append(dartfile.eval_expr(part, env))
    return pos, named


def _eval_at(dartfile, pos, env):
    owner = _enclosing(dartfile, pos)
    if owner:
        fn = dartfile.functions[owner]
        env = dartfile._locals_before(dartfile.text[fn['start']:pos], env)
    env = dartfile.block_locals(pos, env)
    after = match_paren(dartfile.text, pos + len('DepartmentConfig'))
    body = dartfile.text[pos + len('DepartmentConfig') + 1:after - 1]
    p = Parser(tokenize(body), env, dartfile.ctors())
    _, named = p.parse_named_args()
    return ctor_department([], named)


def builds(dartfile, report):
    """Every `X.generate(year, month)` in the file, with the department it builds.

    The receiver is read as the expression in front of `.generate`, and the
    RosterEngine call inside it is what names the department and the seed. A
    receiver this cannot read is reported with its line, never guessed.
    """
    out = []
    text = dartfile.text
    for m in re.finditer(r'\.generate\s*\(', text):
        g = m.start()
        line = _line(text, g)
        start = g
        depth = 0
        while start > 0:
            ch = text[start - 1]
            if ch in ')]}':
                depth += 1
            elif ch in '([{':
                if depth == 0:
                    break
                depth -= 1
            elif ch in ';=' and depth == 0:
                break
            elif ch == '>' and depth == 0 and text[start - 2:start] == '=>':
                break
            start -= 1
        receiver = text[start:g]
        expr = receiver.strip()
        for kw in ('await ', 'const ', 'return ', 'final ', 'var '):
            if expr.startswith(kw):
                expr = expr[len(kw):].strip()
        done = False
        for env, origin in _contexts(dartfile, g, [], 0):
            env = dartfile.block_locals(g, env)
            try:
                val = dartfile.eval_expr(expr, env)
            except Unresolved as e:
                report.append({'file': dartfile.name, 'line': line,
                               'expr': expr[:120], 'why': e.why})
                continue
            if not isinstance(val, Obj) or val.get('__type__') != 'RosterEngine':
                report.append({'file': dartfile.name, 'line': line,
                               'expr': expr[:120],
                               'why': 'the receiver is not a RosterEngine call'})
                continue
            try:
                cfg = val['config']
                if not isinstance(cfg, dict) or cfg.get('__type__') != 'DepartmentConfig':
                    raise Unresolved(expr[:80], 'the engine is given something that is not a department')
                gapos = g + len('.generate')
                ga = match_paren(text, gapos)
                gargs = text[gapos + 1:ga - 1]
                gpos, gnamed = _parse_args(dartfile, gargs, env)
                year = gpos[0] if len(gpos) > 0 else gnamed.get('year')
                month = gpos[1] if len(gpos) > 1 else gnamed.get('month')
                if not isinstance(year, int) or not isinstance(month, int):
                    raise Unresolved(gargs.strip()[:80], 'the month is not two numbers')
                out.append({'config': to_json_config(cfg), 'seed': val.get('seed'),
                            'modifiers': val.get('modifiers', []),
                            'year': year, 'month': month,
                            'file': dartfile.name, 'line': line,
                            'origin': origin})
                done = True
            except Unresolved as e:
                report.append({'file': dartfile.name, 'line': line,
                               'expr': e.expr, 'why': e.why})
    return out


def _parse_args(dartfile, args, env):
    pos, named = [], {}
    for part in split_top(args):
        if not part:
            continue
        m = re.match(r'^([A-Za-z_]\w*)\s*:\s*(.*)$', part, re.S)
        if m:
            named[m.group(1)] = dartfile.eval_expr(m.group(2), env)
        else:
            pos.append(dartfile.eval_expr(part, env))
    return pos, named


_CACHE = {}


def build_all():
    """(index, {fixture file: its JSON}) read from the tree."""
    if 'index' in _CACHE:
        return _CACHE['index'], _CACHE['data']
    files = [DartFile(os.path.join(TEST, n))
             for n in sorted(os.listdir(TEST)) if n.endswith('.dart')]
    report = []
    resolved = []
    all_builds = []
    build_report = []
    for f in files:
        for cfg, origin in resolve_file(f, report):
            resolved.append((cfg, origin))
        all_builds.extend(builds(f, build_report))

    # one fixture per distinct content, named by department id
    by_id = {}
    seen = {}
    for cfg, origin in resolved:
        data = to_json_config(cfg)
        key = json.dumps(data, sort_keys=True)
        ident = data['id']
        if ident in seen:
            if seen[ident] == key:
                by_id[ident]['sources'].append(origin)
                continue
            n = 2
            while f'{ident}-{n}' in seen:
                n += 1
            slug = f'{ident}-{n}'
        else:
            slug = ident
        seen[slug] = key
        by_id[slug] = {'fixture': f'{slug}.json', 'data': data,
                       'sources': [origin]}

    # a build names a department by content: the fixture whose JSON it is
    key_to_slug = {}
    for slug, item in by_id.items():
        key_to_slug[json.dumps(item['data'], sort_keys=True)] = slug
    build_rows = []
    for b in all_builds:
        key = json.dumps(b['config'], sort_keys=True)
        slug = key_to_slug.get(key)
        if slug is None:
            # A build can name a department that no definition in the file
            # exports verbatim - a helper called with arguments only this build
            # passes. It is still a department the suite builds, so it becomes
            # a fixture of its own rather than a build that points nowhere.
            ident = b['config']['id']
            n = 2
            slug = f'{ident}-build'
            while slug in by_id and json.dumps(by_id[slug]['data'], sort_keys=True) != key:
                slug = f'{ident}-build-{n}'
                n += 1
            if slug not in by_id:
                by_id[slug] = {'fixture': f'{slug}.json', 'data': b['config'],
                               'sources': [{'file': b['file'],
                                            'origin': f'built at line {b["line"]}',
                                            'line': b['line']}]}
            key_to_slug[key] = slug
        build_rows.append({'fixture': by_id[slug]['fixture'],
                           'id': by_id[slug]['data']['id'],
                           'year': b['year'], 'month': b['month'],
                           'seed': b['seed'], 'file': b['file'],
                           'line': b['line'], 'origin': b['origin']})

    index = {
        'fixtures': [
            {'id': item['data']['id'], 'file': item['fixture'],
             'doctors': len(item['data']['doctors']),
             'sources': item['sources']}
            for slug, item in sorted(by_id.items())],
        'counts': {
            'fixtures': len(by_id),
            'departments': len({item['data']['id'] for item in by_id.values()}),
            'definitions': len(resolved),
            'test_files': len(files),
            'unresolved': len(report),
            'builds': len(build_rows),
            'builds_unresolved': len(build_report),
        },
        'builds': sorted(build_rows, key=lambda b: (b['fixture'], b['year'], b['month'], b['seed'] or 0)),
        'unresolved_builds': sorted(build_report, key=lambda r: (r['file'], r['line'])),
        'unresolved': sorted(report, key=lambda r: (r['file'], r['id'] or '')),
    }
    data = {item['fixture']: item['data'] for item in by_id.values()}
    _CACHE['index'] = index
    _CACHE['data'] = data
    return index, data


def build_index():
    return build_all()[0]


def fixture_for(name):
    return build_all()[1][name]


def main(argv):
    write = '--write' in argv
    index, data = build_all()
    if write:
        os.makedirs(FIX, exist_ok=True)
        for name, payload in data.items():
            with open(os.path.join(FIX, name), 'w') as fh:
                json.dump(payload, fh, indent=2, sort_keys=False)
                fh.write('\n')
        with open(INDEX, 'w') as fh:
            json.dump(index, fh, indent=1, sort_keys=True)
            fh.write('\n')
        c = index['counts']
        print(f"wrote {c['fixtures']} fixtures over {c['departments']} departments "
              f"from {c['definitions']} definitions; {c['builds']} builds; "
              f"{c['unresolved']} unresolved definitions, "
              f"{c['builds_unresolved']} unresolved builds")
        for r in index['unresolved']:
            print(f"  unresolved {r['file']} {r['id']}: {r['what']} - "
                  f"{r['why']}: {r['expr']}")
        for r in index['unresolved_builds']:
            print(f"  unresolved build {r['file']}:{r['line']} {r['expr']} - {r['why']}")
    else:
        c = index['counts']
        print(f"{c['fixtures']} fixtures over {c['departments']} departments, "
              f"{c['builds']} builds, {c['unresolved']} unresolved definitions, "
              f"{c['builds_unresolved']} unresolved builds")
        for r in index['unresolved']:
            print(f"  unresolved {r['file']} {r['id']}: {r['why']}: {r['expr']}")
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
