/// Deduplicate SDK callbacks and rejected Promises from the same operation.
class PodErrorFeedback {
  PodErrorFeedback(this._show, {DateTime Function()? now})
      : _now = now ?? DateTime.now;
  final void Function(String) _show;
  final DateTime Function() _now;
  String? _previous;
  DateTime? _shownAt;

  void reset() {
    _previous = null;
    _shownAt = null;
  }

  void report(String? code, {bool startupFailure = false}) {
    final message = podErrorText(code, startupFailure: startupFailure);
    final time = _now();
    if (_previous == message &&
        _shownAt != null &&
        time.difference(_shownAt!) < const Duration(seconds: 2)) return;
    _previous = message;
    _shownAt = time;
    _show(message);
  }
}

String podErrorText(String? code, {bool startupFailure = false}) =>
    switch (code) {
      'upload' => 'Could not upload this photo. Please try again.',
      'saveUncertain' =>
        'The save result could not be confirmed. Reopen the editor before saving again.',
      'preview' => 'Could not load this view. Try another product view.',
      'unsupportedMedia' => 'Choose a JPG, PNG or WebP image.',
      'payloadTooLarge' =>
        'The file is too large. Photos must be 10 MB or smaller.',
      'conflict' when startupFailure =>
        'This design or specification is unavailable. Reopen the product to continue.',
      'conflict' => 'The design changed. Reopen the editor before saving.',
      'unauthorized' =>
        'Your session expired. Sign in again to open the designer.',
      'forbidden' =>
        'Access to the designer was denied. Please try again later.',
      'notFound' => 'This design or product template is unavailable.',
      'timeout' when startupFailure =>
        'The designer took too long to load. Please retry.',
      'timeout' => 'This step took too long. Please try again.',
      'invalidResponse' when startupFailure =>
        'The product design setup could not be loaded. Please retry.',
      'invalidResponse' =>
        'The editor could not process this content. Please try again.',
      'network' =>
        'Could not connect to the design service. Check your connection and try again.',
      'server' =>
        'The design service is temporarily unavailable. Please retry later.',
      _ => 'Could not complete this step. Please try again.',
    };
