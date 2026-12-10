import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../ui/ui.dart';
import 'easy_font_picker.dart';

/// Native controls following the storefront's area groups and configured cards.
class EasyCustomizationPanel extends StatelessWidget {
  const EasyCustomizationPanel(
      {super.key,
      required this.fields,
      required this.inputs,
      required this.areaNames,
      required this.onPatch,
      required this.onPickImage,
      this.loadFont,
      this.disabled = false,
      this.uploadingField,
      this.background,
      this.onBackground,
      this.onMove});
  final List<Map<String, dynamic>> fields;
  final Map<String, TextEditingController> inputs;
  final Map<String, String> areaNames;
  final void Function(String id, Map<String, dynamic> changes) onPatch;
  final ValueChanged<String> onPickImage;
  final EasyFontLoader? loadFont;
  final bool disabled;
  final String? uploadingField;

  /// Background rules from the page (`presets`, `free`, `value`), or null
  /// when shoppers may not change the background.
  final Map<String, dynamic>? background;
  final ValueChanged<String>? onBackground;

  /// Opens the move surface for an element whose `moveable` is true.
  final ValueChanged<String>? onMove;
  static const line = AppColors.line;
  static const inputLine = Color(0xFFD6D8E1);

  InputDecoration _decoration({String? hint}) => InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: Colors.white,
      isDense: true,
      hintStyle: const TextStyle(color: AppColors.faint),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      counterText: '',
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: inputLine)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: inputLine)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.brand2, width: 1.5)));

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final field in fields) {
      groups.putIfAbsent(field['area'] as String? ?? '', () => []).add(field);
    }
    // Match easyFieldGroups in the storefront: reverse areas, photo fields first.
    final areas = groups.keys.toList().reversed;
    int order(Map<String, dynamic> field) => field['type'] != 'image'
        ? 2
        : (field['choices'] as List? ?? []).isEmpty
            ? 0
            : 1;
    for (final group in groups.values) {
      group.sort((a, b) => order(a).compareTo(order(b)));
    }
    // Grouped like a settings screen: a section header per print area,
    // and one white card per editable element.
    return Padding(
        padding: const EdgeInsets.fromLTRB(16, 22, 16, 8),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: const Text('Personalize',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          ),
          if (background != null) ...[
            _groupTitle('Background'),
            _backgroundCard(context, background!),
          ],
          for (final area in areas) ...[
            _groupTitle(areaNames[area] ?? 'Your design'),
            for (final (index, field) in groups[area]!.indexed) ...[
              if (index > 0) const SizedBox(height: 10),
              _field(context, field),
            ],
          ],
          if (fields.isEmpty && background == null)
            const Padding(
                padding: EdgeInsets.fromLTRB(4, 16, 4, 0),
                child: Text('This design has no customizable elements.',
                    style: TextStyle(fontSize: 14, color: AppColors.soft))),
        ]));
  }

  Widget _groupTitle(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Text(text.toUpperCase(),
            style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                letterSpacing: .4,
                color: AppColors.faint)),
      );

  BoxDecoration get _card => BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: line));

  /// No color, the preset colors, and any color when the design allows it.
  Widget _backgroundCard(BuildContext context, Map<String, dynamic> rules) {
    final value = '${rules['value'] ?? ''}'.toLowerCase();
    final presets = [
      for (final color in rules['presets'] as List? ?? const [])
        if (color is String) color
    ];
    final custom = value.isNotEmpty &&
        !presets.any((color) => color.toLowerCase() == value);
    Widget swatch(
            {required String label,
            required bool selected,
            required VoidCallback onTap,
            Color? color,
            Gradient? gradient,
            Widget? child}) =>
        Semantics(
          button: true,
          selected: selected,
          label: label,
          child: InkWell(
            onTap: disabled ? null : onTap,
            customBorder: const CircleBorder(),
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
                gradient: gradient,
                border: selected
                    ? Border.all(
                        color: AppColors.brand,
                        width: 2,
                        strokeAlign: BorderSide.strokeAlignOutside)
                    : Border.all(color: const Color(0xFFDCDDE5)),
              ),
              child: child,
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _card,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Background color',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        Wrap(spacing: 12, runSpacing: 12, children: [
          swatch(
              label: 'No background color',
              selected: value.isEmpty,
              color: Colors.white,
              onTap: () => onBackground?.call(''),
              child: CustomPaint(painter: _NoColor())),
          for (final color in presets)
            swatch(
                label: color,
                selected: color.toLowerCase() == value,
                color: Color(int.parse('FF${color.substring(1)}', radix: 16)),
                onTap: () => onBackground?.call(color)),
          if (rules['free'] == true)
            swatch(
                label: 'Custom background color',
                selected: custom,
                color: custom
                    ? Color(int.parse('FF${value.substring(1)}', radix: 16))
                    : null,
                gradient: custom ? null : _rainbow,
                onTap: () async {
                  final color = await _pickColor(
                      context, custom ? value : '#ffffff',
                      title: 'Background color');
                  if (color != null) onBackground?.call(color);
                }),
        ]),
      ]),
    );
  }

  static const _rainbow = SweepGradient(colors: [
    Color(0xFFE7E040),
    Color(0xFFEEAA3C),
    Color(0xFFE8403B),
    Color(0xFFB33ED5),
    Color(0xFF694AE8),
    Color(0xFF3CCAE7),
    Color(0xFF3CE885),
    Color(0xFF89E743),
    Color(0xFFE7E040),
  ]);

  Widget _field(BuildContext context, Map<String, dynamic> field) {
    final id = field['id'] as String, label = field['label'] as String;
    final input = inputs[id]!;
    final choices = (field['choices'] as List? ?? []).whereType<Map>().toList();
    final fonts = (field['fonts'] as List? ?? []).whereType<Map>().toList();
    final isText = field['type'] == 'text';
    final image = field['value'] as String? ?? '';
    return Container(
        padding: const EdgeInsets.all(16),
        // The page is white, so a hairline marks each card.
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: line)),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
                child: Text(label,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w700))),
            if ((field['description'] as String? ?? '').isNotEmpty)
              Tooltip(
                  message: field['description'],
                  triggerMode: TooltipTriggerMode.tap,
                  child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6.w),
                      child: Icon(Icons.info_outline,
                          size: 16.w, color: AppColors.soft))),
            if (isText && field['showCount'] == true)
              ValueListenableBuilder<TextEditingValue>(
                  valueListenable: input,
                  builder: (_, value, __) => Text(
                      '${value.text.length}/${field['maxLength']}',
                      style:
                          TextStyle(fontSize: 11.sp, color: AppColors.soft))),
            // Text: Move sits at the end of the title row, as in the store.
            if (isText && field['moveable'] == true && onMove != null) ...[
              const SizedBox(width: 8),
              StoreButton(
                  key: ValueKey('easy-move-$id'),
                  label: 'Move',
                  onPressed: disabled ? null : () => onMove!(id)),
            ],
          ]),
          SizedBox(height: 10.h),
          if (isText && choices.isEmpty)
            Semantics(
                label: label,
                child: TextField(
                    controller: input,
                    enabled: !disabled,
                    onTapOutside: (_) =>
                        FocusManager.instance.primaryFocus?.unfocus(),
                    minLines: 2,
                    cursorColor: AppColors.brand,
                    maxLines: 4,
                    maxLength: field['maxLength'] as int? ?? 500,
                    style: TextStyle(
                        fontSize: 15.sp, height: 1.4, color: AppColors.ink),
                    decoration: _decoration(hint: field['hint'] as String?),
                    onChanged: (value) => onPatch(id, {'text': value})))
          else if (isText)
            DropdownButtonFormField<String>(
                dropdownColor: Colors.white,
                borderRadius: BorderRadius.circular(10),
                value: choices.any((row) => row['value'] == input.text)
                    ? input.text
                    : null,
                isExpanded: true,
                decoration: _decoration(),
                style: TextStyle(fontSize: 14.sp, color: AppColors.ink),
                items: choices
                    .map((row) => DropdownMenuItem<String>(
                        value: row['value'],
                        child: Text('${row['label']}',
                            overflow: TextOverflow.ellipsis)))
                    .toList(),
                onChanged: disabled
                    ? null
                    : (value) {
                        if (value == null) return;
                        input.text = value;
                        onPatch(id, {'text': value});
                      })
          else if (choices.isNotEmpty)
            Wrap(spacing: 8.w, runSpacing: 8.h, children: [
              for (final choice in choices)
                Semantics(
                    button: true,
                    selected: image == choice['value'],
                    label: '${choice['label']}',
                    child: InkWell(
                        onTap: disabled
                            ? null
                            : () => onPatch(id, {'imageUrl': choice['value']}),
                        child: Container(
                            width: 64.w,
                            height: 64.w,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                                color: AppColors.stage,
                                border: Border.all(
                                    color: image == choice['value']
                                        ? AppColors.brand
                                        : line,
                                    width: image == choice['value'] ? 2 : 1),
                                borderRadius: BorderRadius.circular(12)),
                            child: _image(
                                '${choice['thumbnailUrl'] ?? choice['value']}')))),
            ])
          else
            Row(children: [
              Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                      color: AppColors.stage,
                      border: Border.all(color: line),
                      borderRadius: BorderRadius.circular(10)),
                  child: _image(image)),
              const SizedBox(width: 12),
              const Expanded(
                  child: Text('Use your own photo. It fills the same frame.',
                      style: TextStyle(
                          fontSize: 13, height: 1.45, color: AppColors.soft))),
              const SizedBox(width: 8),
              // Photo: Move, then Replace, as in the store.
              if (field['moveable'] == true && onMove != null) ...[
                StoreButton(
                    key: ValueKey('easy-move-$id'),
                    label: 'Move',
                    onPressed: disabled ? null : () => onMove!(id)),
                const SizedBox(width: 8),
              ],
              StoreButton(
                  label: uploadingField == id ? 'Uploading…' : 'Replace',
                  dark: true,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  onPressed: disabled ? null : () => onPickImage(id)),
            ]),
          if (fonts.isNotEmpty || field['color'] == true) ...[
            SizedBox(height: 12.h),
            Row(children: [
              if (fonts.isNotEmpty)
                Expanded(
                    child: EasyFontSelector(
                        fonts: fonts,
                        field: field,
                        disabled: disabled,
                        loadFont: loadFont,
                        onSelected: (index) => onPatch(id, {'font': index}))),
              if (field['color'] == true) ...[
                if (fonts.isNotEmpty) SizedBox(width: 10.w),
                Semantics(
                    button: true,
                    label: '$label: color',
                    child: InkWell(
                        onTap: disabled
                            ? null
                            : () async {
                                final value = await _pickColor(
                                    context, '${field['fill'] ?? '#000000'}');
                                if (value != null)
                                  onPatch(id, {'color': value});
                              },
                        customBorder: const CircleBorder(),
                        // The website's rainbow "any color" swatch.
                        child: Container(
                            width: 34,
                            height: 34,
                            decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: SweepGradient(colors: [
                                  Color(0xFFE7E040),
                                  Color(0xFFEEAA3C),
                                  Color(0xFFE8403B),
                                  Color(0xFFB33ED5),
                                  Color(0xFF694AE8),
                                  Color(0xFF3CCAE7),
                                  Color(0xFF3CE885),
                                  Color(0xFF89E743),
                                  Color(0xFFE7E040),
                                ]))))),
              ],
            ]),
          ],
        ]));
  }

  Widget _image(String url) => ClipRRect(
      borderRadius: BorderRadius.circular(5.r),
      child: url.isEmpty
          ? const Icon(Icons.image_outlined, color: AppColors.soft)
          : Image.network(url,
              excludeFromSemantics: true,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) =>
                  const Icon(Icons.image_outlined, color: AppColors.soft)));

  Future<String?> _pickColor(BuildContext context, String initial,
      {String title = 'Text color'}) async {
    return showDialog<String>(
        context: context,
        builder: (context) => _ColorDialog(
            initial: RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(initial)
                ? initial.substring(1)
                : '000000',
            builder: (context, input) => AlertDialog(
                    backgroundColor: Colors.white,
                    title: Text(title),
                    content: SizedBox(
                        width: 260.w,
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          Wrap(spacing: 12.w, runSpacing: 12.h, children: [
                            for (final color in [
                              '#000000',
                              '#FFFFFF',
                              '#D5664B',
                              '#6B7D64',
                              '#375B82',
                              '#C49B55',
                              '#E6ACB4',
                              '#9681B3'
                            ])
                              Semantics(
                                  button: true,
                                  label: color,
                                  child: InkWell(
                                      onTap: () =>
                                          Navigator.pop(context, color),
                                      customBorder: const CircleBorder(),
                                      child: Container(
                                          width: 40.w,
                                          height: 40.w,
                                          decoration: BoxDecoration(
                                              color: Color(int.parse(
                                                  'FF${color.substring(1)}',
                                                  radix: 16)),
                                              shape: BoxShape.circle,
                                              border:
                                                  Border.all(color: line))))),
                          ]),
                          SizedBox(height: 22.h),
                          TextField(
                              controller: input,
                              maxLength: 6,
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                    RegExp('[a-fA-F0-9]'))
                              ],
                              decoration: _decoration().copyWith(
                                  labelText: 'Hex color', prefixText: '#')),
                        ])),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: Text('Cancel')),
                      ValueListenableBuilder<TextEditingValue>(
                          valueListenable: input,
                          builder: (_, value, __) => TextButton(
                              onPressed: value.text.length == 6
                                  ? () => Navigator.pop(
                                      context, '#${value.text.toUpperCase()}')
                                  : null,
                              child: Text('Apply'))),
                    ])));
  }
}

class _ColorDialog extends StatefulWidget {
  const _ColorDialog({required this.initial, required this.builder});
  final String initial;
  final Widget Function(BuildContext, TextEditingController) builder;
  @override
  State<_ColorDialog> createState() => _ColorDialogState();
}

class _ColorDialogState extends State<_ColorDialog> {
  late final _input = TextEditingController(text: widget.initial);
  @override
  Widget build(BuildContext context) => widget.builder(context, _input);
  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }
}

/// A white swatch crossed by a diagonal line: no color.
class _NoColor extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
        Offset(size.width * .22, size.height * .78),
        Offset(size.width * .78, size.height * .22),
        Paint()
          ..color = const Color(0xFFC4C6D0)
          ..strokeWidth = 1.6);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
