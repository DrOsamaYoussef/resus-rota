/**
 * The Flutter host side of the bridge.
 *
 * The app loads this inside its hidden WebView, after rota-bridge.js. It turns
 * the three globals into messages the Dart side receives as JavaScript handler
 * calls, so Dart never has to read a Promise result out of evaluateJavascript.
 *
 * Contract (Dart side):
 *   addJavaScriptHandler(handlerName: 'rotaEvent',  callback: (args) { ... })
 *   addJavaScriptHandler(handlerName: 'rotaResult', callback: (args) { ... })
 *   evaluateJavascript("window.rotaStart(<payload json string>)")
 *
 * Events on 'rotaEvent': {"type":"start"} {"type":"tick","elapsedMs":n}
 *   {"type":"progress",...} {"type":"provisional",...}
 * Results on 'rotaResult': the result object as JSON, or {"refused":true,...}
 */
import './rota-bridge.js';

(function () {
  const post = (handler, payload) => {
    try {
      if (window.FlutterRota && typeof window.FlutterRota.postMessage === 'function') {
        window.FlutterRota.postMessage(JSON.stringify({ handler, payload }));
      }
    } catch (error) {
      /* the app is gone; nothing to tell it */
    }
  };

  window.rotaOnProgress((json) => {
    post('rotaEvent', JSON.parse(json));
  });

  window.rotaStart = async (payloadJson) => {
    post('rotaEvent', { type: 'start' });
    const raw = await window.rotaSolveMonth(payloadJson);
    post('rotaResult', JSON.parse(raw));
  };

  window.rotaStop = () => window.rotaCancelSolve();

  post('rotaEvent', { type: 'ready' });
})();
