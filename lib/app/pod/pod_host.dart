import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../config.dart';
import '../network/api_exception.dart';
import '../ids.dart';
import 'pod_repository.dart';

/// A small HTTP server on 127.0.0.1, one per editor WebView.
///
/// The SDK is a web component, so the editor runs in a WebView. This server
/// gives that page a real http origin and is the only thing the page talks to:
///   - `full-editor.html`, `semi-preview.html`, `assets/*`: the Vite bundle in
///     `assets/pod/`, read from the Flutter asset bundle.
///   - `context`: the start data (basePlate, design data, locale) as JSON.
///   - `library/*`: fonts, colors, shapes, clipart and "My images".
///   - `resource/*`: images and fonts the server returned, loaded natively.
///   - `upload`, `preview`, `save`: photo upload and saving, handled natively.
/// Every path starts with a random session ID, and other hosts or origins are
/// refused.
class PodHost {
  PodHost(
      {required this.repository,
      required this.initialData,
      required this.onSave,
      this.assetBundle});
  final PodRepository repository;
  final Map<String, dynamic> initialData;
  final Future<void> Function(Map<String, dynamic>, Uint8List, String) onSave;
  final AssetBundle? assetBundle;
  final String sessionId = uuidV4();
  final CancelToken cancelToken = CancelToken();
  final Map<String, String> _resources = {};
  final Map<String, String> _reverse = {};
  HttpServer? _server;
  Uint8List? _preview;
  String? _previewMime;
  String? _previewId;
  bool _saving = false;
  bool _closed = false;
  ({String id, Uint8List bytes, String mime})? _selection;
  int editVersion = 0;
  int renderedVersion = -1;
  Uri get baseUri => Uri.parse('http://127.0.0.1:${_server!.port}/$sessionId/');
  Uri get entryUri => baseUri.resolve(initialData['mode'] == 'easy_customize'
      ? 'semi-preview.html'
      : 'full-editor.html');

  /// A bounded, single-use local handoff. Upload starts only after the SDK has
  /// received the File, so its Upload button owns the actual upload Promise.
  Uri stageSelection(Uint8List bytes, String mime) {
    if (_closed ||
        bytes.isEmpty ||
        bytes.length > 10 * 1024 * 1024 ||
        !const ['image/png', 'image/jpeg', 'image/webp'].contains(mime)) {
      throw const ApiException(ApiFailureKind.unsupportedMedia);
    }
    final id = uuidV4();
    _selection = (id: id, bytes: bytes, mime: mime);
    return baseUri.resolve('selection/$id');
  }

  Future<void> start() async {
    _server =
        await HttpServer.bind(InternetAddress.loopbackIPv4, 0, shared: false);
    if (_closed) {
      await _server!.close(force: true);
      return;
    }
    _server!.listen((request) {
      unawaited(_serve(request));
    });
  }

  bool allowsNavigation(String url) {
    final uri = Uri.tryParse(url);
    return uri != null &&
        uri.origin == baseUri.origin &&
        uri.path == entryUri.path &&
        !uri.hasQuery &&
        !uri.hasFragment;
  }

  Future<Uint8List> _read(HttpRequest request, int maxBytes) async {
    if (request.contentLength > maxBytes) {
      throw const ApiException(ApiFailureKind.payloadTooLarge);
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in request.timeout(const Duration(seconds: 30))) {
      if (bytes.length + chunk.length > maxBytes) {
        throw const ApiException(ApiFailureKind.payloadTooLarge);
      }
      bytes.add(chunk);
    }
    if (request.contentLength >= 0 && bytes.length != request.contentLength) {
      throw const ApiException(ApiFailureKind.invalidResponse);
    }
    return bytes.takeBytes();
  }

