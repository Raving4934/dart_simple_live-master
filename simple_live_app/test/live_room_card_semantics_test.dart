import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/theme/slive_theme.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/routes/slive_route_transition.dart';
import 'package:simple_live_app/widgets/live_room_card.dart';
import 'package:simple_live_core/simple_live_core.dart';

void main() {
  final site = Site(
    id: 'semantics-test',
    name: '测试平台',
    logo: '',
    iconData: Icons.live_tv_rounded,
    liveSite: LiveSite(),
  );
  final item = LiveRoomItem(
    roomId: 'semantics-room',
    title: '足够长的完整直播间标题不能因视觉省略而丢失朗读内容',
    // 包内封面，不请求网络或启动业务服务。
    cover: '',
    userName: '语义回归主播',
    online: 123456,
  );

  testWidgets('直播卡片保留完整文字及可执行的长按、取消关注语义', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      var longPressCount = 0;
      var removeCount = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 203,
                child: LiveRoomCard(
                  site,
                  item,
                  onLongPress: () => longPressCount++,
                  onFollowRemove: () => removeCount++,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final nodes = _nodes(tester).toList();
      final labels = nodes.map((n) => n.getSemanticsData().label).join('\n');
      expect(labels, contains(item.title));
      expect(labels, contains(item.userName));
      expect(labels, contains(Utils.onlineToString(item.online)));
      final room = nodes.singleWhere(
        (n) => n.getSemanticsData().hasAction(SemanticsAction.longPress),
      );
      expect(room.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      room.owner!.performAction(room.id, SemanticsAction.longPress);
      await tester.pumpAndSettle();
      expect(longPressCount, 1);
      final remove = nodes.singleWhere(
        (n) =>
            n.getSemanticsData().tooltip == '取消关注' &&
            n.getSemanticsData().hasAction(SemanticsAction.tap),
      );
      remove.owner!.performAction(remove.id, SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(removeCount, 1);
      expect(longPressCount, 1);
      expect(find.byType(LiveRoomCard), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('语义点击进入指定直播间，不启动真实播放器或账号服务', (tester) async {
    final semantics = tester.ensureSemantics();
    final oldTestMode = Get.testMode;
    Get.testMode = false;
    try {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: Get.key,
          navigatorObservers: [GetObserver(null, Get.routing)],
          theme: _theme(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 203,
                child: LiveRoomCard(site, item),
              ),
            ),
          ),
          // 只替换目标页面，不替换卡片真实的 AppNavigator 跳转逻辑。
          onGenerateRoute: (settings) {
            if (Uri.parse(settings.name!).path != RoutePath.kLiveRoomDetail) {
              return null;
            }
            return SlivePageRoute<void>(
              settings: settings,
              isLiveRoom: true,
              builder: (_) => const Scaffold(body: Text('测试直播间路由已打开')),
            );
          },
        ),
      );
      await tester.pumpAndSettle();
      final room = _nodes(tester).singleWhere(
        (n) =>
            n.getSemanticsData().label.contains(item.title) &&
            n.getSemanticsData().hasAction(SemanticsAction.tap),
      );
      room.owner!.performAction(room.id, SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(find.text('测试直播间路由已打开'), findsOneWidget);
      expect(Get.currentRoute, startsWith(RoutePath.kLiveRoomDetail));
      expect(Get.arguments, same(site));
      expect(
        Uri.parse(Get.rawRoute!.settings.name!).queryParameters['roomId'],
        item.roomId,
      );
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      semantics.dispose();
      Get.reset();
      Get.testMode = oldTestMode;
    }
  });
}

ThemeData _theme() => AppStyle.light(
  colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6F8FD8)),
  glassMode: SliveGlassMode.soft,
);

Iterable<SemanticsNode> _nodes(WidgetTester tester) sync* {
  final root = tester
      .binding
      .renderViews
      .single
      .owner!
      .semanticsOwner!
      .rootSemanticsNode!;
  final pending = <SemanticsNode>[root];
  while (pending.isNotEmpty) {
    final node = pending.removeLast();
    yield node;
    node.visitChildren((child) {
      pending.add(child);
      return true;
    });
  }
}
