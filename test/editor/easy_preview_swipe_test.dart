import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pod_editor_app_minimal/app/editor/easy_preview_swipe.dart';

void main() {
  testWidgets(
      'swipes select adjacent views, stop at the ends and preserve vertical scrolling',
      (tester) async {
    var index = 0;
    final scroll = ScrollController();
    await tester.pumpWidget(MaterialApp(
        home: StatefulBuilder(
      builder: (context, update) => Scaffold(
          body: ListView(
        controller: scroll,
        children: [
          EasyPreviewSwipe(
            index: index,
            count: 3,
            onChanged: (value) => update(() => index = value),
            child: const SizedBox(height: 300),
          ),
          const SizedBox(height: 1200),
        ],
      )),
    )));
    final preview = find.byType(EasyPreviewSwipe);
    await tester.drag(preview, const Offset(-150, 0));
    await tester.pumpAndSettle();
    expect(index, 1);
    await tester.drag(preview, const Offset(-150, 0));
    await tester.pumpAndSettle();
    expect(index, 2);
    await tester.drag(preview, const Offset(-150, 0));
    await tester.pumpAndSettle();
    expect(index, 2);
    await tester.drag(preview, const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(index, 1);
    await tester.drag(preview, const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(index, 1);
    expect(scroll.offset, greaterThan(0));
    await tester.pumpWidget(const SizedBox());
    scroll.dispose();
  });

  testWidgets('disabled preview does not change views', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: EasyPreviewSwipe(
      index: 0,
      count: 4,
      onChanged: null,
      child: SizedBox(width: 300, height: 300),
    )));
    final detector =
        tester.widget<GestureDetector>(find.byType(GestureDetector));
    expect(detector.onHorizontalDragStart, null);
    expect(detector.onHorizontalDragEnd, null);
  });
}