  Future<void> _json(HttpResponse response, Object? value) async {
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(value));
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    response.headers.set('Cache-Control', 'no-store');
    response.headers.set('X-Content-Type-Options', 'nosniff');
    response.headers.set('Referrer-Policy', 'no-referrer');
    try {
      final origin = request.headers.value('origin');
      if (_closed ||
          request.headers.value('host') != baseUri.authority ||
          origin != null && origin != baseUri.origin ||
          !request.uri.path.startsWith('/$sessionId/')) {
        response.statusCode = 403;
        return;
      }
      final path = request.uri.path.substring(sessionId.length + 2);
      if (request.method == 'GET' && path == 'context') {
        await _json(response, localize(initialData));
      } else if (request.method == 'GET' && path.startsWith('selection/')) {
        final selected = _selection;
        if (selected == null || path != 'selection/${selected.id}') {
          response.statusCode = 404;
          return;
        }
        _selection = null;
        response.headers.set(HttpHeaders.contentTypeHeader, selected.mime);
        response.add(selected.bytes);
      } else if (request.method == 'GET' && path.startsWith('resource/')) {
        final remote = _resources[path.substring(9)];
        if (remote == null) {
          response.statusCode = 404;
          return;
        }
        final resource = await repository.api
            .getPodResource(remote, cancelToken: cancelToken);
        if (_closed) return;
        response.headers.set(HttpHeaders.contentTypeHeader, resource.mimeType);
        response.add(resource.bytes);
      } else if (request.method == 'GET' && path.startsWith('library/')) {
        final name = path.substring(8);
        if (!const ['fonts', 'colors', 'shapes', 'clipart-categories', 'images']
            .contains(name)) {
          response.statusCode = 404;
          return;
        }
        final page =
            int.tryParse(request.uri.queryParameters['page'] ?? '1') ?? 1;
        final pageSize =
            int.tryParse(request.uri.queryParameters['pageSize'] ?? '24') ?? 24;
        final result = await repository.api.getJson(
            name == 'images'
                ? ApiEndpoints.customizationImages
                : '/api/v1/editor/$name',
            // Colors reject query parameters. Fonts and categories return
            // complete catalogs; their SDK adapters do not request more pages.
            queryParameters: name == 'shapes' || name == 'images'
                ? {
                    'page': page.clamp(1, 1000),
                    name == 'images' ? 'pageSize' : 'limit':
                        pageSize.clamp(1, 50)
                  }
                : null,
            cancelToken: cancelToken);
        await _json(response, localize(result));
      } else if (request.method == 'POST' && path == 'upload') {
        final bytes = await _read(request, 10 * 1024 * 1024);
        final image = await repository.upload(
            bytes,
            request.uri.queryParameters['filename'] ?? 'photo.png',
            request.headers.contentType?.mimeType ?? '',
            cancelToken: cancelToken);
        await _json(response, localize(image));
      } else if (request.method == 'POST' && path == 'preview') {
        if (_saving) throw const ApiException(ApiFailureKind.conflict);
        final mime = request.headers.contentType?.mimeType;
        if (!const ['image/png', 'image/webp'].contains(mime)) {
          throw const ApiException(ApiFailureKind.unsupportedMedia);
        }
        final bytes = await _read(request, 5 * 1024 * 1024);
        if (bytes.length < 32)
          throw const ApiException(ApiFailureKind.invalidResponse);
        _preview = bytes;
        _previewMime = mime;
        _previewId = uuidV4();
        await _json(response, {'id': _previewId});
      } else if (request.method == 'POST' && path == 'save') {
        if (_saving) throw const ApiException(ApiFailureKind.conflict);
        _saving = true;
        try {
          final raw = jsonDecode(
              utf8.decode(await _read(request, 32 * 1024 * 1024 + 64 * 1024)));
          if (raw is! Map<String, dynamic> ||
              raw['previewId'] != _previewId ||
              _preview == null ||
              raw['designData'] is! Map<String, dynamic> ||
              raw['editVersion'] != editVersion ||
              initialData['mode'] == 'easy_customize' &&
                  renderedVersion != editVersion) {
            throw const ApiException(ApiFailureKind.conflict);
          }
          await onSave(
              portable(raw) as Map<String, dynamic>, _preview!, _previewMime!);
          await _json(response, {'saved': true});
        } finally {
          _saving = false;
        }
      } else if (request.method == 'GET') {
        if (!RegExp(r'^(full-editor\.html|semi-preview\.html|assets/[A-Za-z0-9_./-]+)$')
                .hasMatch(path) ||
            path.split('/').any((part) => part == '..' || part == '.')) {
          response.statusCode = 404;
          return;
        }
        response.headers.set(
            'Content-Security-Policy',
            "default-src 'none'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; "
                // SDK object-loading animations fetch their embedded data URL.
                "img-src 'self' blob: data: https:; font-src 'self' blob: data:; connect-src 'self' blob: data:; "
                "worker-src 'self' blob:; child-src blob:; frame-src 'none'; object-src 'none'; base-uri 'none'");
        final data = await (assetBundle ?? rootBundle).load('assets/pod/$path');
        response.headers.set(
            HttpHeaders.contentTypeHeader,
            path.endsWith('.html')
                ? 'text/html; charset=utf-8'
                : path.endsWith('.js')
                    ? 'text/javascript; charset=utf-8'
                    : path.endsWith('.css')
                        ? 'text/css; charset=utf-8'
                        : path.endsWith('.svg')
                            ? 'image/svg+xml'
                            : path.endsWith('.png')
                                ? 'image/png'
                                : path.endsWith('.webp')
                                    ? 'image/webp'
                                    : 'application/octet-stream');
        response.add(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      } else {
        response.statusCode = 405;
      }
    } on ApiException catch (error) {
      final path = request.uri.path.substring(sessionId.length + 2);
      final stage = path.startsWith('library/')
          ? 'library'
          : path.startsWith('resource/')
              ? 'resource'
              : 'request';
      debugPrint('POD $stage: ${error.kind.name}, status=${error.statusCode}');
      response.statusCode = switch (error.kind) {
        ApiFailureKind.conflict => 409,
        ApiFailureKind.payloadTooLarge => 413,
        ApiFailureKind.unsupportedMedia => 415,
        ApiFailureKind.unauthorized => 401,
        ApiFailureKind.forbidden => 403,
        _ => 502,
      };
      await _json(response, {'error': error.kind.name});
    } catch (_) {
      response.statusCode = 500;
      await _json(response, {'error': 'invalidResponse'});
    } finally {
      await response.close().catchError((Object _) {});
    }
  }

