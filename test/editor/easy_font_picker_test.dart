import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pod_editor_app_minimal/app/editor/easy_font_picker.dart';

List<Map> fonts(int count) => List.generate(
    count,
    (index) => {
          'label': 'Font $index',
          'patch': {
            'fontFamily': 'Family',
            'fontWeight': index == 1 ? 700 : 400,
            'fontStyle': 'normal',
            'fontPath': '/font-$index'
          },
        });

void main() {
  test('same-family fonts match their actual weight, style and file', () {
    expect(
        easyFontIndex({
          'fontFamily': 'Family',
          'fontWeight': '700',
          'fontStyle': 'normal',
          'fontPath': '/font-1'
        }, fonts(4)),
        1);
    expect(
        easyFontIndex({
          'fontFamily': 'Family',
          'fontWeight': 400,
          'fontStyle': 'normal',
          'fontPath': '/not-an-option'
        }, fonts(4)),
        -1);
  });

  Future<void> mount(WidgetTester tester,
      {int count = 80,
      bool disabled = false,
      FocusNode? inputFocus,
      double textScale = 1,
      required ValueChanged<int> onSelected}) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(375, 812),
      builder: (_, __) => MaterialApp(
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!),
          home: Scaffold(
              body: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(children: [
                    if (inputFocus != null) TextField(focusNode: inputFocus),
                    EasyFontSelector(
                      fonts: fonts(count),
                      field: const {
                        'id': 'title',
                        'fontFamily': 'Family',
                        'fontWeight': 700,
                        'fontStyle': 'normal',
                        'fontPath': '/font-1'
                      },
                      disabled: disabled,
                      onSelected: onSelected,
                      loadFont: (font) async => 'Loaded-${font['label']}',
                    ),
                  ])))),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'entry shows the selected font name using its actual preview family',
      (tester) async {
    await mount(tester, onSelected: (_) {});
    final label = tester.widget<Text>(find.text('Font 1'));
    expect(label.style?.fontFamily, 'Loaded-Font 1');
    expect(label.style?.fontWeight, FontWeight.w700);
  });

  testWidgets('many fonts scroll in a bottom sheet and select the tapped item',
      (tester) async {
    int? chosen;
    await mount(tester, onSelected: (index) => chosen = index);
    await tester.tap(find.byKey(const ValueKey('easy-font-selector-title')));
    await tester.pumpAndSettle();
    expect(find.byType(DraggableScrollableSheet), findsOneWidget);
    expect(find.byType(DropdownButton<int>), findsNothing);
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('easy-font-option-60')), 400,
        scrollable: find.descendant(
            of: find.byKey(const ValueKey('easy-font-sheet-list')),
            matching: find.byType(Scrollable)));
    await tester.tap(find.byKey(const ValueKey('easy-font-option-60')));
    await tester.pumpAndSettle();
    expect(chosen, 60);
    expect(find.byType(DraggableScrollableSheet), findsNothing);
  });

  testWidgets('choosing or cancelling fonts does not restore input focus',
      (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await mount(tester, count: 3, inputFocus: focus, onSelected: (_) {});
    for (final cancel in [false, true]) {
      await tester.showKeyboard(find.byType(TextField));
      expect(focus.hasFocus, true);
      expect(tester.testTextInput.isVisible, true);
      await tester.tap(find.byKey(const ValueKey('easy-font-selector-title')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(
          ValueKey(cancel ? 'easy-font-sheet-close' : 'easy-font-option-0')));
      await tester.pumpAndSettle();
      expect(focus.hasFocus, false);
      expect(tester.testTextInput.isVisible, false);
    }
  });

  testWidgets('cancel does not change selection and large text fits the sheet',
      (tester) async {
    int? chosen;
    await mount(tester, textScale: 2, onSelected: (index) => chosen = index);
    await tester.tap(find.byKey(const ValueKey('easy-font-selector-title')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('easy-font-sheet-close')));
    await tester.pumpAndSettle();
    expect(chosen, isNull);
  });

  testWidgets(
      'choosing a font replaces an unlisted original font label and preview',
      (tester) async {
    final options = fonts(3);
    final field = <String, dynamic>{
      'id': 'title',
      'fontFamily': 'Original',
      'fontWeight': 400,
      'fontPath': '/original'
    };
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(375, 812),
      builder: (_, __) => MaterialApp(
          home: StatefulBuilder(
              builder: (context, update) => Scaffold(
                      body: EasyFontSelector(
                    fonts: options,
                    field: field,
                    loadFont: (font) async => 'Loaded-${font['label']}',
                    onSelected: (index) => update(() {
                      field['fontIndex'] = index;
                      field.addAll(Map<String, dynamic>.from(
                          options[index]['patch'] as Map));
                    }),
                  )))),
    ));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text('Original')).style?.fontFamily,
        'Loaded-Original');
    await tester.tap(find.byKey(const ValueKey('easy-font-selector-title')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('easy-font-option-0')));
    await tester.pumpAndSettle();
    expect(find.text('Original'), findsNothing);
    expect(tester.widget<Text>(find.text('Font 0')).style?.fontFamily,
        'Loaded-Font 0');
  });

  testWidgets('uploading or saving can disable the font sheet', (tester) async {
    await mount(tester,
        disabled: true, onSelected: (_) => fail('Disabled font changed'));
    await tester.tap(find.byKey(const ValueKey('easy-font-selector-title')));
    await tester.pumpAndSettle();
    expect(find.byType(DraggableScrollableSheet), findsNothing);
  });
}
