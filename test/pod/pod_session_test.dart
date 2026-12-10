import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pod_editor_app_minimal/app/config.dart';
import 'package:pod_editor_app_minimal/app/network/api_client.dart';
import 'package:pod_editor_app_minimal/app/network/api_exception.dart';
import 'package:pod_editor_app_minimal/app/pod/pod_repository.dart';
import 'package:pod_editor_app_minimal/app/pod/pod_session.dart';

const id = 'cd_00000000-0000-4000-8000-000000000000';

class Repository extends PodRepository {
  Repository()
      : super(ApiClient(config: AppConfig(Uri.parse('https://shop.test'))));
  final writes = <int>[];
  final previews = <int>[];
  int drafts = 0;
  String? contextDraft;
  bool previewFails = false, writeUncertain = false;
  @override
  Future<Map<String, dynamic>> draft(String productId, String variantId,
      {String? draftId, CancelToken? cancelToken}) async {
    drafts++;
    return {
      'id': id,
      'revision': 7,
      'designReference': {'design_data': {}}
    };
  }

  @override
  Future<Map<String, dynamic>> context(String productId, String variantId,
      {String? draftId,
      String? modelVariantId,
      CancelToken? cancelToken}) async {
    contextDraft = draftId;
    return {'basePlate': {}, 'modelId': 'frozen'};
  }

  @override
  Future<Map<String, dynamic>> saveDraft(
      String id, int revision, String variantId, Map<String, dynamic> design,
      {Object? background,
      Object? partiallyCustomized,
      CancelToken? cancelToken}) async {
    writes.add(revision);
    if (writeUncertain) throw const ApiException(ApiFailureKind.timeout);
    return {'id': id, 'revision': revision + 1};
  }

  @override
  Future<String> savePreview(
      String id, int revision, Uint8List bytes, String mimeType,
      {required bool easy, CancelToken? cancelToken}) async {
    previews.add(revision);
    if (previewFails) throw const ApiException(ApiFailureKind.network);
    return '/api/store/customizations/$id/preview?revision=$revision';
  }
}

PodSession fullSession(Repository repo) =>
    PodSession(repository: repo, productId: 'p', variantId: 'sku', easy: false);

void main() {
  final preview = Uint8List(32);
  Map<String, dynamic> input(String text) => {
        'designData': {
          'front': {
            'objects': [
              {'text': text}
            ]
          }
        }
      };

  test('Full Custom loads the context of the draft it created', () async {
    final repo = Repository();
    final session = fullSession(repo);
    final initial = await session.prepare();
    expect(repo.contextDraft, id);
    expect(initial['mode'], 'full_custom');
    expect((initial['draft'] as Map)['id'], id);
    await session.prepare(modelVariantId: 'm');
    expect(repo.drafts, 1, reason: 'reloading keeps the same draft');
  });

  test('a failed preview keeps no result; retry reuses the saved revision',
      () async {
    final repo = Repository()..previewFails = true;
    final session = fullSession(repo);
    await session.prepare();
    await expectLater(session.save(input('Hello'), preview, 'image/png'),
        throwsA(isA<ApiException>()));
    expect(session.result, isNull);
    repo.previewFails = false;
    await session.save(input('Hello'), preview, 'image/png');
    expect(repo.writes, [7]);
    expect(repo.previews, [8, 8]);
    expect(session.result!.id, id);
    expect(session.result!.revision, 8);
    expect(session.result!.easy, isFalse);
  });

  test('a new edit writes the next revision', () async {
    final repo = Repository();
    final session = fullSession(repo);
    await session.prepare();
    await session.save(input('First'), preview, 'image/png');
    await session.save(input('Second'), preview, 'image/png');
    expect(repo.writes, [7, 8]);
    expect(session.result!.revision, 9);
  });

  test('an uncertain design write cannot be replayed', () async {
    final repo = Repository()..writeUncertain = true;
    final session = fullSession(repo);
    await session.prepare();
    expect(session.requiresReopen, isFalse);
    await expectLater(session.save(input('First'), preview, 'image/png'),
        throwsA(isA<ApiException>()));
    expect(session.requiresReopen, isTrue);
    await expectLater(
        session.save(input('First'), preview, 'image/png'),
        throwsA(isA<ApiException>()
            .having((e) => e.kind, 'kind', ApiFailureKind.conflict)));
    expect(repo.writes, [7]);
    expect(session.result, isNull);
  });

  test('closed sessions cannot save', () async {
    final repo = Repository();
    final session = fullSession(repo);
    await session.prepare();
    session.close();
    await expectLater(session.save(input('x'), preview, 'image/png'),
        throwsA(isA<ApiException>()));
    expect(repo.writes, isEmpty);
  });
}
