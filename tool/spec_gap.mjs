// Compare the engine's recorded model with the model rota_model.js builds for the
// same request. Prints a table, not a verdict: a difference is a line the phone
// would solve differently from the server.
import fs from 'node:fs';
import path from 'node:path';

const dir = path.dirname(new URL(import.meta.url).pathname);
const repo = path.resolve(dir, '..');
const { CpModel, LinearExpr } = await import(
  path.join(repo, 'src/assets/solver/vendor/cp-sat-wasm/browser/cp-sat.js'));
const { buildModel } = await import(path.join(repo, 'src/assets/solver/rota_model.js'));

const specPath = process.argv[2];
const payloadPath = process.argv[3];
const spec = JSON.parse(fs.readFileSync(specPath, 'utf8'));
const payload = JSON.parse(fs.readFileSync(payloadPath, 'utf8'));

const engineNames = new Map();
for (const v of spec.variables) engineNames.set(v.name, (engineNames.get(v.name) || 0) + 1);

let built = null;
let error = null;
try {
  built = buildModel(payload, { CpModel, LinearExpr }, {});
} catch (e) {
  error = `${e.name || 'Error'}: ${e.message}`;
}

if (error) {
  const prefix = (names) => {
  const acc = {};
  for (const n of names) {
    const key = n.replace(/[0-9]+/g, '#').split('_').slice(0, 2).join('_');
    acc[key] = (acc[key] || 0) + 1;
  }
  return Object.entries(acc).sort((a, b) => b[1] - a[1]).slice(0, 12);
};

console.log(JSON.stringify({ phone_error: error }, null, 1));
  process.exit(0);
}

const proto = (typeof built.model.modelProto === 'function')
  ? built.model.modelProto()
  : (built.model.modelProto || null);
if (!proto) {
  const prefix = (names) => {
  const acc = {};
  for (const n of names) {
    const key = n.replace(/[0-9]+/g, '#').split('_').slice(0, 2).join('_');
    acc[key] = (acc[key] || 0) + 1;
  }
  return Object.entries(acc).sort((a, b) => b[1] - a[1]).slice(0, 12);
};

console.log(JSON.stringify({ phone_error: 'the model exposes no proto; cannot count it' }, null, 1));
  process.exit(0);
}
const phoneNames = new Map();
for (const v of proto.variables) phoneNames.set(v.name, (phoneNames.get(v.name) || 0) + 1);

const onlyEngine = [];
const onlyPhone = [];
for (const [name, n] of engineNames) {
  const m = phoneNames.get(name) || 0;
  for (let i = m; i < n; i++) onlyEngine.push(name);
}
for (const [name, n] of phoneNames) {
  const m = engineNames.get(name) || 0;
  for (let i = m; i < n; i++) onlyPhone.push(name);
}

const opCounts = (list) => list.reduce((acc, c) => {
  acc[c.op] = (acc[c.op] || 0) + 1;
  return acc;
}, {});

const engineOps = opCounts(spec.constraints);
const phoneOps = opCounts(proto.constraints.map((c) => {
  // proto constraint: one of equality/linear_*_constraint; keep the name only
  const kind = Object.keys(c).find((k) => k.endsWith('_constraint') || k === 'exactly_one' || k === 'at_most_one');
  return { op: kind };
}));

const prefix = (names) => {
  const acc = {};
  for (const n of names) {
    const key = n.replace(/[0-9]+/g, '#').split('_').slice(0, 2).join('_');
    acc[key] = (acc[key] || 0) + 1;
  }
  return Object.entries(acc).sort((a, b) => b[1] - a[1]).slice(0, 12);
};

console.log(JSON.stringify({
  engine: {
    sha: spec.engine_file_sha.slice(0, 12),
    variables: spec.variables.length,
    constraints: spec.constraints.length,
    ops: engineOps,
    objective_terms: spec.objective ? spec.objective.terms.length : 0,
  },
  phone: {
    variables: proto.variables.length,
    constraints: proto.constraints.length,
    constraint_kinds: phoneOps,
    objective_terms: proto.objective && proto.objective.vars ? proto.objective.vars.length : 0,
  },
  variable_names: {
    only_engine: onlyEngine.length,
    only_phone: onlyPhone.length,
    sample_engine: onlyEngine.slice(0, 8),
    sample_phone: onlyPhone.slice(0, 8),
    engine_prefixes: prefix(onlyEngine),
    phone_prefixes: prefix(onlyPhone),
  },
}, null, 1));