  static const _resourceKeys = {
    'src',
    'originSrc',
    'fullSizeSrc',
    'fontPath',
    'url',
    'thumbnailUrl',
    'thumbnail_url',
    'asset_url',
    'maskUrl',
    'editorUrl',
    'sourceUrl',
    'assetUrl',
    'image',
    'texture',
    'preview_image',
    'previewUrl',
    'preview_img01',
    'preview_img02',
    'glbUrl',
    'envUrl',
    'imageUrl',
    'value',
  };

  Object? localize(Object? value, [String key = '', int depth = 0]) {
    if (depth > 128) throw const ApiException(ApiFailureKind.invalidResponse);
    if (value is String) {
      if (key == 'object' && value.trimLeft().startsWith('{')) {
        return jsonEncode(localize(jsonDecode(value), '', depth + 1));
      }
      if (_resourceKeys.contains(key)) {
        final uri = repository.api.apiOrigin.resolve(value);
        if (uri.origin == repository.api.apiOrigin.origin &&
            (uri.path.startsWith('/api/store/') ||
                uri.path.startsWith('/api/v1/editor/'))) {
          final remote = '${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}';
          var id = _reverse[remote];
          if (id == null) {
            if (_resources.length >= 4096)
              throw const ApiException(ApiFailureKind.payloadTooLarge);
            id = '${_resources.length}';
            _resources[id] = remote;
            _reverse[remote] = id;
          }
          return baseUri.resolve('resource/$id').toString();
        }
      }
      return value;
    }
    if (value is List)
      return value.map((item) => localize(item, key, depth + 1)).toList();
    if (value is Map)
      return value.map((key, item) =>
          MapEntry(key.toString(), localize(item, key.toString(), depth + 1)));
    return value;
  }

  Object? portable(Object? value, [String key = '', int depth = 0]) {
    if (depth > 128) throw const ApiException(ApiFailureKind.invalidResponse);
    if (value is String) {
      if (_resourceKeys.contains(key) &&
          value.startsWith(baseUri.resolve('selection/').toString())) {
        throw const ApiException(ApiFailureKind.invalidResponse);
      }
      if (key == 'object' && value.trimLeft().startsWith('{')) {
        return jsonEncode(portable(jsonDecode(value), '', depth + 1));
      }
      if (_resourceKeys.contains(key) &&
          value.startsWith(baseUri.resolve('resource/').toString())) {
        final remote = _resources[
            value.substring(baseUri.resolve('resource/').toString().length)];
        if (remote == null)
          throw const ApiException(ApiFailureKind.invalidResponse);
        return remote;
      }
      return value;
    }
    if (value is List)
      return value.map((item) => portable(item, key, depth + 1)).toList();
    if (value is Map)
      return value.map((key, item) =>
          MapEntry(key.toString(), portable(item, key.toString(), depth + 1)));
    return value;
  }

  Future<void> close() async {
    _closed = true;
    cancelToken.cancel();
    _preview = null;
    _selection = null;
    _resources.clear();
    _reverse.clear();
    await _server?.close(force: true);
  }
}
