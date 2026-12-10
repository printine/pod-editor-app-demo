import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pod_editor_app_minimal/app/pod/pod_font_preview.dart';

void main() {
  test('visible font requests share one pending download and registration',
      () async {
    final bytes = Completer<Uint8List>();
    var reads = 0, registrations = 0;
    final cache =
        PodFontPreviewCache(register: (_, __) async => registrations++);
    Future<Uint8List> read() {
      reads++;
      return bytes.future;
    }

    final one = cache.load('approved-font', read);
    final two = cache.load('approved-font', read);
    expect(identical(one, two), isTrue);
    bytes.complete(Uint8List(4));
    expect(await one, isNotNull);
    expect(await cache.load('approved-font', read), await one);
    expect(reads, 1);
    expect(registrations, 1);
  });

  test('font lifetime budget prevents accumulating engine registrations',
      () async {
    var registrations = 0;
    final cache = PodFontPreviewCache(
        maxFonts: 2, maxBytes: 6, register: (_, __) async => registrations++);
    expect(await cache.load('font1', () async => Uint8List(3)), isNotNull);
    expect(await cache.load('font2', () async => Uint8List(3)), isNotNull);
    expect(
        await cache.load(
            'font3', () async => throw StateError('must not fetch')),
        isNull);
    expect(registrations, 2);
    final oversized = PodFontPreviewCache(
        maxBytes: 2, register: (_, __) async => registrations++);
    expect(await oversized.load('large', () async => Uint8List(3)), isNull);
    expect(registrations, 2);
  });

  test('font failures remain optional and can retry when reopened', () async {
    final cache = PodFontPreviewCache(register: (_, __) async {});
    expect(await cache.load('font', () async => throw StateError('offline')),
        isNull);
    expect(await cache.load('font', () async => Uint8List(3)), isNotNull);
  });
}
