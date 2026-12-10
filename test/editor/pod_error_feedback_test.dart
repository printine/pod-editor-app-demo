import 'package:flutter_test/flutter_test.dart';
import 'package:pod_editor_app_minimal/app/editor/pod_error_feedback.dart';

void main() {
  test('SDK callbacks and rejected Promises produce one localized error toast',
      () {
    var now = DateTime.utc(2026, 10, 27);
    final messages = <String>[];
    final feedback = PodErrorFeedback(messages.add, now: () => now);
    feedback.report('network');
    feedback.report('network');
    expect(messages, hasLength(1));
    now = now.add(const Duration(seconds: 3));
    feedback.report('network');
    expect(messages, hasLength(2));
    feedback.reset();
    feedback.report('network');
    expect(messages, hasLength(3));
  });

  test('different errors stay visible, unknown SDK messages are not exposed',
      () {
    final messages = <String>[];
    final feedback = PodErrorFeedback(messages.add);
    feedback.report('payloadTooLarge');
    feedback.report('unsupportedMedia');
    feedback.report('internal failure with private request details');
    feedback.report('another internal SDK stack');
    expect(messages, hasLength(3));
    expect(messages[0], contains('10 MB'));
    expect(messages[1], contains('JPG, PNG or WebP'));
    expect(messages[2], 'Could not complete this step. Please try again.');
  });

  test('operation timeouts and startup failures have different recovery text',
      () {
    expect(podErrorText('timeout'), contains('This step'));
    expect(podErrorText('timeout', startupFailure: true), contains('load'));
    expect(podErrorText('saveUncertain'), contains('Reopen the editor'));
    expect(podErrorText('upload'), contains('upload this photo'));
  });

  test('messages explain upload limits and save recovery', () {
    expect(podErrorText('payloadTooLarge'), contains('10 MB'));
    expect(podErrorText('saveUncertain'), contains('Reopen the editor'));
    expect(podErrorText('preview'), contains('another product view'));
  });
  test('startup and network failures also use the shared toast channel', () {
    final messages = <String>[];
    final feedback = PodErrorFeedback(messages.add);
    feedback.report('timeout', startupFailure: true);
    feedback.report('timeout', startupFailure: true);
    feedback.report('network');
    expect(messages, hasLength(2));
    expect(messages.first, contains('load'));
    expect(messages.last, contains('Could not connect'));
  });
}
