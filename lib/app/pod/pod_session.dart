import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../network/api_exception.dart';
import 'pod_repository.dart';

/// A saved design, returned to the page that opened the editor. A store app
/// would put [id] and [revision] on the cart line; this app shows them.
class PodDesign {
  const PodDesign(
      {required this.easy,
      required this.id,
      required this.revision,
      required this.previewUrl});

  /// true for semi-custom (easy customize), false for Full Custom.
  final bool easy;

  /// Full Custom: the draft ID (`cd_...`). Semi-custom: the result ID (`ec_...`).
  final String id;
  final int revision;

  /// Server path of the saved preview image.
  final String previewUrl;
}

/// One editing session for a store product variant.
///
/// Full Custom: create a draft, load the context, then each save writes a new
/// draft revision and its preview image.
/// Semi-custom: load the context, then a save creates a result and its preview.
///
/// After a save that may or may not have reached the server, saving again
/// could overwrite newer data, so the session asks to reopen the editor.
class PodSession {
  PodSession(
      {required this.repository,
      required this.productId,
      required this.variantId,
      required this.easy,
      this.locale = 'en-US'});
  final PodRepository repository;
  final String productId;
  final String variantId;
  final bool easy;
  final String locale;
  final cancelToken = CancelToken();
  Map<String, dynamic>? context;
  Map<String, dynamic>? _draft;
  Map<String, dynamic>? _saved;
  String? _savedDocument;
  bool _uncertain = false;
  bool _closed = false;
  bool _saving = false;
  String _preparationStage = 'draft';
  String get preparationStage => _preparationStage;
  bool get requiresReopen => _uncertain;

  /// The last successful save.
  PodDesign? result;

  /// Loads everything the editor page needs. The returned map is served to
  /// the WebView as `context`.
  Future<Map<String, dynamic>> prepare({String? modelVariantId}) async {
    if (!easy && _draft == null) {
      _preparationStage = 'draft';
      _draft = await repository.draft(productId, variantId,
          cancelToken: cancelToken);
    }
    _preparationStage = 'context';
    context = await repository.context(productId, variantId,
        draftId: _draft?['id'],
        modelVariantId: modelVariantId,
        cancelToken: cancelToken);
    if (easy != (context!['mode'] == 'easy_customize')) {
      throw const ApiException(ApiFailureKind.invalidResponse);
    }
    return {
      'schemaVersion': 1,
      'sdkVersion': '0.1.19',
      'mode': easy ? 'easy_customize' : 'full_custom',
      'locale': locale,
      'variantId': variantId,
      'context': context,
      if (easy) 'galleryImages': const [],
      if (_draft != null) 'draft': _draft
    };
  }

  /// Saves the design document (skipped if unchanged since the last save),
  /// then its preview image.
  Future<void> save(
      Map<String, dynamic> input, Uint8List preview, String mime) async {
    if (_closed || _saving || _uncertain || context == null) {
      throw const ApiException(ApiFailureKind.conflict);
    }
    _saving = true;
    try {
      final design = input['designData'];
      if (design is! Map<String, dynamic>) {
        throw const ApiException(ApiFailureKind.invalidResponse);
      }
      final document = jsonEncode({
        'design': design,
        'background': input['backgroundCustomized'],
        'partiallyCustomized': input['isPartiallyCustomized'],
        'viewId': input['viewId']
      });
      if (_savedDocument != document) {
        try {
          _saved = easy
              ? await repository.saveEasy(
                  context!, input['viewId'] as String, design,
                  cancelToken: cancelToken)
              : await repository.saveDraft(
                  _draft!['id'], _draft!['revision'], variantId, design,
                  background: input['backgroundCustomized'],
                  partiallyCustomized: input['isPartiallyCustomized'],
                  cancelToken: cancelToken);
        } on ApiException catch (error) {
          if (!easy &&
              const [
                ApiFailureKind.network,
                ApiFailureKind.timeout,
                ApiFailureKind.unknown,
                ApiFailureKind.server,
                ApiFailureKind.invalidResponse
              ].contains(error.kind)) _uncertain = true;
          rethrow;
        }
        if (_closed) throw const ApiException(ApiFailureKind.cancelled);
        if (!easy) _draft = {..._draft!, 'revision': _saved!['revision']};
        _savedDocument = document;
      }
      final saved = _saved!;
      final url = await repository.savePreview(
          saved['id'], saved['revision'], preview, mime,
          easy: easy, cancelToken: cancelToken);
      if (_closed) throw const ApiException(ApiFailureKind.cancelled);
      result = PodDesign(
          easy: easy,
          id: saved['id'],
          revision: saved['revision'],
          previewUrl: url);
    } finally {
      _saving = false;
    }
  }

  void close() {
    _closed = true;
    cancelToken.cancel();
  }
}
