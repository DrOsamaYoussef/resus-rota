/// The WebView the phone's solver runs in, and its whole life.
///
/// The page is served from `assets/solver/` over loopback by
/// [SolverAssetServer]: Chromium refuses ES module workers and wasm fetches
/// from a `file://` origin, so the page has to have a real http origin even
/// though nothing ever leaves the phone.
///
/// Nothing here is drawn. The widget is mounted one pixel square inside the
/// dialog that says the month is being built, so the WebView lives exactly as
/// long as the solve and is destroyed with it - a screen that comes back to
/// this app finds no leftover page and no leftover server.
///
/// The protocol is the one the bundle already speaks (`assets/solver/
/// flutter-host.js`): the page posts `{"handler": ..., "payload": ...}` on the
/// `FlutterRota` channel, and the app calls `window.rotaStart(<json>)` and
/// `window.rotaStop()`. Nothing here reads a value back out of
/// `evaluateJavascript`, because a Promise does not come back that way.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'device_solve.dart';
import 'solver_asset_server.dart';

class DeviceSolveHost {
  /// How long the page has to report itself ready. It is a local file over
  /// loopback: this is generous for a slow phone and short enough that a page
  /// that will never load does not hold the build up.
  static const Duration readyTimeout = Duration(seconds: 20);

  /// The page stops itself at 180 s. This is the outer bound only - wide enough
  /// for the 11 MB wasm runtime to compile on an older phone before the solve
  /// starts, so it never cuts a solve the page is still working on. It exists
  /// for the one case the page cannot report: a WebView that died without a
  /// word.
  static const Duration answerTimeout = Duration(seconds: 240);

  /// The channel name `flutter-host.js` posts on. It is fixed by the bundle.
  static const String channelName = 'FlutterRota';

  final SolverAssetServer _server = SolverAssetServer();
  final Completer<bool> _ready = Completer<bool>();

  WebViewController? _controller;
  DeviceSolveSession? _session;
  bool _disposed = false;

  /// Whether this platform can host the solver at all. A test asserts the stub
  /// says no, so the web build cannot pretend to solve on a device.
  static bool get supported => true;

  /// The widget that hosts the page. Null until [start] has made a controller.
  Widget? get widget {
    final controller = _controller;
    if (controller == null || _disposed) return null;
    return WebViewWidget(controller: controller);
  }

  /// Serve the bundle and load the page. Returns false when this phone cannot
  /// run it, which is the quiet path: the caller asks the next engine.
  Future<bool> start() async {
    if (_ready.isCompleted) return _ready.future;
    try {
      final origin = await _server.start();
      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setBackgroundColor(const Color(0x00000000));
      await controller.addJavaScriptChannel(
        channelName,
        onMessageReceived: (message) => _onMessage(message.message),
      );
      await controller.setNavigationDelegate(NavigationDelegate(
        onWebResourceError: (error) {
          // A subresource that 404s is not a dead page; the page itself is.
          if (error.isForMainFrame ?? true) _finishReady(false);
        },
      ));
      _controller = controller;
      await controller.loadRequest(origin.resolve('index.html'));
    } on Object {
      _finishReady(false);
    }
    try {
      return await _ready.future.timeout(readyTimeout);
    } on TimeoutException {
      _finishReady(false);
      return false;
    }
  }

  /// Solve one month on this phone. Never throws for a device-side reason: an
  /// answer that is not a month is an outcome, and the caller decides.
  Future<DeviceSolveOutcome> solve(Map<String, dynamic> request) async {
    final controller = _controller;
    if (_disposed || controller == null || !_ready.isCompleted) {
      return const DeviceSolveOutcome.failed('the solver page did not load');
    }
    if (!await _ready.future) {
      return const DeviceSolveOutcome.failed('the solver page did not load');
    }
    final session = DeviceSolveSession(request);
    _session = session;
    try {
      await controller.runJavaScript(startScript(request));
    } on Object catch (error) {
      _session = null;
      await session.dispose();
      return DeviceSolveOutcome.failed('the solve could not be started: $error');
    }
    try {
      return await session.outcome.timeout(answerTimeout);
    } on TimeoutException {
      session.fail('the solver stopped answering');
      return const DeviceSolveOutcome.failed('the solver stopped answering');
    } finally {
      _session = null;
      await session.dispose();
    }
  }

  /// Stop the solve. The page kills its worker and answers at once with a
  /// provisional result; the month is not proven and is not used.
  Future<void> stop() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.runJavaScript(stopScript);
    } on Object {
      // The page is gone; there is nothing left to stop.
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _session = null;
    _controller = null;
    _finishReady(false);
    await _server.stop();
  }

  void _finishReady(bool value) {
    if (!_ready.isCompleted) _ready.complete(value);
  }

  /// One message from the page. The ready note is the host's business; every
  /// other event belongs to the solve that is running.
  void _onMessage(String raw) {
    if (!_ready.isCompleted) {
      final envelope = DeviceSolveSession.envelope(raw);
      if (envelope?['handler'] == 'rotaEvent') {
        final payload = envelope?['payload'];
        if (payload is Map && payload['type'] == 'ready') {
          _finishReady(true);
          return;
        }
      }
    }
    _session?.onMessage(raw);
  }
}
