# The device model, recorded from the engine

The phone must run the same engine as the server. It cannot run `cpsat_engine.py`
directly today (ortools' Python binding has no WASM build), and a hand-written
port drifts - the one in `assets/solver/rota_model.js` was pinned to an engine
from before the leave change the head approved on 30 December 2026.

So the model is recorded, not ported:

1. `tool/record_model.py` swaps `cp_model` for a recorder and runs the engine on a
   department. The engine expresses everything through `NewIntVar`, `NewBoolVar`,
   `m.Add(<linear comparison>)` and `Minimize` - no reified constraints, no
   products - so the whole model comes out as data, and the spec carries the
   engine file's sha256.
2. `src/assets/solver/spec_builder.mjs` rebuilds that data onto the CP-SAT that is
   already compiled to WebAssembly in the app, using `LinearExpr` and the model's
   own `add`.

Measured on the 4-doctor February probe: **588 variables, 731 constraints**
(240 `>=`, 304 `<=`, 187 `==`), objective 239 terms - identical on both sides, with
`engine_file_sha` `2012d681f52e` in the spec.

    bash tool/check_spec_parity.sh <dept.json> <year> <month>

What is still missing before this replaces `rota_model.js`: the spec must be
produced at build time (not by a command someone remembers to run), the builder
must map the engine's variables back to the app's month the way `rota_model.js`
does today, and the solve itself still needs the browser worker runtime - building
a model needs no WASM, solving does.
