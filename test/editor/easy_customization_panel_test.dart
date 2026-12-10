import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pod_editor_app_minimal/app/editor/easy_customization_panel.dart';

void main() {
  testWidgets(
      'touching outside the text input dismisses it without losing edits',
      (tester) async {
    final input = TextEditingController();
    final changes = <Map<String, dynamic>>[];
    await tester.pumpWidget(ScreenUtilInit(
        designSize: const Size(375, 812),
        builder: (_, __) => MaterialApp(
                home: Scaffold(
                    body: SingleChildScrollView(
                        child: EasyCustomizationPanel(
              fields: const [
                {
                  'id': 'title',
                  'label': 'Your text',
                  'type': 'text',
                  'area': 'front'
                }
              ],
              inputs: {'title': input},
              areaNames: const {'front': 'Front'},
              onPatch: (_, patch) => changes.add(patch),
              onPickImage: (_) {},
            ))))));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'My design');
    await tester.pump();
    expect(tester.testTextInput.isVisible, true);
    await tester.tap(find.text('Personalize'));
    await tester.pumpAndSettle();
    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.focusNode.hasFocus, false);
    expect(tester.testTextInput.isVisible, false);
    expect(input.text, 'My design');
    expect(changes, [
      {'text': 'My design'}
    ]);
    await tester.pumpWidget(const SizedBox());
    input.dispose();
  });
}
