import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pod_editor_app_minimal/app/config.dart';
import 'package:pod_editor_app_minimal/app/network/api_client.dart';
import 'package:pod_editor_app_minimal/app/network/api_exception.dart';
import 'package:pod_editor_app_minimal/app/pod/pod_repository.dart';

class PodAdapter implements HttpClientAdapter {
  PodAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions, Uint8List) handler;
  final requests = <RequestOptions>[];
  final bodies = <Uint8List>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? stream,
      Future<void>? cancel) async {
    final bytes = BytesBuilder();
    if (stream != null)
      await for (final chunk in stream) {
        bytes.add(chunk);
      }
    final body = bytes.takeBytes();
    requests.add(options);
    bodies.add(body);
    return handler(options, body);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody jsonResponse(Object value, {int status = 200}) =>
    ResponseBody.fromString(jsonEncode(value), status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType]
    });

ApiClient podApi(PodAdapter adapter) => ApiClient(
    config: AppConfig(Uri.parse('https://shop.test')),
    dio: Dio()..httpClientAdapter = adapter);

void main() {
  test('design PUT preserves Unicode, geometry and baseRevision in gzip',
      () async {
    final adapter = PodAdapter((options, bytes) async {
      expect(options.method, 'PUT');
      expect(options.queryParameters['response'], 'summary');
      expect(options.headers['content-encoding'], 'gzip');
      expect(options.headers['x-printine-request'], '1');
      final body = jsonDecode(utf8.decode(gzip.decode(bytes)));
      expect(body['baseRevision'], 4);
      expect(body['designData']['front']['objects'][0], {
        'text': '你好 🌏',
        'scaleX': -1.25,
        'path': [
          ['M', 1.2, 9.8]
        ]
      });
      return jsonResponse(
          {'id': 'cd_00000000-0000-4000-8000-000000000000', 'revision': 5});
    });
    await PodRepository(podApi(adapter))
        .saveDraft('cd_00000000-0000-4000-8000-000000000000', 4, 'sku', {
      'front': {
        'objects': [
          {
            'text': '你好 🌏',
            'scaleX': -1.25,
            'path': [
              ['M', 1.2, 9.8]
            ]
          }
        ]
      },
    });
  });

  test('preview upload sends raw bytes tied to the acknowledged revision',
      () async {
    final bytes = Uint8List.fromList(List.filled(32, 1));
    final adapter = PodAdapter((options, body) async {
      expect(options.queryParameters, {'revision': 8});
      expect(options.contentType, 'image/png');
      expect(body, bytes);
      return jsonResponse({'previewUrl': '${options.path}?revision=8'});
    });
    await PodRepository(podApi(adapter)).savePreview(
        'cd_00000000-0000-4000-8000-000000000000', 8, bytes, 'image/png',
        easy: false);
  });

  test('photo upload is multipart with the exact file bytes', () async {
    final adapter = PodAdapter((options, body) async {
      expect(options.contentType, startsWith('multipart/form-data; boundary='));
      final raw = latin1.decode(body);
      expect(raw, contains('name="image"'));
      expect(raw, contains('filename="photo.png"'));
      expect(raw, contains('content-type: image/png'));
      expect(raw, contains('PNG_BYTES'));
      return jsonResponse(
          {'id': 'image', 'url': '/api/store/customization-images/image'},
          status: 201);
    });
    await PodRepository(podApi(adapter)).upload(
        Uint8List.fromList(ascii.encode('PNG_BYTES')),
        'photo.png',
        'image/png');
    expect(adapter.requests, hasLength(1));
  });

  test(
      'private resource reads reject foreign origins, arbitrary paths and redirects',
      () async {
    final adapter = PodAdapter(
        (options, _) async => ResponseBody.fromString('', 302, headers: {
              'location': ['https://other.test/private']
            }));
    final api = podApi(adapter);
    for (final path in [
      'https://other.test/api/store/customization-images/image',
      'https://other.test/api/store/product-media/product/front',
      '/api/store/account/me',
      '/api/store/customizations/cd_00000000-0000-4000-8000-000000000000/preview?access_token=bad'
    ]) {
      await expectLater(api.getPodResource(path), throwsA(isA<ApiException>()));
    }
    expect(adapter.requests, isEmpty);
    await expectLater(
        api.getPodResource('/api/store/customization-images/image'),
        throwsA(isA<ApiException>()));
    expect(adapter.requests.single.followRedirects, isFalse);
  });

  test(
      'approved product photographs use the bounded same-origin resource reader',
      () async {
    final bytes = Uint8List(40);
    final adapter = PodAdapter(
        (_, __) async => ResponseBody.fromBytes(bytes, 200, headers: {
              Headers.contentTypeHeader: ['image/webp']
            }));
    final resource = await podApi(adapter)
        .getPodResource('/api/store/product-media/product/front');
    expect(resource.bytes, bytes);
    expect(resource.mimeType, 'image/webp');
    expect(adapter.requests.single.uri.path,
        '/api/store/product-media/product/front');
    expect(adapter.requests.single.followRedirects, isFalse);
    await expectLater(
        podApi(adapter).getPodResource('/api/store/product-media/product/front',
            maximumBytes: 8),
        throwsA(isA<ApiException>()));
  });

  test('image resource rejects HTML and bounds a streamed response', () async {
    final html = PodAdapter((_, __) async =>
        ResponseBody.fromString('private error', 200, headers: {
          Headers.contentTypeHeader: ['text/html']
        }));
    await expectLater(
        podApi(html).getPodResource('/api/store/customization-images/image'),
        throwsA(isA<ApiException>()));
    final large = PodAdapter((_, __) async => ResponseBody(
            Stream.fromIterable([Uint8List(25 * 1024 * 1024), Uint8List(1)]),
            200,
            headers: {
              Headers.contentTypeHeader: ['image/png']
            }));
    await expectLater(
        podApi(large).getPodResource('/api/store/customization-images/image'),
        throwsA(isA<ApiException>().having(
            (error) => error.kind, 'kind', ApiFailureKind.payloadTooLarge)));
  });
}
