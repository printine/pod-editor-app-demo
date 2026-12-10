import 'package:dio/dio.dart';

/// User-safe failure categories. Server bodies and request data are not kept.
enum ApiFailureKind {
  network,
  timeout,
  cancelled,
  unauthorized,
  forbidden,
  notFound,
  conflict,
  payloadTooLarge,
  unsupportedMedia,
  rateLimited,
  server,
  badResponse,
  invalidResponse,
  unknown,
}

class ApiException implements Exception {
  const ApiException(this.kind, {this.statusCode});

  final ApiFailureKind kind;
  final int? statusCode;

  static ApiException fromDio(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return const ApiException(ApiFailureKind.timeout);
      case DioExceptionType.badCertificate:
      case DioExceptionType.connectionError:
        return const ApiException(ApiFailureKind.network);
      case DioExceptionType.cancel:
        return const ApiException(ApiFailureKind.cancelled);
      case DioExceptionType.badResponse:
        final status = error.response?.statusCode;
        return ApiException(_kindForStatus(status), statusCode: status);
      case DioExceptionType.unknown:
        return const ApiException(ApiFailureKind.unknown);
    }
  }

  static ApiFailureKind _kindForStatus(int? status) {
    if (status == null) return ApiFailureKind.unknown;
    if (status == 401) return ApiFailureKind.unauthorized;
    if (status == 403) return ApiFailureKind.forbidden;
    if (status == 404) return ApiFailureKind.notFound;
    if (status == 409) return ApiFailureKind.conflict;
    if (status == 413) return ApiFailureKind.payloadTooLarge;
    if (status == 415) return ApiFailureKind.unsupportedMedia;
    if (status == 429) return ApiFailureKind.rateLimited;
    if (status >= 500) return ApiFailureKind.server;
    return ApiFailureKind.badResponse;
  }

  @override
  String toString() {
    final code = statusCode == null ? '' : ', status: $statusCode';
    return 'ApiException($kind$code)';
  }
}
