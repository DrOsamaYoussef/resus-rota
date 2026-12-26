/**
 * The one surface the Flutter app touches.
 *
 * Dart cannot reach into a module worker, so this file exposes three globals and
 * nothing else:
 *
 *   window.rotaSolveMonth(payloadJson)      -> Promise<string>  (the result, JSON)
 *   window.rotaCancelSolve()                -> void
 *   window.rotaOnProgress(callback)         -> void  (callback receives a JSON string)
 *
 * The Dart side declares them with dart:js_interop and calls them exactly as it
 * calls any other browser API. Everything else - the worker, the WASM runtime,
 * the cloud fallback - stays behind these three functions.
 */
import { MonthSolver } from './month-solver.js';

let solver = null;
let progressSink = null;

function ensure() {
  if (solver) return solver;
  solver = new MonthSolver({ cloudUrl: window.ROTA_CLOUD_ENGINE_URL || null });
  if (window.ROTA_DEVICE_DISABLED === true) solver._deviceUnavailable = true;
  solver.addEventListener('tick', (e) => {
    emit({ type: 'tick', elapsedMs: e.detail.elapsedMs });
  });
  solver.addEventListener('progress', (e) => {
    emit({ type: 'progress', ...e.detail });
  });
  solver.addEventListener('provisional', (e) => {
    emit({ type: 'provisional', ...e.detail });
  });
  return solver;
}

function emit(event) {
  if (typeof progressSink === 'function') {
    try { progressSink(JSON.stringify(event)); } catch { /* the screen's problem, not the solve's */ }
  }
}

window.rotaOnProgress = (callback) => { progressSink = callback; };

window.rotaSolveMonth = async (payloadJson) => {
  const s = ensure();
  let payload;
  try {
    payload = typeof payloadJson === 'string' ? JSON.parse(payloadJson) : payloadJson;
  } catch (error) {
    return JSON.stringify({ refused: true, code: 'bad-request', message: 'the request was not valid JSON' });
  }
  try {
    const result = await s.solveMonth(payload);
    return JSON.stringify(result);
  } catch (error) {
    return JSON.stringify({
      failed: true,
      message: error && error.message ? error.message : String(error),
    });
  }
};

window.rotaCancelSolve = () => {
  if (solver) solver.cancel('cancelled');
};

window.rotaSolverAvailable = () => typeof WebAssembly !== 'undefined';

/** Turn the device path off (used by the fallback check and by a device that cannot run it). */
window.rotaSetDeviceAvailable = (available) => {
  window.ROTA_DEVICE_DISABLED = !available;
  if (solver) solver._deviceUnavailable = !available;
};
