import 'dart:async';

import 'package:simple_live_app/app/theme/legacy_material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/app/slive_scroll_behavior.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';

void main() {
  for (final material3 in [true, false]) {
    testWidgets('Android Material${material3 ? 3 : 2} 不添加拉伸或辉光装饰',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(
          platform: TargetPlatform.android,
          useMaterial3: material3,
        ),
        scrollBehavior: const SliveScrollBehavior(),
        home: Scaffold(body: ListView(children: const [Text('content')])),
      ));
      expect(find.byType(StretchingOverscrollIndicator), findsNothing);
      expect(find.byType(GlowingOverscrollIndicator), findsNothing);
      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
      final physics = <ScrollPhysics>[];
      for (ScrollPhysics? current = scrollable.position.physics;
          current != null;
          current = current.parent) {
        physics.add(current);
      }
      expect(physics, contains(isA<ClampingScrollPhysics>()));
      expect(physics, isNot(contains(isA<BouncingScrollPhysics>())));
    });
  }

  for (final platform in [
    TargetPlatform.iOS,
    TargetPlatform.macOS,
    TargetPlatform.windows,
    TargetPlatform.linux,
    TargetPlatform.fuchsia,
  ]) {
    testWidgets('$platform 保留框架默认物理、滚动条和边界装饰', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(platform: platform),
        scrollBehavior: const SliveScrollBehavior(),
        home: Scaffold(body: ListView(children: const [Text('content')])),
      ));
      final context = tester.element(find.byType(ListView));
      const custom = SliveScrollBehavior();
      const standard = MaterialScrollBehavior();
      const child = SizedBox();
      final details = ScrollableDetails(
        direction: AxisDirection.down,
        controller: ScrollController(),
      );
      addTearDown(details.controller!.dispose);
      expect(custom.getScrollPhysics(context).runtimeType,
          standard.getScrollPhysics(context).runtimeType);
      expect(custom.buildScrollbar(context, child, details).runtimeType,
          standard.buildScrollbar(context, child, details).runtimeType);
      expect(
          custom.buildOverscrollIndicator(context, child, details).runtimeType,
          standard
              .buildOverscrollIndicator(context, child, details)
              .runtimeType);
      expect(custom.dragDevices, standard.dragDevices);
    });
  }

  testWidgets('Android 关闭边界拉伸后，短列表仍能下拉刷新且内容位置不变', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final refresh = Completer<void>();
    var refreshCalls = 0;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.android),
      scrollBehavior: const SliveScrollBehavior(),
      home: Scaffold(
        body: SliveNativeRefreshView(
          onRefresh: () {
            refreshCalls++;
            return refresh.future;
          },
          child: ListView(
            controller: scroll,
            physics: slivePlatformScrollPhysics,
            children: const [SizedBox(height: 100, child: Text('old content'))],
          ),
        ),
      ),
    ));
    final before = tester.getRect(find.text('old content'));
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pump(); // 启动松手后的指示器 settle 动画。
    await tester.pump(const Duration(milliseconds: 300));
    expect(refreshCalls, 1);
    expect(scroll.offset, 0);
    expect(tester.getRect(find.text('old content')), before);
    expect(find.byType(StretchingOverscrollIndicator), findsNothing);
    refresh.complete();
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('old content')), before);
    expect(tester.takeException(), isNull);
  });
}
