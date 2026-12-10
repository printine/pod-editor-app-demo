import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pod_editor_app_minimal/app/editor/pod_editor_loading.dart';

void main() {
  Future<void> mount(WidgetTester tester, {bool reducedMotion = false}) async {
    final startedAt = DateTime.now().millisecondsSinceEpoch;
    await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: reducedMotion),
            child: child!),
        home: Scaffold(body: PodEditorLoading(startedAt: startedAt))));
    await tester.pump();
  }

  double opacity(WidgetTester tester, int index) => tester
      .widget<Opacity>(find.byKey(ValueKey('editor-loading-image-$index')))
      .opacity;

  testWidgets(
      'preparation shows the SDK illustrations, size and timing, without a native spinner',
      (tester) async {
    await mount(tester);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(SvgPicture), findsNWidgets(3));
    expect(find.text('Loading...'), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('editor-loading-image-0'))),
        const Size(180, 180));
    expect(opacity(tester, 0), 1);
    await tester.pump(const Duration(milliseconds: 850));
    expect(opacity(tester, 0), 0);
    expect(opacity(tester, 1), greaterThan(.9));
    await tester.pump(const Duration(milliseconds: 800));
    expect(opacity(tester, 1), 0);
    expect(opacity(tester, 2), greaterThan(.9));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('reduced motion keeps one illustration', (tester) async {
    await mount(tester, reducedMotion: true);
    expect(find.text('Loading...'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1700));
    expect(opacity(tester, 0), 1);
    expect(opacity(tester, 1), 0);
    expect(opacity(tester, 2), 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
