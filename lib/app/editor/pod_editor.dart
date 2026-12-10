import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../catalog.dart';
import '../network/api_client.dart';
import '../network/api_exception.dart';
import '../pod/pod_host.dart';
import '../pod/pod_font_preview.dart';
import '../pod/pod_repository.dart';
import '../pod/pod_session.dart';
import '../ui/ui.dart';
import 'easy_customization_panel.dart';
import 'easy_preview_swipe.dart';
import 'pod_error_feedback.dart';
import 'easy_customization_skeleton.dart';
import 'pod_editor_loading.dart';

typedef PodSaveAction = Future<PodDesign?> Function();
typedef EasyPreviewBuilder = Widget Function(bool compact);

/// Full Custom: a full-screen page with the SDK's `PrintineDesigner`.
/// It closes with the saved [PodDesign], or null when the shopper leaves.
class PodEditorPage extends StatelessWidget {
  const PodEditorPage(
      {super.key, required this.product, required this.variantId});
  final ProductSummary product;
  final String variantId;
  @override
  Widget build(BuildContext context) => PodEditorSurface(
      product: product, variantId: variantId, fullScreen: true);
}

/// The editor for one product variant.
///
/// [fullScreen] (Full Custom): the WebView shows the whole designer, which has
/// its own toolbar and Done button.
/// Otherwise (semi-custom): the WebView only renders the preview. The form is
/// native Flutter (EasyCustomizationPanel) and sends each change to the page.
/// The owning page gets a save action through [onSaveReady]; it is null while
/// saving is not possible.
class PodEditorSurface extends StatefulWidget {
  const PodEditorSurface(
      {super.key,
      required this.product,
      required this.variantId,
      this.fullScreen = false,
      this.onSaveReady,
      this.easyLayout});
  final ProductSummary product;
  final String variantId;
  final bool fullScreen;
  final ValueChanged<PodSaveAction?>? onSaveReady;
  final Widget Function(EasyPreviewBuilder preview, Widget controls,
      bool edited, double previewHeight)? easyLayout;
  @override
  State<PodEditorSurface> createState() => _PodEditorSurfaceState();
}

class _PodEditorSurfaceState extends State<PodEditorSurface> {
  final _inputs = <String, TextEditingController>{};
  late final _errorFeedback = PodErrorFeedback(AppNotice.error);
  PodSession? _session;
  PodHost? _host;
  WebViewController? _web;
  Completer<bool>? _saveResult;
  Timer? _loadTimer;
  int _generation = 0;
  bool _loading = true, _ready = false, _saving = false, _uploading = false;
  bool _sdkUploading = false;
  bool get _imageBusy => _uploading || _sdkUploading;
  bool _allowPop = false, _confirmingClose = false;
  String? _error, _modelVariantId;
  String? _uploadingField;
  bool _startupFailure = false;
  bool _fullLoadingPainted = false;
  bool _fullAwaitPaint = false;
  int _fullLoadingStartedAt = DateTime.now().millisecondsSinceEpoch;
  List<Map<String, dynamic>> _fields = [];
  List<Map<String, dynamic>> _modelVariants = [];
  List<Map<String, dynamic>> _views = [];
  int _viewIndex = 0;
  bool _viewBridgeReady = false;
  bool _pagedPreview = false;
  bool _openingPreview = false;

  /// The element being moved, if any. While moving, the preview is the
  /// SDK's interaction surface and the form is disabled.
  String? _movingField;
  bool _moveChanged = false, _readyBeforeMove = false;
  final _galleryKey = GlobalKey();

  /// Background color rules sent by the page: enabled, free, presets, value.
  Map<String, dynamic>? _background;
  bool get _easy => !widget.fullScreen;

  /// Semi-custom only: the live preview is not up yet, so skeletons stand in.
  bool get _previewLoading => _easy && !_viewBridgeReady && !_startupFailure;

