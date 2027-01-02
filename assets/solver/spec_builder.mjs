// Replay a recorded engine model onto the CP-SAT that is compiled to WASM.
// Building a model needs no wasm runtime; solving does. So this proves the
// transcription without the solver: the counts must equal the Python side's.
import fs from 'node:fs';
import path from 'node:path';
const { CpModel, LinearExpr } = await import(path.join(import.meta.dirname, 'vendor/cp-sat-wasm/browser/cp-sat.js'));
const specPath = process.argv[2] || path.join(import.meta.dirname, '_spec_check.json');
const spec = JSON.parse(fs.readFileSync(specPath, 'utf8'));
const m = new CpModel();
const vars = spec.variables.map((v) => v.is_bool
  ? m.newBoolVar(v.name) : m.newIntVar(v.lb, v.ub, v.name));
const expr = (terms, constTerm) => {
  const parts = terms.map(([i, c]) => LinearExpr.term(vars[i], c));
  let e = parts.length ? LinearExpr.sum(parts) : LinearExpr.affine(vars[0], 0, 0);
  if (constTerm) e = e.plus(LinearExpr.affine(vars[0], 0, constTerm));
  return e;
};
for (const c of spec.constraints) {
  const e = expr(c.terms, 0);
  const target = -c.const;
  if (c.op === '==') m.add(e.eq(target));
  else if (c.op === '>=') m.add(e.ge(target));
  else m.add(e.le(target));
}
if (spec.objective) {
  const e = expr(spec.objective.terms, 0);
  m.minimize(e);
}
const proto = (typeof m.modelProto === 'function') ? m.modelProto()
  : (m.modelProto || null);
console.log(JSON.stringify({
  engine_file_sha: spec.engine_file_sha.slice(0, 12),
  variables: spec.variables.length,
  constraints: spec.constraints.length,
  built_variables: proto ? proto.variables.length : null,
  built_constraints: proto ? proto.constraints.length : null,
}));

