// Dump the model the phone would solve, as plain JSON.
//
// rota_model.js builds its model against the CP-SAT that is compiled to WASM, and
// that runtime is what the browser worker owns. But building a model needs no
// runtime, and the built model is a plain object: variables with domains, linear
// constraints with a domain, one objective. So the model can be taken out of the
// phone and solved somewhere else, which is how the phone's month and the engine's
// month can be compared at all.
//
//   node tool/phone_model_dump.mjs <payload.json> <out.json>
import fs from 'node:fs';
import path from 'node:path';

const dir = path.dirname(new URL(import.meta.url).pathname);
const repo = path.resolve(dir, '..');
const { CpModel, LinearExpr } = await import(
  path.join(repo, 'src/assets/solver/vendor/cp-sat-wasm/browser/cp-sat.js'));
const { buildModel } = await import(path.join(repo, 'src/assets/solver/rota_model.js'));

const payloadPath = process.argv[2];
const outPath = process.argv[3];
const payload = JSON.parse(fs.readFileSync(payloadPath, 'utf8'));
const built = buildModel(payload, { CpModel, LinearExpr }, {});
const proto = typeof built.model.modelProto === 'function'
  ? built.model.modelProto() : built.model.modelProto;

const constraints = proto.constraints.map((c) => {
  const kind = Object.keys(c)[0];
  if (kind !== 'linear') throw new Error(`unexpected constraint kind: ${kind}`);
  return { vars: c.linear.vars || [], coeffs: c.linear.coeffs || [], domain: c.linear.domain };
});

// Protobuf int64 fields arrive as BigInt; JSON has no BigInt.
const plain = (value) => JSON.parse(JSON.stringify(value, (k, v) =>
  typeof v === 'bigint' ? Number(v) : v));

fs.writeFileSync(outPath, JSON.stringify({
  source: 'rota_model.js',
  payload: payloadPath,
  year: payload.year,
  month: payload.month,
  variables: plain(proto.variables.map((v) => ({ name: v.name, domain: v.domain }))),
  constraints: plain(constraints),
  objective: proto.objective
    ? plain({ vars: proto.objective.vars || [], coeffs: proto.objective.coeffs || [],
        offset: proto.objective.offset || 0,
        scaling_factor: proto.objective.scaling_factor ?? null })
    : null,
}));
console.log(JSON.stringify({
  out: outPath,
  variables: proto.variables.length,
  constraints: constraints.length,
  objective_terms: proto.objective ? (proto.objective.vars || []).length : 0,
}));
