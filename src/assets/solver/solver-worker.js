/**
 * The month solver, on a worker thread.
 *
 * The interface thread never sees a constraint: it posts the request, receives
 * progress, and can end the solve at any moment by terminating this worker.
 * Terminating is the cancel: a WASM solve cannot be paused politely from
 * outside, and killing the worker is the one stop that is immediate and total.
 */
import { CpModel, CpSat, CpSolverStatus, LinearExpr } from './vendor/cp-sat-wasm/browser/cp-sat.js';
import { solveRequest } from './rota_model.js';

const lib = { CpModel, CpSat, CpSolverStatus, LinearExpr };

self.onmessage = async (event) => {
  const message = event.data || {};
  if (message.type !== 'solve') return;
  const startedAt = Date.now();
  try {
    // The model reads options.carriedNights (rota_model.js) and this call never
    // handed it over, so every device solve silently dropped the nights a
    // doctor carried from the previous month: d1 read as zero inside the month
    // while three were carried, against 8 for his colleagues. Passing it is the
    // whole fix for the fairness total; the boundary rest rule needs the last
    // shift's date, which is a separate change.
    const result = await solveRequest(message.payload, lib, {
      maxTimeSeconds: Number(message.maxTimeSeconds ?? 180),
      onProgress: (p) => self.postMessage({ type: 'progress', ...p }),
      carriedNights: (message.payload && message.payload.carriedNights) || {},
    });
    result.elapsedMs = Date.now() - startedAt;
    result.solvedOn = 'device';
    self.postMessage({ type: 'done', result });
  } catch (error) {
    self.postMessage({
      type: 'error',
      name: error && error.name ? error.name : 'Error',
      code: error && error.code ? error.code : 'solve-failed',
      message: error && error.message ? error.message : String(error),
    });
  }
};

// A first message so the page knows the runtime loaded before it asks for a solve.
self.postMessage({ type: 'ready' });
