import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Lightweight local loopback HTTP server serving bundled Three.js stage
/// assets (`assets/stage/*`) to Android/iOS WebView with proper ES module MIME
/// headers and zero external network dependency.
class VelaStageAssetServer {
  static HttpServer? _server;
  static Future<Uri?>? _starting;

  static const Set<String> _allowedPaths = <String>{
    '/index.html',
    '/vela_3d.js',
    '/vendor/three.module.min.js',
  };

  static Future<Uri?> ensureStarted() {
    if (_server != null) {
      return Future<Uri?>.value(
        Uri.parse('http://127.0.0.1:${_server!.port}/index.html'),
      );
    }
    return _starting ??= _start();
  }

  static Future<Uri?> _start() async {
    try {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _server = server;
      unawaited(_serveLoop(server));
      return Uri.parse('http://127.0.0.1:${server.port}/index.html');
    } catch (_) {
      _starting = null;
      return null;
    }
  }

  static Future<void> _serveLoop(HttpServer server) async {
    await for (final request in server) {
      try {
        final rawPath = request.uri.path == '/' ? '/index.html' : request.uri.path;
        if (!_allowedPaths.contains(rawPath)) {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          continue;
        }
        final assetKey = 'assets/stage$rawPath';
        final data = await rootBundle.load(assetKey);
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        request.response.headers.contentType = rawPath.endsWith('.html')
            ? ContentType.html
            : ContentType('application', 'javascript', charset: 'utf-8');
        request.response.headers.set('Cache-Control', 'no-cache');
        request.response.add(bytes);
        await request.response.close();
      } catch (_) {
        try {
          request.response.statusCode = HttpStatus.internalServerError;
          await request.response.close();
        } catch (_) {}
      }
    }
  }
}
