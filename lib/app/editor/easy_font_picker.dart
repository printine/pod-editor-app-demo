import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../ui/ui.dart';

typedef EasyFontLoader = Future<String?> Function(Map font);

int _weight(Object? value) =>
    value == 'bold' ? 700 : int.tryParse('$value') ?? 400;
FontWeight fontPreviewWeight(Object? value) =>
    FontWeight.values[((_weight(value) ~/ 100) - 1).clamp(0, 8)];
FontStyle fontPreviewStyle(Object? value) =>
    value == 'italic' ? FontStyle.italic : FontStyle.normal;

int easyFontIndex(Map field, List<Map> fonts) {
  final explicit = field['fontIndex'];
  if (explicit is int && explicit >= 0 && explicit < fonts.length)
    return explicit;
  return fonts.indexWhere((font) {
    final patch = font['patch'] as Map? ?? {};
    return patch['fontFamily'] == field['fontFamily'] &&
        _weight(patch['fontWeight']) == _weight(field['fontWeight']) &&
        (patch['fontStyle'] ?? 'normal') == (field['fontStyle'] ?? 'normal') &&
        ((field['fontPath'] as String? ?? '').isEmpty ||
            patch['fontPath'] == field['fontPath']);
  });
}

class EasyFontSelector extends StatelessWidget {
  const EasyFontSelector(
      {super.key,
      required this.fonts,
      required this.field,
      required this.onSelected,
      this.loadFont,
      this.disabled = false});

  final List<Map> fonts;
  final Map field;
  final ValueChanged<int> onSelected;
  final EasyFontLoader? loadFont;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final index = easyFontIndex(field, fonts);
    final font = index >= 0
        ? fonts[index]
        : {'label': field['fontFamily'] ?? 'Select font', 'patch': field};
    return Semantics(
      button: true,
      label: 'Choose font',
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: Color(0xFFD6D8E1))),
        child: InkWell(
          key: ValueKey('easy-font-selector-${field['id']}'),
          borderRadius: BorderRadius.circular(10),
          onTap: disabled
              ? null
              : () async {
                  FocusManager.instance.primaryFocus?.unfocus();
                  // Clear the text field from the route's focus history before
                  // the modal takes focus; otherwise closing it restores input.
                  FocusManager.instance.applyFocusChangesIfNeeded();
                  final choice = await showModalBottomSheet<int>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    backgroundColor: AppColors.paper,
                    shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.vertical(top: Radius.circular(20.r))),
                    builder: (_) => _FontSheet(
                        fonts: fonts, selected: index, loadFont: loadFont),
                  );
                  if (choice != null && choice != index) onSelected(choice);
                },
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 12.h),
            child: Row(children: [
              Expanded(
                  child: _FontLabel(
                      key: ValueKey((font['patch'] as Map?)?['fontPath']),
                      font: font,
                      loadFont: loadFont,
                      size: 14.sp)),
              SizedBox(width: 8.w),
              Icon(Icons.expand_more, size: 20.w, color: AppColors.soft),
            ]),
          ),
        ),
      ),
    );
  }
}

class _FontSheet extends StatelessWidget {
  const _FontSheet(
      {required this.fonts, required this.selected, this.loadFont});
  final List<Map> fonts;
  final int selected;
  final EasyFontLoader? loadFont;

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
        initialChildSize: .68,
        minChildSize: .38,
        maxChildSize: .92,
        expand: false,
        builder: (context, scroll) => SafeArea(
            top: false,
            child: Column(children: [
              Padding(
                  padding: EdgeInsets.only(top: 10.h),
                  child: Container(
                      width: 32.w,
                      height: 4,
                      decoration: BoxDecoration(
                          color: AppColors.line,
                          borderRadius: BorderRadius.circular(2)))),
              Padding(
                  padding: EdgeInsets.fromLTRB(20.w, 8.h, 12.w, 8.h),
                  child: Row(children: [
                    Expanded(
                        child: Text('Choose font',
                            style: TextStyle(
                                fontSize: 20.sp, fontWeight: FontWeight.w600))),
                    IconButton(
                        key: const ValueKey('easy-font-sheet-close'),
                        tooltip: MaterialLocalizations.of(context)
                            .closeButtonTooltip,
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close)),
                  ])),
              Expanded(
                  child: ListView.separated(
                key: const ValueKey('easy-font-sheet-list'),
                controller: scroll,
                padding: EdgeInsets.fromLTRB(20.w, 0, 20.w, 20.h),
                itemCount: fonts.length,
                separatorBuilder: (_, __) => const Divider(
                    height: 1, thickness: 1, color: AppColors.line),
                itemBuilder: (context, index) => Semantics(
                  selected: selected == index,
                  button: true,
                  child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: ValueKey('easy-font-option-$index'),
                        onTap: () => Navigator.pop(context, index),
                        child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 18.h),
                            child: Row(children: [
                              Expanded(
                                  child: _FontLabel(
                                      key: ValueKey((fonts[index]['patch']
                                          as Map?)?['fontPath']),
                                      font: fonts[index],
                                      loadFont: loadFont,
                                      size: 18.sp)),
                              SizedBox(width: 12.w),
                              SizedBox(
                                  width: 20.w,
                                  child: selected == index
                                      ? Icon(Icons.check,
                                          size: 20.w, color: AppColors.ink)
                                      : null),
                            ])),
                      )),
                ),
              )),
            ])),
      );
}

class _FontLabel extends StatefulWidget {
  const _FontLabel(
      {super.key, required this.font, required this.size, this.loadFont});
  final Map font;
  final double size;
  final EasyFontLoader? loadFont;
  @override
  State<_FontLabel> createState() => _FontLabelState();
}

class _FontLabelState extends State<_FontLabel> {
  Future<String?>? _family;
  @override
  void initState() {
    super.initState();
    _family = widget.loadFont?.call(widget.font);
  }

  @override
  void didUpdateWidget(covariant _FontLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.font['patch'] as Map?)?['fontPath'] !=
        (widget.font['patch'] as Map?)?['fontPath'])
      _family = widget.loadFont?.call(widget.font);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
      future: _family,
      builder: (_, snapshot) => Text('${widget.font['label'] ?? ''}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontSize: widget.size,
              color: AppColors.ink,
              fontFamily: snapshot.connectionState == ConnectionState.done
                  ? snapshot.data
                  : null,
              fontWeight: fontPreviewWeight(
                  (widget.font['patch'] as Map?)?['fontWeight']),
              fontStyle: fontPreviewStyle(
                  (widget.font['patch'] as Map?)?['fontStyle']))));
}
