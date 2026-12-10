import 'dart:typed_data';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';

import '../config.dart';
import 'api_exception.dart';

/// Requests to the store server.
///
/// There is no sign-in in this app. The server identifies the shopper by a
/// guest cookie, which owns their drafts and "My images". The cookie is kept in
/// memory, so each app launch starts as a new guest. A real app would persist
/// it, or send the signed-in user's token instead.
class ApiClient {
  ApiClient({required AppConfig config, Dio? dio})
      : _dio = dio ?? Dio(),
        _origin = config.apiOrigin {
    _dio.options = BaseOptions(
      baseUrl: config.apiOrigin.toString(),
      connectTimeout: const Duration(seconds: 10),
      sendTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 15),
      responseType: ResponseType.json,
      headers: const {
        Headers.acceptHeader: Headers.jsonContentType,
      },
    );
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final method = options.method.toUpperCase();
          if (method != 'GET' && method != 'HEAD') {
            options.headers['x-printine-request'] = '1';
          }
          handler.next(options);
        },
      ),
    );
    _dio.interceptors.add(CookieManager(CookieJar()));
  }

  final Dio _dio;
  final Uri _origin;
  Uri get apiOrigin => _origin;

  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) =>
      _send('GET', path,
          queryParameters: queryParameters, cancelToken: cancelToken);

  Future<Map<String, dynamic>> postJson(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) =>
      _send('POST', path,
          data: data,
          queryParameters: queryParameters,
          cancelToken: cancelToken);

  /// Preview pixels are uploaded as the original binary, never JSON/base64.
  Future<Map<String, dynamic>> postBytes(
    String path, {
    required Uint8List bytes,
    required String contentType,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) =>
      _request(() => _sendResponse('POST', path,
          data: bytes,
          contentType: contentType,
          queryParameters: queryParameters,
          cancelToken: cancelToken));

  Future<Map<String, dynamic>> postImage(
    String path, {
    required Uint8List bytes,
    required String filename,
    required String mimeType,
    CancelToken? cancelToken,
  }) =>
      _request(() => _sendResponse('POST', path,
          dataFactory: () => FormData.fromMap({
                'image': MultipartFile.fromBytes(bytes,
                    filename: filename,
                    contentType: DioMediaType.parse(mimeType)),
              }),
          contentType: Headers.multipartFormDataContentType,
          cancelToken: cancelToken));

  /// Design documents are sent gzip-compressed, with size limits before and
  /// after compression.
  Future<Map<String, dynamic>> sendDesign(
    String method,
    String path, {
    required Map<String, dynamic> data,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    if (!const ['POST', 'PUT'].contains(method))
      throw ArgumentError.value(method);
    final expanded = utf8.encode(jsonEncode(data));
    if (expanded.length > 32 * 1024 * 1024 + 64 * 1024) {
      throw const ApiException(ApiFailureKind.payloadTooLarge);
    }
    final bytes = Uint8List.fromList(gzip.encode(expanded));
    if (bytes.length > 8 * 1024 * 1024) {
      throw const ApiException(ApiFailureKind.payloadTooLarge);
    }
    return _request(() => _sendResponse(method, path,
        data: bytes,
        extraHeaders: const {'content-encoding': 'gzip'},
        queryParameters: queryParameters,
        cancelToken: cancelToken));
  }

  /// Reads an image, font or model file for the editor. Only store-owned
  /// paths are allowed, and the response size is bounded.
  Future<({Uint8List bytes, String mimeType})> getPodResource(String path,
      {CancelToken? cancelToken, int maximumBytes = 25 * 1024 * 1024}) async {
    final uri = _origin.resolve(path);
    final previewPath = RegExp(
            r'^/api/store/(?:customizations/cd_|easy-customizations/ec_)[a-f0-9-]{36}/preview$')
        .hasMatch(uri.path);
    if (uri.origin != _origin.origin ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        !(previewPath &&
                (uri.queryParameters.isEmpty ||
                    uri.queryParameters.length == 1 &&
                        RegExp(r'^[1-9][0-9]*$')
                            .hasMatch(uri.queryParameters['revision'] ?? '')) ||
            const [
              '/api/store/customization-images/',
              '/api/store/customization-model-assets/',
              '/api/store/easy-customization-assets/',
              '/api/store/catalog-images/',
              '/api/store/printine-images/',
              '/api/store/product-media/',
              '/api/v1/editor/'
            ].any(uri.path.startsWith))) {
      throw const ApiException(ApiFailureKind.invalidResponse);
    }
    return _safe(() async {
      final response = await _sendResponse('GET', uri.toString(),
          responseType: ResponseType.stream, cancelToken: cancelToken);
      final mime = response.headers
          .value(Headers.contentTypeHeader)
          ?.split(';')
          .first
          .trim()
          .toLowerCase();
      if (mime == null ||
          !const {
            'image/png',
            'image/jpeg',
            'image/webp',
            'image/gif',
            'image/svg+xml',
            'font/woff',
            'font/woff2',
            'font/ttf',
            'font/otf',
            'font/collection',
            'application/font-woff',
            'application/x-font-ttf',
            'application/x-font-opentype',
            'application/vnd.ms-opentype',
            'model/gltf-binary',
            'application/octet-stream',
          }.contains(mime)) {
        (response.data as ResponseBody?)?.stream.listen(null).cancel();
        throw const ApiException(ApiFailureKind.invalidResponse);
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in (response.data as ResponseBody).stream) {
        if (cancelToken?.isCancelled == true) {
          throw const ApiException(ApiFailureKind.cancelled);
        }
        if (builder.length + chunk.length > maximumBytes) {
          throw const ApiException(ApiFailureKind.payloadTooLarge);
        }
        builder.add(chunk);
      }
      if (builder.isEmpty)
        throw const ApiException(ApiFailureKind.invalidResponse);
      return (bytes: builder.takeBytes(), mimeType: mime);
    });
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) =>
      _request(() => _sendResponse(method, path,
          data: data,
          queryParameters: queryParameters,
          cancelToken: cancelToken));

  Future<Response<Object?>> _sendResponse(
    String method,
    String path, {
    Object? data,
    Object? Function()? dataFactory,
    String contentType = Headers.jsonContentType,
    Map<String, String>? extraHeaders,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    ResponseType responseType = ResponseType.json,
  }) =>
      _dio.request<Object?>(
        path,
        data: dataFactory == null ? data : dataFactory(),
        queryParameters: queryParameters,
        cancelToken: cancelToken,
        options: Options(
          method: method,
          responseType: responseType,
          contentType: contentType,
          followRedirects: false,
          headers: extraHeaders,
        ),
      );

  Future<Map<String, dynamic>> _request(
    Future<Response<Object?>> Function() send,
  ) =>
      _safe(() async {
        final response = await send();
        final data = response.data;
        if (data is Map<String, dynamic>) return data;
        if (data is Map) return data.cast<String, dynamic>();
        if (data == null && response.statusCode == 204) return const {};
        throw const ApiException(ApiFailureKind.invalidResponse);
      });

  Future<T> _safe<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on ApiException {
      rethrow;
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    } on FormatException {
      throw const ApiException(ApiFailureKind.invalidResponse);
    } catch (_) {
      throw const ApiException(ApiFailureKind.unknown);
    }
  }
}
