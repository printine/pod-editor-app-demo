import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pod_editor_app_minimal/app/pod/pod_host.dart';
import 'package:pod_editor_app_minimal/app/pod/pod_repository.dart';

import 'pod_network_test.dart' show PodAdapter, jsonResponse, podApi;

class Bundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(
      Uint8List.fromList(utf8.encode('<html>local</html>')));
}

void main() {
  test('native selection is local, bounded and single-use; SDK uploads it once',
      () async {
    final adapter = PodAdapter((options, bytes) async => jsonResponse(
        {'id': 'photo', 'url': '/api/store/customization-images/photo'}));
    final host = PodHost(
        repository: PodRepository(podApi(adapter)),
        initialData: {'mode': 'full_custom'},
        onSave: (_, __, ___) async {});
    await host.start();
    addTearDown(host.close);
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final bytes = Uint8List.fromList(ascii.encode('LOCAL_IMAGE_BYTES'));
    final old = host.stageSelection(bytes, 'image/png');
    final selected = host.stageSelection(bytes, 'image/png');
    final stale = await (await client.getUrl(old)).close();
    expect(stale.statusCode, 404);
    await stale.drain<void>();
    final cross = await client.getUrl(selected);
    cross.headers.set('origin', 'https://other.test');
    final denied = await cross.close();
    expect(denied.statusCode, 403);
    await denied.drain<void>();
    final local = await (await client.getUrl(selected)).close();
    expect(local.statusCode, 200);
    expect(local.headers.contentType!.mimeType, 'image/png');
    expect(await local.fold<List<int>>([], (all, chunk) => all..addAll(chunk)),
        bytes);
    expect(adapter.requests, isEmpty);
    final replay = await (await client.getUrl(selected)).close();
    expect(replay.statusCode, 404);
    await replay.drain<void>();
    expect(
        () => host.portable({'src': selected.toString()}), throwsA(anything));
    final upload =
        await client.postUrl(host.baseUri.resolve('upload?filename=photo.png'));
    upload.headers.contentType = ContentType('image', 'png');
    upload.add(bytes);
    final response = await upload.close();
    expect(response.statusCode, 200);
    await response.drain<void>();
    expect(adapter.requests, hasLength(1));
    expect(adapter.requests.single.method, 'POST');
    expect(latin1.decode(adapter.bodies.single), contains('LOCAL_IMAGE_BYTES'));
    expect(
        () => host.stageSelection(Uint8List(10 * 1024 * 1024 + 1), 'image/png'),
        throwsA(anything));
  });

  test('library requests follow full-catalog, palette and paged API contracts',
      () async {
    final adapter = PodAdapter((_, __) async => jsonResponse({}));
    final host = PodHost(
        repository: PodRepository(podApi(adapter)),
        initialData: {'mode': 'full_custom'},
        onSave: (_, __, ___) async {});
    await host.start();
    addTearDown(host.close);
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    for (final name in ['colors', 'fonts', 'clipart-categories']) {
      final response =
          await (await client.getUrl(host.baseUri.resolve('library/$name')))
              .close();
      expect(response.statusCode, 200);
      await response.drain<void>();
      expect(adapter.requests.last.uri.path, '/api/v1/editor/$name');
      expect(adapter.requests.last.uri.query, isEmpty);
    }
    for (final name in ['shapes', 'images']) {
      final response = await (await client
              .getUrl(host.baseUri.resolve('library/$name?page=2&pageSize=30')))
          .close();
      expect(response.statusCode, 200);
      await response.drain<void>();
      expect(adapter.requests.last.queryParameters,
          {'page': 2, name == 'images' ? 'pageSize' : 'limit': 30});
    }
  });

  test('only the per-session origin can load the packaged entry or write',
      () async {
    final host = PodHost(
        repository: PodRepository(
            podApi(PodAdapter((_, __) async => jsonResponse({})))),
        initialData: {'mode': 'full_custom'},
        onSave: (_, __, ___) async {},
        assetBundle: Bundle());
    await host.start();
    addTearDown(host.close);
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final response = await (await client.getUrl(host.entryUri)).close();
    expect(response.statusCode, 200);
    // The SDK fetches an embedded SVG spinner when adding images/shapes.
    // Allow that local read without allowing a remote connect destination.
    final policy = response.headers.value('content-security-policy')!;
    final connect = policy
        .split(';')
        .map((part) => part.trim())
        .singleWhere((part) => part.startsWith('connect-src '));
    expect(connect.split(' ').skip(1), contains('data:'));
    expect(connect, isNot(contains('https:')));
    expect(connect, isNot(contains('*')));
    expect(await utf8.decoder.bind(response).join(), '<html>local</html>');
    expect(host.allowsNavigation(host.entryUri.toString()), isTrue);
    expect(host.allowsNavigation(host.baseUri.resolve('context').toString()),
        isFalse);
    final crossSite = await client.postUrl(host.baseUri.resolve('preview'));
    crossSite.headers.set('origin', 'https://other.test');
    crossSite.write('secret');
    final denied = await crossSite.close();
    expect(denied.statusCode, 403);
    await denied.drain<void>();
    final outside =
        await (await client.getUrl(host.baseUri.resolve('../full-editor.html')))
            .close();
    expect(outside.statusCode, 403);
    await outside.drain<void>();
  });

  test(
      'large data channel rejects stale previews and restores portable resources',
      () async {
    var saved = 0;
    Map<String, dynamic>? document;
    final host = PodHost(
        repository: PodRepository(
            podApi(PodAdapter((_, __) async => jsonResponse({})))),
        initialData: {'mode': 'easy_customize'},
        assetBundle: Bundle(),
        onSave: (value, bytes, mime) async {
          saved++;
          document = value;
          expect(bytes.length, 32);
          expect(mime, 'image/png');
        });
    await host.start();
    addTearDown(host.close);
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final local = host.localize({
      'src': '/api/store/customization-images/photo',
      'text': '/api/store/customization-images/photo'
    }) as Map;
    expect(local['text'], '/api/store/customization-images/photo');
    expect(local['src'], startsWith(host.baseUri.toString()));
    final preview = await client.postUrl(host.baseUri.resolve('preview'));
    preview.headers.contentType = ContentType('image', 'png');
    preview.add(Uint8List(32));
    final previewResult =
        jsonDecode(await utf8.decoder.bind(await preview.close()).join());
    Future<int> save(int version) async {
      final request = await client.postUrl(host.baseUri.resolve('save'));
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode({
        'previewId': previewResult['id'],
        'editVersion': version,
        'designData': {
          'front': {
            'objects': [
              {'src': local['src'], 'text': '你好 🌏'}
            ]
          }
        }
      }));
      final response = await request.close();
      await response.drain<void>();
      return response.statusCode;
    }

    host.editVersion = 2;
    host.renderedVersion = 1;
    expect(await save(2), 409);
    expect(saved, 0);
    host.renderedVersion = 2;
    expect(await save(1), 409);
    expect(saved, 0);
    expect(await save(2), 200);
    expect(saved, 1);
    expect(document!['designData']['front']['objects'][0],
        {'src': '/api/store/customization-images/photo', 'text': '你好 🌏'});
  });
}
