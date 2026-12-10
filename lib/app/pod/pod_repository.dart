import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../config.dart';
import '../network/api_client.dart';
import '../network/api_exception.dart';

/// Store server calls for the editor. The WebView never talks to the server
/// directly: PodHost forwards its requests through these methods.
class PodRepository {
  PodRepository(this.api);
  final ApiClient api;

  Future<Map<String, dynamic>> context(String productId, String variantId,
      {String? draftId,
      String? modelVariantId,
      CancelToken? cancelToken}) async {
    final result = await api.getJson(ApiEndpoints.customizationContext,
        queryParameters: {
          'productId': productId,
          'variantId': variantId,
          if (draftId != null) 'draftId': draftId,
          if (modelVariantId != null) 'modelVariantId': modelVariantId
        },
        cancelToken: cancelToken);
    final plate = result['basePlate'];
    if (result['modelId'] is! String ||
        plate is! Map ||
        plate['areas'] is! List ||
        plate['renders'] is! List ||
        (plate['areas'] as List).isEmpty ||
        (plate['renders'] as List).isEmpty) {
      throw const ApiException(ApiFailureKind.invalidResponse);
    }
    if (result['mode'] == 'easy_customize' &&
        (result['schemaVersion'] != 1 ||
            result['designReference'] is! Map ||
            result['revision'] is! int ||
            result['modelVersion'] is! int ||
            result['store'] is! Map ||
            result['store']['productId'] != productId ||
            result['store']['variantId'] != variantId)) {
      throw const ApiException(ApiFailureKind.invalidResponse);
    }
    return result;
  }

  Future<Map<String, dynamic>> draft(String productId, String variantId,
      {String? draftId, CancelToken? cancelToken}) async {
    final result = await api.postJson(ApiEndpoints.customizations,
        data: {
          'productId': productId,
          'variantId': variantId,
          if (draftId != null) 'draftId': draftId
        },
        cancelToken: cancelToken);
    validateRevision(result, prefix: 'cd_');
    if (result['designReference'] is! Map) {
      throw const ApiException(ApiFailureKind.invalidResponse);
    }
    return result;
  }

  Future<Map<String, dynamic>> saveDraft(
      String id, int revision, String variantId, Map<String, dynamic> design,
      {Object? background,
      Object? partiallyCustomized,
      CancelToken? cancelToken}) async {
    _checkDocument(design);
    final result = await api.sendDesign('PUT', ApiEndpoints.customization(id),
        queryParameters: const {'response': 'summary'},
        data: {
          'baseRevision': revision,
          'variantId': variantId,
          'designData': design,
          if (background != null) 'backgroundCustomized': background,
          if (partiallyCustomized != null)
            'isPartiallyCustomized': partiallyCustomized,
        },
        cancelToken: cancelToken);
    validateRevision(result, prefix: 'cd_');
    if (result['id'] != id || result['revision'] != revision + 1) {
      throw const ApiException(ApiFailureKind.invalidResponse);
    }
    return result;
  }

  Future<Map<String, dynamic>> saveEasy(
      Map<String, dynamic> context, String viewId, Map<String, dynamic> design,
      {CancelToken? cancelToken}) async {
    _checkDocument(design);
    final result = await api.sendDesign('POST', ApiEndpoints.easyCustomizations,
        data: {
          'productId': context['store']['productId'],
          'variantId': context['store']['variantId'],
          'viewId': viewId,
          'workId': context['workId'],
          'workRevision': context['revision'],
          'modelId': context['modelId'],
          'modelVersion': context['modelVersion'],
          'modelVariantId': context['modelVariantId'],
          'designData': design
        },
        cancelToken: cancelToken);
    validateRevision(result, prefix: 'ec_');
    return result;
  }

  Future<String> savePreview(
      String id, int revision, Uint8List bytes, String mimeType,
      {required bool easy, CancelToken? cancelToken}) async {
    if (bytes.length < 32 ||
        bytes.length > 5 * 1024 * 1024 ||
        !const ['image/png', 'image/webp'].contains(mimeType)) {
      throw const ApiException(ApiFailureKind.unsupportedMedia);
    }
    final path = easy
        ? ApiEndpoints.easyCustomizationPreview(id)
        : ApiEndpoints.customizationPreview(id);
    final result = await api.postBytes(path,
        bytes: bytes,
        contentType: mimeType,
        queryParameters: easy ? null : {'revision': revision},
        cancelToken: cancelToken);
    final preview = result['previewUrl'];
    final expected = easy ? path : '$path?revision=$revision';
    if (preview is! String || preview != expected) {
      throw const ApiException(ApiFailureKind.invalidResponse);
    }
    return preview;
  }

  Future<Map<String, dynamic>> upload(
      Uint8List bytes, String filename, String mimeType,
      {CancelToken? cancelToken}) async {
    if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
      throw const ApiException(ApiFailureKind.payloadTooLarge);
    }
    if (!const ['image/png', 'image/jpeg', 'image/webp'].contains(mimeType)) {
      throw const ApiException(ApiFailureKind.unsupportedMedia);
    }
    final result = await api.postImage(ApiEndpoints.customizationImages,
        bytes: bytes,
        filename: filename,
        mimeType: mimeType,
        cancelToken: cancelToken);
    if (result['id'] is! String ||
        result['url'] !=
            '${ApiEndpoints.customizationImages}/${result['id']}') {
      throw const ApiException(ApiFailureKind.invalidResponse);
    }
    return result;
  }

  static void validateRevision(Map<String, dynamic> value,
      {required String prefix}) {
    if (value['id'] is! String ||
        !RegExp('^${prefix}[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}\$')
            .hasMatch(value['id']) ||
        value['revision'] is! int ||
        value['revision'] < 1) {
      throw const ApiException(ApiFailureKind.invalidResponse);
    }
  }

  void _checkDocument(Map<String, dynamic> value) {
    if (utf8.encode(jsonEncode(value)).length > 32 * 1024 * 1024) {
      throw const ApiException(ApiFailureKind.payloadTooLarge);
    }
  }
}