  /// Before the views are known, keep room for a thumbnail row: most products
  /// have several views, and the form below should not jump when they come.
  bool get _showThumbnails =>
      _views.length > 1 || (_views.isEmpty && _previewLoading);

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void didUpdateWidget(covariant PodEditorSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.variantId != widget.variantId ||
        oldWidget.product.id != widget.product.id) {
      _modelVariantId = null;
      unawaited(_start());
    }
  }

  void _invalidate() {
    _ready = false;
    widget.onSaveReady?.call(null);
  }

  void _syncSaveAction() {
    final allowed = !_saving &&
        !_imageBusy &&
        _ready &&
        _session?.requiresReopen != true &&
        (_modelVariants.isEmpty || _modelVariantId != null);
    widget.onSaveReady?.call(allowed ? _save : null);
  }

  Future<void> _start() async {
    final generation = ++_generation;
    _loadTimer?.cancel();
    _errorFeedback.reset();
    _session?.close();
    await _host?.close();
    if (!mounted || generation != _generation) return;
    _host = null;
    _invalidate();
    for (final input in _inputs.values) {
      input.dispose();
    }
    _inputs.clear();
    if (!mounted || generation != _generation) return;
    setState(() {
      _loading = true;
      _saving = false;
      _error = null;
      _sdkUploading = false;
      _uploading = false;
      _uploadingField = null;
      _startupFailure = false;
      _fullLoadingPainted = false;
      _fullAwaitPaint = false;
      _fullLoadingStartedAt = DateTime.now().millisecondsSinceEpoch;
      _fields = [];
      _web = null;
      _viewIndex = 0;
      _views = [];
      _viewBridgeReady = false;
      _pagedPreview = false;
    });
    final repository = PodRepository(Get.find<ApiClient>());
    final session = PodSession(
        repository: repository,
        productId: widget.product.id,
        variantId: widget.variantId,
        easy: _easy,
        locale: 'en-US');
    _session = session;
    var stage = 'prepare';
    try {
      var initial = await session.prepare(modelVariantId: _modelVariantId);
      if (!mounted || generation != _generation) {
        session.close();
        return;
      }
      final context = session.context!;
      _modelVariants = ((context['model'] as Map?)?['variants'] as List? ?? [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      if (_easy && _modelVariantId == null && _modelVariants.isNotEmpty) {
        final sourceId = (context['store'] as Map?)?['sourceVariantId'];
        // Use an explicit server SKU binding, or the sole Model choice. Never
        // invent a Model binding from a store SKU ID or similarly named option.
        final selected = sourceId is String &&
                _modelVariants.any((row) => row['id'] == sourceId)
            ? sourceId
            : _modelVariants.length == 1
                ? _modelVariants.single['id'] as String?
                : null;
        if (selected != null) {
          _modelVariantId = selected;
          initial = await session.prepare(modelVariantId: selected);
        }
      }
      if (!mounted || generation != _generation) {
        session.close();
        return;
      }
      _views = (session.context!['previewViews'] as List? ?? [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      if (!_easy)
        initial = {...initial, 'loadingStartedAt': _fullLoadingStartedAt};
      final host = PodHost(
          repository: repository,
          initialData: initial,
          onSave: (data, bytes, mime) {
            if (_imageBusy) throw const ApiException(ApiFailureKind.conflict);
            return session.save(data, bytes, mime);
          });
      _host = host;
      stage = 'host';
      await host.start();
      if (!mounted || generation != _generation) {
        await host.close();
        return;
      }
      stage = 'webview';
      final web = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(_easy ? Colors.transparent : Colors.white);
      await web.addJavaScriptChannel('Printine', onMessageReceived: (message) {
        if (mounted && generation == _generation) _message(message.message);
      });
      await web.setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) =>
            request.isMainFrame && host.allowsNavigation(request.url)
                ? NavigationDecision.navigate
                : NavigationDecision.prevent,
        onWebResourceError: (error) {
          if (mounted &&
              generation == _generation &&
              error.isForMainFrame == true) {
            _invalidate();
            setState(() {
              _error = 'network';
              _startupFailure = true;
              _loading = false;
            });
            _errorFeedback.report('network', startupFailure: true);
            _syncSaveAction();
          }
        },
      ));
      if (!mounted || generation != _generation) {
        await host.close();
        return;
      }
      setState(() {
        _web = web;
      });
      _loadTimer = Timer(const Duration(seconds: 60), () {
        if (!mounted ||
            generation != _generation ||
            _startupFailure ||
            (!_loading && !_fullAwaitPaint)) return;
        _invalidate();
        setState(() {
          _loading = false;
          _error = 'timeout';
          _startupFailure = true;
        });
        _errorFeedback.report('timeout', startupFailure: true);
        _syncSaveAction();
      });
      await web.loadRequest(host.entryUri);
    } catch (error) {
      if (!mounted || generation != _generation) return;
      final failedStage = stage == 'prepare' ? session.preparationStage : stage;
      if (error is ApiException) {
        debugPrint('POD start: $failedStage, '
            '${error.kind.name}, status=${error.statusCode}');
      } else {
        debugPrint('POD start: $failedStage, ${error.runtimeType}');
      }
      setState(() {
        _loading = false;
        _startupFailure = true;
        _error = error is ApiException ? error.kind.name : 'invalidResponse';
      });
      _errorFeedback.report(_error, startupFailure: true);
      if (stage != 'prepare') _syncSaveAction();
    }
  }

  void _message(String raw) {
    if (raw.length > 64 * 1024 || _host == null) return;
    try {
      final message = jsonDecode(raw);
      if (message is! Map ||
          message['schemaVersion'] != 1 ||
          message['sessionId'] != _host!.sessionId ||
          message['payload'] is! Map) return;
      final payload = Map<String, dynamic>.from(message['payload']);
      switch (message['type']) {
        case 'editor.loadingReady':
          if (_easy) return;
          setState(() {
            _fullLoadingPainted = true;
            _fullAwaitPaint = false;
          });
          if (!_loading) _loadTimer?.cancel();
        case 'preview.bridgeReady':
          if (!_easy) return;
          setState(() {
            _viewBridgeReady = true;
            _pagedPreview = payload['paging'] == true;
          });
          unawaited(_sendView());
        case 'preview.viewChanged':
          final index = payload['index'];
          if (!_easy || index is! int || index < 0 || index >= _views.length)
            return;
          setState(() => _viewIndex = index);
        case 'editor.ready':
          if (_easy || payload['loadingHandoff'] != true || _fullLoadingPainted)
            _loadTimer?.cancel();
          setState(() {
            _loading = false;
            _startupFailure = false;
            _fullAwaitPaint = !_easy &&
                payload['loadingHandoff'] == true &&
                !_fullLoadingPainted;
            if (!_easy && payload['loadingHandoff'] != true)
              _fullLoadingPainted = true;
          });
        case 'editor.fields':
          final rows = payload['fields'];
          if (!_easy || rows is! List || rows.length > 100) return;
          final parsed = rows
              .whereType<Map>()
              .map((row) => Map<String, dynamic>.from(row))
              .toList();
          if (parsed.any((row) =>
              row['id'] is! String ||
              row['label'] is! String ||
              !const ['text', 'image'].contains(row['type']))) return;
          for (final field in parsed) {
            _inputs.putIfAbsent(
                field['id'],
                () => TextEditingController(
                    text: field['value'] as String? ?? ''));
          }
          final background = payload['background'];
          setState(() {
            _fields = parsed;
            _background = background is Map && background['enabled'] == true
                ? Map<String, dynamic>.from(background)
                : null;
          });
        case 'move.changed':
          if (_movingField != null) setState(() => _moveChanged = true);
        case 'preview.rendered':
          final version = message['editVersion'];
          if (!_easy || version != _host!.editVersion) return;
          _previewReady(version);
        case 'editor.progress':
          if (payload['saving'] is! bool) return;
          setState(() => _saving = payload['saving']);
        case 'preview.error':
          if (!_easy) return;
          _operationError('preview');
        case 'editor.uploading':
          if (payload['active'] is! bool) return;
          setState(() {
            _sdkUploading = payload['active'];
            if (_sdkUploading) _error = null;
          });
          _syncSaveAction();
        case 'editor.error':
          _movingField = null;
          final duringLoad = _loading || (!_easy && _fullAwaitPaint);
          if (payload['saveFailure'] != true) _invalidate();
          setState(() {
            _loading = false;
            _saving = false;
            _error = _session?.requiresReopen == true
                ? 'saveUncertain'
                : payload['code'] as String? ?? 'unknown';
            _startupFailure = _startupFailure || duringLoad;
          });
          _errorFeedback.report(_error, startupFailure: _startupFailure);
          if (_saveResult?.isCompleted == false) _saveResult!.complete(false);
          _saveResult = null;
          _syncSaveAction();
        case 'editor.saved':
          _saveResult?.complete(true);
          _saveResult = null;
          if (widget.fullScreen) _leave(true);
        case 'editor.cancelled':
          // The SDK already presented its own close confirmation.
          if (!_saving && !_imageBusy && widget.fullScreen) _leave(false);
        case 'editor.pickImage':
          unawaited(_pickImage(requestId: payload['requestId'] as String?));
      }
    } catch (_) {/* malformed or stale messages cannot change native state */}
  }

  void _previewReady(int version) {
    // Old, already-open hosts have no explicit bridge-ready notification.
    if (!_viewBridgeReady) {
      _viewBridgeReady = true;
      unawaited(_sendView());
    }
    _host!.renderedVersion = version;
    _loadTimer?.cancel();
    setState(() {
      _loading = false;
      _ready = true;
      _error = null;
      _startupFailure = false;
    });
    _syncSaveAction();
  }

  /// Semi-custom save: the page renders the preview, then posts it with the
  /// design to PodHost, which calls [PodSession.save].
  Future<PodDesign?> _save() async {
    if (!_ready || _saving || _imageBusy || _web == null || _saveResult != null)
      return null;
    _saveResult = Completer<bool>();
    final generation = _generation;
    final future = _saveResult!.future;
    setState(() {
      _saving = true;
    });
    try {
      await _web!.runJavaScript('window.PrintineHost?.save()');
      final saved =
          await future.timeout(const Duration(seconds: 90), onTimeout: () {
        if (generation == _generation) _operationError('timeout');
        return false;
      });
      return saved ? _session?.result : null;
    } catch (error) {
      if (generation == _generation)
        _operationError(
            error is ApiException ? error.kind.name : 'invalidResponse');
      return null;
    } finally {
      _saveResult = null;
      if (mounted)
        setState(() {
          _saving = false;
        });
    }
  }

  void _leave(bool saved) {
    if (!mounted) return;
    setState(() {
      _allowPop = true;
    });
    final result = saved ? _session?.result : null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Get.back(result: result);
    });
  }

  Future<void> _confirmClose() async {
    if (_saving || _imageBusy || _confirmingClose) return;
    _confirmingClose = true;
    final close = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: Text('Close designer?'),
                content: Text('Changes that have not been saved will be lost.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text('Keep editing')),
                  TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: Text('Close'))
                ]));
    _confirmingClose = false;
    if (close == true) _leave(false);
  }

  Future<void> _update(String id, Map<String, dynamic> patch) async {
    if (!mounted || _web == null || _host == null || _saving) return;
    final matches = _fields.where((field) => field['id'] == id);
    if (matches.isEmpty) return;
    final field = matches.first;
    if (patch['text'] != null &&
            _host!.editVersion == 0 &&
            patch['text'] == field['value'] ||
        patch['imageUrl'] != null && patch['imageUrl'] == field['value'] ||
        patch['font'] != null && patch['font'] == field['fontIndex'] ||
        patch['color'] != null &&
            '${patch['color']}'.toLowerCase() ==
                '${field['fill']}'.toLowerCase()) return;
    final generation = _generation;
    _invalidate();
    final version = ++_host!.editVersion;
    setState(() {
      _error = null;
      for (final field in _fields.where((field) => field['id'] == id)) {
        if (patch['text'] != null) field['value'] = patch['text'];
        if (patch['color'] != null) field['fill'] = patch['color'];
        if (patch['font'] is int) {
          final fonts = field['fonts'] as List? ?? [];
          final index = patch['font'] as int;
          if (index >= 0 && index < fonts.length) {
            field['fontIndex'] = index;
            for (final key in [
              'fontFamily',
              'fontWeight',
              'fontStyle',
              'fontPath'
            ]) {
              field[key] = fonts[index]['patch'][key];
            }
          }
        }
        if (patch['imageUrl'] != null) field['value'] = patch['imageUrl'];
      }
    });
    try {
      await _web!.runJavaScript(
          'window.PrintineHost?.updateFields(${jsonEncode({
            'schemaVersion': 1,
            'editVersion': version,
            'id': id,
            ...patch
          })})');
    } catch (_) {
      if (generation == _generation) _operationError('invalidResponse');
    }
  }

  /// Opens the SDK's move surface for one element, in place of the preview.
  Future<void> _startMove(String id) async {
    if (_web == null || _host == null || _saving || _imageBusy) return;
    if (_movingField != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _readyBeforeMove = _ready;
    _invalidate();
    setState(() {
      _movingField = id;
      _moveChanged = false;
    });
    final gallery = _galleryKey.currentContext;
    if (gallery != null) {
      unawaited(Scrollable.ensureVisible(gallery,
          duration: const Duration(milliseconds: 250), curve: Curves.easeOut));
    }
    try {
      await _web!.runJavaScript('window.PrintineHost?.startMove(${jsonEncode({
            'schemaVersion': 1,
            'id': id
          })})');
    } catch (_) {
      _operationError('invalidResponse');
    }
  }

  /// Done: a moved element becomes a new edit version, rendered once. If
  /// nothing moved, the preview and save state stay as they were.
  Future<void> _finishMove() async {
    if (_movingField == null || _web == null || _host == null) return;
    final changed = _moveChanged;
    final version = changed ? ++_host!.editVersion : null;
    setState(() {
      _movingField = null;
      _moveChanged = false;
      _error = null;
    });
    if (!changed && _readyBeforeMove) {
      _ready = true;
      _syncSaveAction();
    }
    try {
      await _web!.runJavaScript('window.PrintineHost?.endMove(${jsonEncode({
            'schemaVersion': 1,
            if (version != null) 'editVersion': version
          })})');
    } catch (_) {
      _operationError('invalidResponse');
    }
  }

  /// Sets the background color of every print area ('' for none).
  Future<void> _setBackground(String color) async {
    final background = _background;
    if (background == null || _web == null || _host == null || _saving) return;
    if ('${background['value']}'.toLowerCase() == color.toLowerCase()) return;
    final generation = _generation;
    _invalidate();
    final version = ++_host!.editVersion;
    setState(() {
      _error = null;
      background['value'] = color;
    });
    try {
      await _web!.runJavaScript(
          'window.PrintineHost?.updateFields(${jsonEncode({
            'schemaVersion': 1,
            'editVersion': version,
            'background': color
          })})');
    } catch (_) {
      if (generation == _generation) _operationError('invalidResponse');
    }
  }

  Future<void> _pickImage({String? fieldId, String? requestId}) async {
    if (_imageBusy || _saving || _host == null) return;
    final generation = _generation, host = _host!;
    var handedToEditor = false;
    setState(() {
      _uploading = true;
      _uploadingField = fieldId;
      _error = null;
    });
    widget.onSaveReady?.call(null);
    try {
      final image = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (image == null || !mounted || generation != _generation) return;
      if (await image.length() > 10 * 1024 * 1024)
        throw const FormatException('payloadTooLarge');
      final bytes = await image.readAsBytes();
      final mime = bytes.length >= 12 &&
              bytes[0] == 0x89 &&
              bytes[1] == 0x50 &&
              bytes[2] == 0x4e &&
              bytes[3] == 0x47
          ? 'image/png'
          : bytes.length >= 3 &&
                  bytes[0] == 0xff &&
                  bytes[1] == 0xd8 &&
                  bytes[2] == 0xff
              ? 'image/jpeg'
              : bytes.length >= 12 &&
                      ascii.decode(bytes.sublist(0, 4), allowInvalid: true) ==
                          'RIFF' &&
                      ascii.decode(bytes.sublist(8, 12), allowInvalid: true) ==
                          'WEBP'
                  ? 'image/webp'
                  : null;
      if (mime == null) throw const FormatException('unsupportedMedia');
      if (fieldId != null) {
        final result = await host.repository
            .upload(bytes, image.name, mime, cancelToken: host.cancelToken);
        if (!mounted || generation != _generation) return;
        final localized = host.localize(result) as Map;
        await _update(fieldId, {'imageUrl': localized['url']});
      } else {
        final selected = host.stageSelection(bytes, mime);
        await _web?.runJavaScript('window.PrintineHost?.picked(${jsonEncode({
              'requestId': requestId,
              'url': selected.toString(),
              'name': image.name
            })})');
        handedToEditor = true;
      }
    } catch (error) {
      if (mounted && generation == _generation) {
        _operationError(error is FormatException
            ? error.message
            : error is ApiException
                ? error.kind.name
                : 'upload');
      }
    } finally {
      if (mounted && generation == _generation) {
        if (requestId != null && !handedToEditor) {
          await _web
              ?.runJavaScript('window.PrintineHost?.picked(${jsonEncode({
                    'requestId': requestId,
                    'cancelled': true
                  })})')
              .catchError((Object _) {});
        }
        setState(() {
          _uploading = false;
          _uploadingField = null;
        });
        _syncSaveAction();
      }
    }
  }

  void _operationError(String code) {
    if (!mounted) return;
    final effective = _session?.requiresReopen == true ? 'saveUncertain' : code;
    setState(() {
      _error = effective;
    });
    _errorFeedback.report(effective);
  }

  Future<String?> _loadFontPreview(Map font) async {
    final host = _host;
    final path = (font['patch'] as Map?)?['fontPath'];
    if (host == null || path is! String || path.isEmpty) return null;
    try {
      final portable = host.portable({'fontPath': path}) as Map;
      final source = portable['fontPath'] as String;
      return await PodFontPreviewCache.shared.load(source, () async {
        final resource = await Get.find<ApiClient>().getPodResource(source,
            cancelToken: host.cancelToken, maximumBytes: 8 * 1024 * 1024);
        return resource.bytes;
      });
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = SizedBox(
        child: Stack(children: [
      if (_web != null)
        Positioned.fill(
            child: WebViewWidget(
                controller: _web!,
                // While moving, every gesture belongs to the move surface,
                // so the page does not scroll under the finger.
                gestureRecognizers: _movingField != null
                    ? {
                        Factory<OneSequenceGestureRecognizer>(
                            () => EagerGestureRecognizer()),
                      }
                    : _easy && _pagedPreview
                        ? {
                            Factory<OneSequenceGestureRecognizer>(
                                () => HorizontalDragGestureRecognizer()),
                          }
                        : const <Factory<OneSequenceGestureRecognizer>>{})),
      // Until the live preview is ready: a pulsing block, covered by the
      // product photo as soon as that has downloaded.
      if (_previewLoading)
        const Positioned.fill(
            child: IgnorePointer(child: EasyPreviewSkeleton())),
      if (_easy && !_viewBridgeReady && widget.product.imageUrl != null)
        Positioned.fill(
            child: IgnorePointer(
                child: Image.network(widget.product.imageUrl!,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink()))),
      if (!_easy &&
          !_fullLoadingPainted &&
          !_startupFailure &&
          (_loading || _fullAwaitPaint))
        Positioned.fill(
            child: PodEditorLoading(startedAt: _fullLoadingStartedAt)),
    ]));
    if (widget.fullScreen)
      return PopScope<PodDesign?>(
          canPop: _allowPop,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) unawaited(_confirmClose());
          },
          child: Scaffold(
              // White, to run into the editor's own white toolbar.
              appBar: AppBar(
                  title: const Text('Full Custom'),
                  backgroundColor: AppColors.paper),
              body: SafeArea(
                  child: Column(children: [
                if (_saving)
                  const LinearProgressIndicator(
                      minHeight: 2, color: AppColors.brand),
                Expanded(child: preview)
              ]))));
    Widget gallery(bool compact) => _easyGallery(preview, compact: compact);
    final controls =
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // A single Model variant is chosen automatically; offer a choice only
      // when there are several.
      if (_modelVariants.length > 1)
        Padding(
            padding: EdgeInsets.fromLTRB(20.w, 24.h, 20.w, 0),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('SIZE',
                  style: TextStyle(
                      fontSize: 12.sp,
                      color: AppColors.faint,
                      letterSpacing: .7,
                      fontWeight: FontWeight.w700)),
              SizedBox(height: 10.h),
              Wrap(spacing: 8.w, runSpacing: 8.h, children: [
                for (final row in _modelVariants)
                  ChoiceChip(
                      label: Text('${row['name'] ?? row['id']}'),
                      selected: _modelVariantId == row['id'],
                      showCheckmark: false,
                      selectedColor: AppColors.brand,
                      backgroundColor: Colors.white,
                      labelStyle: TextStyle(
                          fontSize: 13.sp,
                          color: _modelVariantId == row['id']
                              ? Colors.white
                              : AppColors.ink),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10.r)),
                      side: const BorderSide(color: AppColors.line),
                      onSelected: _saving || _imageBusy
                          ? null
                          : (_) {
                              if (_modelVariantId == row['id']) return;
                              _modelVariantId = row['id'];
                              unawaited(_start());
                            }),
              ]),
            ])),
      if (_ready || _fields.isNotEmpty)
        EasyCustomizationPanel(
            fields: _fields,
            inputs: _inputs,
            areaNames: {
              for (final area
                  in (_session?.context?['printAreas'] as List? ?? [])
                      .whereType<Map>())
                if (area['id'] is String)
                  area['id'] as String: '${area['name'] ?? ''}',
            },
            disabled: _saving || _imageBusy || _movingField != null,
            uploadingField: _uploadingField,
            loadFont: _loadFontPreview,
            background: _background,
            onBackground: (color) => unawaited(_setBackground(color)),
            onMove: (id) => unawaited(_startMove(id)),
            onPatch: (id, patch) => unawaited(_update(id, patch)),
            onPickImage: (id) => unawaited(_pickImage(fieldId: id)))
      else if (!_startupFailure)
        const EasyCustomizationSkeleton(),
    ]);
    return LayoutBuilder(builder: (context, constraints) {
      // An edge-to-edge square preview, plus the thumbnail row.
      final height = constraints.maxWidth + (_showThumbnails ? 88 : 0);
      return widget.easyLayout?.call(gallery, controls,
              _web != null && (_host?.editVersion ?? 0) > 0, height) ??
          Column(children: [
            SizedBox(height: height, child: gallery(false)),
            controls
          ]);
    });
  }

  void _selectView(int index) {
    if (_saving ||
        _imageBusy ||
        _movingField != null ||
        index < 0 ||
        index >= _views.length) return;
    setState(() {
      _viewIndex = index;
      if (_error == 'preview') _error = null;
    });
    unawaited(_sendView());
  }

  Future<void> _sendView() async {
    if ((!_viewBridgeReady && !_ready) || _web == null) return;
    final generation = _generation;
    try {
      await _web!.runJavaScript('window.PrintineHost?.changeView($_viewIndex)');
    } catch (_) {
      if (mounted && generation == _generation) _operationError('preview');
    }
  }

  Future<void> _openEasyPreview() async {
    if (_openingPreview || _web == null) return;
    _openingPreview = true;
    final generation = _generation;
    try {
      var result = await _web!.runJavaScriptReturningResult('''
        (() => {
          try {
            const strip = document.querySelector('.easy-preview-pages');
            const index = strip ? Math.round(strip.scrollLeft / strip.clientWidth) : 0;
            const image = strip ? strip.children[index]?.querySelector('.easy-preview-image')
              : document.querySelector('.easy-preview-image');
            if (!image?.complete || !image.naturalWidth) return null;
            const scale = Math.min(1, 1024 / Math.max(image.naturalWidth, image.naturalHeight));
            const canvas = document.createElement('canvas');
            canvas.width = Math.max(1, Math.round(image.naturalWidth * scale));
            canvas.height = Math.max(1, Math.round(image.naturalHeight * scale));
            canvas.getContext('2d').drawImage(image, 0, 0, canvas.width, canvas.height);
            return canvas.toDataURL('image/png');
          } catch (_) { return null; }
        })()
      ''');
      if (!mounted || generation != _generation) return;
      if (result is String && result.startsWith('"'))
        result = jsonDecode(result);
      if (result is! String ||
          !result.startsWith('data:image/png;base64,') ||
          result.length > 6 * 1024 * 1024) {
        AppNotice.info('Preview is updating.');
        return;
      }
      final bytes =
          base64Decode(result.substring('data:image/png;base64,'.length));
      if (bytes.length > 5 * 1024 * 1024) return;
      FocusScope.of(context).unfocus();
      await showDialog<void>(
          context: context,
          builder: (context) => Dialog(
              insetPadding: EdgeInsets.all(16.w),
              child: InteractiveViewer(
                  child: Image.memory(bytes, fit: BoxFit.contain))));
    } catch (_) {
      if (mounted && generation == _generation) _operationError('preview');
    } finally {
      _openingPreview = false;
    }
  }

  /// An edge-to-edge preview of the selected view, with a row of view
  /// thumbnails under it.
  Widget _easyGallery(Widget preview, {required bool compact}) {
    final renders =
        (_session?.context?['basePlate'] as Map?)?['renders'] as List? ?? [];
    Widget pill(Widget child, {bool dark = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
            color: dark ? const Color(0xC715161F) : const Color(0xE6FFFFFF),
            borderRadius: BorderRadius.circular(999),
            border: dark ? null : Border.all(color: AppColors.line)),
        child: DefaultTextStyle.merge(
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: dark ? Colors.white : AppColors.soft),
            child: child));
    final moving = _movingField == null
        ? null
        : _fields.where((field) => field['id'] == _movingField).firstOrNull;
    return ColoredBox(
      key: _galleryKey,
      color: AppColors.paper,
      child: Column(children: [
        Expanded(
            child: GestureDetector(
                onTap: compact ? _openEasyPreview : null,
                child: Container(
                  color: AppColors.paper,
                  child: Stack(fit: StackFit.expand, children: [
                    if (_pagedPreview)
                      IgnorePointer(
                          ignoring: _saving || _imageBusy, child: preview)
                    else
                      // Keep already-open hosts usable until their next navigation. Their
                      // design state must not be discarded just to load the new pager.
                      EasyPreviewSwipe(
                          key: const ValueKey('easy-preview-swipe'),
                          index: _viewIndex,
                          count: _views.length,
                          onChanged: _saving || _imageBusy ? null : _selectView,
                          child: preview),
                    // Done floats on the move canvas, as in the store.
                    if (moving != null)
                      Positioned(
                          top: 12,
                          right: 12,
                          child: StoreButton(
                              label: 'Done',
                              dark: true,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 8),
                              onPressed: _finishMove)),
                    if (_views.length > 1 && moving == null)
                      Positioned(
                          bottom: 14,
                          right: 14,
                          child: pill(
                              Text('${_viewIndex + 1} / ${_views.length}'),
                              dark: true)),
                  ]),
                ))),
        if (_views.isEmpty && _previewLoading && !compact)
          const SizedBox(height: 88, child: EasyThumbnailsSkeleton())
        else if (_views.length > 1 && !compact)
          SizedBox(
              height: 88,
              child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  itemCount: _views.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (_, index) {
                    final matchingRender = renders.whereType<Map>().where(
                        (render) => render['id'] == _views[index]['renderId']);
                    final url = matchingRender.isNotEmpty
                        ? _host?.localize(
                            matchingRender.first['image'], 'image') as String?
                        : null;
                    final active = index == _viewIndex;
                    return Semantics(
                        button: true,
                        selected: active,
                        label: 'View ${index + 1}',
                        child: InkWell(
                            key: ValueKey('easy-preview-thumb-$index'),
                            borderRadius: BorderRadius.circular(12),
                            onTap: _saving || _imageBusy
                                ? null
                                : () => _selectView(index),
                            child: Container(
                                width: 64,
                                padding: EdgeInsets.all(active ? 3 : 4),
                                decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                        color: active
                                            ? AppColors.brand
                                            : AppColors.line,
                                        width: active ? 2 : 1)),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: url == null
                                      ? const Icon(Icons.image_outlined,
                                          color: AppColors.faint)
                                      : Image.network(url,
                                          excludeFromSemantics: true,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              const Icon(Icons.image_outlined,
                                                  color: AppColors.faint)),
                                ))));
                  })),
      ]),
    );
  }

  @override
  void dispose() {
    _generation++;
    _loadTimer?.cancel();
    _session?.close();
    unawaited(_host?.close());
    if (_saveResult?.isCompleted == false) _saveResult!.complete(false);
    for (final input in _inputs.values) {
      input.dispose();
    }
    super.dispose();
  }
}
