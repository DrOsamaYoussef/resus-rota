/**
 * What the screen talks to.
 *
 * One entry point - solveMonth() - that decides device or cloud and reports
 * honestly which one answered:
 *
 *   device     the month was solved on this phone
 *   cloud      the device could not do it, and the server did
 *
 * Nothing here throws at the head. A missing WebAssembly, a blocked asset, an
 * old browser: the answer says `engine: 'cloud'` and the screen behaves as it
 * always did.
 */

const SAFETY_LIMIT_SECONDS = 180;

export class MonthSolver extends EventTarget {
  constructor({ cloudUrl = null, safetyLimitSeconds = SAFETY_LIMIT_SECONDS } = {}) {
    super();
    this.cloudUrl = cloudUrl;
    this.safetyLimitSeconds = safetyLimitSeconds;
    this.worker = null;
    this.running = false;
    this.startedAt = 0;
    this.timer = null;
    this.backgrounded = false;
    this._onVisibility = () => {
      if (document.visibilityState === 'hidden' && this.running) {
        this.backgrounded = true;
        this.cancel('backgrounded');
      }
    };
    document.addEventListener('visibilitychange', this._onVisibility);
  }

  dispose() {
    document.removeEventListener('visibilitychange', this._onVisibility);
    this._killWorker();
  }

  _killWorker() {
    if (this.worker) {
      this.worker.terminate();
      this.worker = null;
    }
  }

  _startTimer() {
    this.startedAt = Date.now();
    clearInterval(this.timer);
    this.timer = setInterval(() => {
      this.dispatchEvent(new CustomEvent('tick', {
        detail: { elapsedMs: Date.now() - this.startedAt },
      }));
    }, 250);
  }

  _stopTimer() {
    clearInterval(this.timer);
    this.timer = null;
  }

  _emit(type, detail) {
    this.dispatchEvent(new CustomEvent(type, { detail }));
  }

  /** Cancel the solve in progress. The month is provisional from here. */
  cancel(reason = 'cancelled') {
    if (!this.running) return;
    this.running = false;
    this._stopTimer();
    this._killWorker();
    const rejectPending = this._pendingReject;
    this._pendingReject = null;
    if (rejectPending) rejectPending(reason);
    this._emit('provisional', {
      reason,
      elapsedMs: Date.now() - this.startedAt,
      message: reason === 'backgrounded'
        ? 'The solve was interrupted when the phone went to the background. This month is not proven.'
        : 'You stopped the solve. This month is not proven.',
    });
  }

  /**
   * Solve one month. Resolves with the result, or with a provisional answer
   * when the solve was cancelled, interrupted, or hit the safety limit.
   */
  async solveMonth(payload, { preferDevice = true } = {}) {
    if (this.running) this.cancel('replaced');
    this.backgrounded = false;
    this.running = true;
    this._startTimer();
    this._emit('start', { at: Date.now(), safetyLimitSeconds: this.safetyLimitSeconds });

    if (preferDevice && !this._deviceUnavailable) {
      try {
        const result = await this._solveOnDevice(payload);
        this.running = false;
        this._stopTimer();
        this._emit('done', result);
        return result;
      } catch (error) {
        if (error && error.name === 'RefusedError') {
          // A refusal is an answer, not a failure: show it and stop.
          this.running = false;
          this._stopTimer();
          this._emit('refused', { message: error.message, code: error.code });
          return { refused: true, message: error.message, code: error.code, engine: 'device' };
        }
        if (error && error.name === 'ProvisionalError') {
          this.running = false;
          this._stopTimer();
          const provisional = {
            provisional: true, engine: 'device', proof: error.proof,
            message: error.message, elapsedMs: Date.now() - this.startedAt,
          };
          this._emit('provisional', provisional);
          return provisional;
        }
        // The device could not do it at all. Say nothing scary; use the server.
        this._deviceUnavailable = error && error.name === 'DeviceUnavailable';
        if (!this._deviceUnavailable) throw error;
      }
    }

    const cloud = await this._solveOnCloud(payload);
    this.running = false;
    this._stopTimer();
    this._emit('done', cloud);
    return cloud;
  }

  _solveOnDevice(payload) {
    return new Promise((resolve, reject) => {
      if (typeof WebAssembly === 'undefined') {
        reject(Object.assign(new Error('this browser has no WebAssembly'), { name: 'DeviceUnavailable' }));
        return;
      }
      let worker;
      try {
        worker = new Worker('./solver-worker.js', { type: 'module' });
      } catch (error) {
        reject(Object.assign(new Error('the solver worker could not start'), { name: 'DeviceUnavailable' }));
        return;
      }
      this.worker = worker;
      let settled = false;
      const finish = (fn, value) => {
        if (settled) return;
        settled = true;
        this._pendingReject = null;
        fn(value);
      };
      worker.onerror = () => {
        finish(reject, Object.assign(new Error('the solver could not load on this device'), { name: 'DeviceUnavailable' }));
      };
      worker.onmessage = (event) => {
        const message = event.data || {};
        if (message.type === 'ready') {
          worker.postMessage({
            type: 'solve',
            payload,
            maxTimeSeconds: this.safetyLimitSeconds,
          });
          return;
        }
        if (message.type === 'progress') {
          this._emit('progress', message);
          return;
        }
        if (message.type === 'done') {
          finish(resolve, message.result);
          return;
        }
        if (message.type === 'error') {
          if (message.name === 'RefusedError') {
            const error = new Error(message.message);
            error.name = 'RefusedError';
            error.code = message.code;
            finish(reject, error);
            return;
          }
          finish(reject, new Error(message.message));
        }
      };
      this._pendingReject = (reason) => {
        const error = new Error(reason === 'backgrounded'
          ? 'The solve was interrupted when the phone went to the background.'
          : 'You stopped the solve.');
        error.name = 'ProvisionalError';
        error.proof = reason;
        finish(reject, error);
      };
    });
  }

  async _solveOnCloud(payload) {
    if (!this.cloudUrl) {
      throw new Error('no cloud engine is configured');
    }
    const submit = await fetch(`${this.cloudUrl}/solve`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify(payload),
    });
    if (!submit.ok) throw new Error(`the server refused the request (${submit.status})`);
    const { jobId } = await submit.json();
    for (;;) {
      await new Promise((r) => setTimeout(r, 1500));
      const poll = await fetch(`${this.cloudUrl}/solve/${jobId}`);
      const body = await poll.json();
      if (body.status === 'done') {
        return { ...body.result, engine: 'cloud', solvedOn: 'cloud', proven: body.result.status === 'OPTIMAL' };
      }
      if (body.status === 'error') throw new Error(body.error || 'the server could not solve this month');
      this._emit('progress', { phase: 'cloud', elapsedMs: Date.now() - this.startedAt });
    }
  }
}

/** Where the app's own cloud engine lives, when it has one. */
export const CLOUD_ENGINE_URL = null;
