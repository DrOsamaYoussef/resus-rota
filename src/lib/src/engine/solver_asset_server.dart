/// The origin the device solver is served from.
///
/// A WebView cannot load the solver from `file://`: Chromium refuses ES module
/// workers and wasm fetches from that origin, so the page would work in a
/// browser test and fail on the phone. This serves the same assets from
/// `http://127.0.0.1:<port>/` with the right content types instead.
///
/// Nothing here is drawn: the WebView is hidden, and the app's interface stays
/// Flutter. If this never starts, the app solves on the cloud exactly as it does
/// today and says nothing about a WebView.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show ByteData, rootBundle;

/// Content types by extension. `application/wasm` is the one that matters:
/// without it the browser refuses to compile the module and the solver never
/// starts.
const Map<String, String> solverMimeTypes = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.wasm': 'application/wasm',
  '.map': 'application/json; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.png': 'image/png',
  '.svg': 'image/svg+xml',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
};

/// Serves `assets/solver/` over loopback so the page has a real origin.
class SolverAssetServer {
  /// Where the assets live in the bundle, without a trailing slash.
  final String root;

  /// How a bundle key is read. Injectable so the server can be tested without a
  /// Flutter binding.
  final Future<ByteData> Function(String key) load;

  HttpServer? _server;

  SolverAssetServer({
    this.root = 'assets/solver',
    Future<ByteData> Function(String key)? loader,
  }) : load = loader ?? rootBundle.load;

  bool get isRunning => _server != null;

  /// The origin the WebView should load, once [start] has returned.
  Uri? get origin {
    final server = _server;
    if (server == null) return null;
    return Uri.parse('http://127.0.0.1:${server.port}/');
  }

  Uri? get pageUrl => origin?.resolve('index.html');

  Future<Uri> start() async {
    if (_server != null) return origin!;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen(_handle);
    return origin!;
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
        await response.close();
        return;
      }
      final path = _safePath(request.uri.path);
      if (path == null) {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }
      final ByteData data;
      try {
        data = await load('$root/$path');
      } catch (_) {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }
      final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      response.headers.contentType = _contentType(path);
      response.headers.set('cache-control', 'no-store');
      // A wasm module is fetched whole; a partial range read is not something
      // the solver asks for, and answering one wrongly is worse than not.
      response.contentLength = bytes.length;
      if (request.method == 'GET') response.add(bytes);
      await response.close();
    } catch (_) {
      // A broken response must not take the server down with it: the app falls
      // back to the cloud and says nothing.
      try {
        await response.close();
      } catch (_) {
        // already closed
      }
    }
  }

  /// The requested path, relative to the asset root, or null when it would
  /// leave it. A traversal is a 404, never a file.
  static String? _safePath(String rawPath) {
    final cleaned = rawPath.replaceFirst(RegExp(r'^/+'), '');
    if (cleaned.isEmpty) return 'index.html';
    if (cleaned.contains('..') || cleaned.contains('\\')) return null;
    if (cleaned.contains('//')) return null;
    return cleaned;
  }

  static ContentType _contentType(String path) {
    final dot = path.lastIndexOf('.');
    final extension = dot < 0 ? '' : path.substring(dot).toLowerCase();
    final mime = solverMimeTypes[extension] ?? 'application/octet-stream';
    final parts = mime.split(';');
    return ContentType.parse(parts.first.trim());
  }
}
