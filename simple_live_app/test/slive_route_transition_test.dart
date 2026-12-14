import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransition;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/theme/slive_theme.dart';
import 'package:simple_live_app/modules/category/detail/category_detail_controller.dart';
import 'package:simple_live_app/routes/app_pages.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/routes/slive_route_transition.dart';
import 'package:simple_live_core/simple_live_core.dart';

const _pageKey = ValueKey<String>('route-page');
const _homeKey = ValueKey<String>('route-home');

void main() {
  test('路由工厂只为直播间禁用快照，普通页面仍使用原生Material路由', () {
    final settings = RouteSettings(
      name: Uri(
        path: RoutePath.kLiveRoomDetail,
        queryParameters: {'roomId': 'room/测试'},
      ).toString(),
      arguments: _site,
    );
    final live = AppPages.onGenerateRoute(settings)! as SlivePageRoute;
    final ordinary =
        AppPages.onGenerateRoute(
              const RouteSettings(name: RoutePath.kAppstyleSetting),
            )!
            as SlivePageRoute;
    expect(live.settings, same(settings));
    expect(live, isA<MaterialPageRoute>());
    expect(live.isLiveRoom, isTrue);
    expect(live.allowSnapshotting, isFalse);
    expect(live.delegatedTransition, isNull);
    expect(live.transitionDuration, SliveMotion.route);
    expect(live.reverseTransitionDuration, SliveMotion.route);
    expect(ordinary.isLiveRoom, isFalse);
    expect(ordinary.allowSnapshotting, isTrue);
    expect(ordinary.delegatedTransition, isNotNull);
    expect(ordinary.canTransitionTo(live), isFalse);
    expect(live.canTransitionTo(ordinary), isFalse);
    expect(live.canTransitionFrom(ordinary), isFalse);
    expect(
      AppPages.onGenerateRoute(const RouteSettings(name: '/not-registered')),
      isNull,
    );
  });

  testWidgets('分类绑定捕获各自RouteSettings，不读取后来导航的全局参数', (tester) async {
    final otherSite = Site(
      id: 'other-fixture',
      name: 'other',
      logo: '',
      iconData: Icons.live_tv,
      liveSite: LiveSite(),
    );
    final firstCategory = LiveSubCategory(
      id: 'first',
      name: 'first',
      parentId: 'parent',
    );
    final secondCategory = LiveSubCategory(
      id: 'second',
      name: 'second',
      parentId: 'parent',
    );
    final first =
        AppPages.onGenerateRoute(
              RouteSettings(
                name: RoutePath.kCategoryDetail,
                arguments: [_site, firstCategory],
              ),
            )!
            as SlivePageRoute;
    final second =
        AppPages.onGenerateRoute(
              RouteSettings(
                name: RoutePath.kCategoryDetail,
                arguments: [otherSite, secondCategory],
              ),
            )!
            as SlivePageRoute;
    try {
      first.bindings!();
      final firstController = Get.find<CategoryDetailController>();
      expect(firstController.site, same(_site));
      expect(firstController.subCategory, same(firstCategory));
      await tester.pump();
      Get.delete<CategoryDetailController>();
      second.bindings!();
      final secondController = Get.find<CategoryDetailController>();
      expect(secondController.site, same(otherSite));
      expect(secondController.subCategory, same(secondCategory));
      expect(firstController.isClosed, isTrue);
      await tester.pump();
    } finally {
      Get.reset();
    }
  });

  testWidgets('真实命名导航保留参数和返回值，绑定只执行一次，pop后释放且重开新实例', (tester) async {
    await _withNavigator(tester, (h) async {
      final args = Object();
      final result = Get.toNamed<int>(
        '/plain',
        arguments: args,
        parameters: {'roomId': 'room/测试 ? &'},
      );
      await tester.pumpAndSettle();
      final route = h.routes.single;
      final probe = h.controllers.single;
      expect(Get.currentRoute, route.settings.name);
      expect(Get.arguments, same(args));
      expect(probe.argumentsAtInit, same(args));
      expect(probe.arguments, same(args));
      expect(
        Uri.parse(route.settings.name!).queryParameters['roomId'],
        'room/测试 ? &',
      );
      expect(probe.initCalls, 1);
      expect(h.bindingCalls, 1);
      expect(h.builderCalls, 1);
      h.brightness.value = Brightness.dark;
      await tester.pumpAndSettle();
      expect(h.bindingCalls, 1);
      expect(h.builderCalls, 1);

      Get.back<int>(result: 42);
      expect(await result, 42);
      expect(probe.closeCalls, 0);
      await tester.pumpAndSettle();
      expect(probe.closeCalls, 1);
      expect(Get.isRegistered<_RouteProbe>(tag: route.settings.name), isFalse);
      expect(Get.currentRoute, '/');

      Get.toNamed<int>('/plain', arguments: args);
      await tester.pumpAndSettle();
      expect(h.controllers, hasLength(2));
      expect(h.controllers.last, isNot(same(probe)));
      expect(h.bindingCalls, 2);
      Get.back();
      await tester.pumpAndSettle();
      expect(h.controllers.map((item) => item.closeCalls), [1, 1]);
    });
  });

  testWidgets('普通页面交给主题的平台转场，直播间不进入普通快照转场', (tester) async {
    final nativeCalls = <String?>[];
    await _withNavigator(
      tester,
      (h) async {
        Get.toNamed<int>('/plain');
        await tester.pumpAndSettle();
        expect(nativeCalls, contains('/plain'));
        expect(h.routes.single.allowSnapshotting, isTrue);
        Get.toNamed<int>('/live');
        await tester.pumpAndSettle();
        expect(nativeCalls, isNot(contains('/live')));
        expect(h.routes.last.allowSnapshotting, isFalse);
      },
      transitions: PageTransitionsTheme(
        builders: {TargetPlatform.android: _NativeTransitionProbe(nativeCalls)},
      ),
    );
  });

  testWidgets('直播间转场使用不透明表面且不添加整页重绘边界', (tester) async {
    final primary = AnimationController(vsync: tester, value: 1);
    final secondary = AnimationController(vsync: tester);
    final route = SlivePageRoute<void>(
      builder: (_) => const SizedBox.shrink(),
      isLiveRoom: true,
    );
    const page = SizedBox(key: _pageKey);
    late Widget result;
    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            platform: TargetPlatform.android,
            scaffoldBackgroundColor: const Color(0x80F6F3ED),
          ),
          home: Builder(
            builder: (context) {
              result = route.buildTransitions(
                context,
                primary,
                secondary,
                page,
              );
              return result;
            },
          ),
        ),
      );
      final clip = result as ClipRect;
      final slide = clip.child! as SlideTransition;
      final surface = slide.child! as ColoredBox;
      expect(surface.color.a, 1);
      expect(surface.child, same(page));
      expect(slide.child, isNot(isA<RepaintBoundary>()));
      expect(slide.transformHitTests, isFalse);
      expect(find.byType(Opacity), findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      primary.dispose();
      secondary.dispose();
    }
  });

  testWidgets('Android直播间返回首帧立即右移，后续帧连续且下层不动', (tester) async {
    await _withNavigator(tester, (h) async {
      Get.toNamed<int>('/live');
      await tester.pumpAndSettle();
      final page = find.byKey(const ValueKey('/live'));
      final initial = tester.getTopLeft(page).dx;
      final home = tester.getTopLeft(find.byKey(_homeKey, skipOffstage: false));
      Get.back();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final first = tester.getTopLeft(page).dx;
      await tester.pump(const Duration(milliseconds: 48));
      final second = tester.getTopLeft(page).dx;
      expect(first, greaterThan(initial));
      expect(second, greaterThan(first));
      expect(
        tester.getTopLeft(find.byKey(_homeKey, skipOffstage: false)),
        home,
      );
      expect(find.byType(Opacity), findsNothing);
      await tester.pumpAndSettle();
    });
  });

  testWidgets('直播间从普通Material首页进入时下层路由也保持静止', (tester) async {
    await _withNavigator(tester, (h) async {
      final before = tester.getTopLeft(find.byKey(_homeKey));
      Get.toNamed<int>('/live');
      await tester.pump();
      await tester.pump(SliveMotion.route * 0.5);
      expect(
        tester.getTopLeft(find.byKey(_homeKey, skipOffstage: false)),
        before,
      );
      expect(h.routes.single.secondaryAnimation!.isDismissed, isTrue);
      final liveOffset = tester
          .getTopLeft(find.byKey(const ValueKey('/live')))
          .dx;
      expect(liveOffset, greaterThan(0));
      expect(
        liveOffset,
        lessThan(tester.getSize(find.byKey(const ValueKey('/live'))).width),
      );
      await tester.pumpAndSettle();
    });
  });

  testWidgets('普通页面覆盖直播间时不委托转场或移动下层纹理', (tester) async {
    await _withNavigator(tester, (h) async {
      Get.toNamed<int>('/live');
      await tester.pumpAndSettle();
      final live = h.routes.single;
      final page = find.byKey(const ValueKey('/live'), skipOffstage: false);
      final before = tester.getTopLeft(page);
      Get.toNamed<int>('/plain');
      await tester.pump();
      await tester.pump(SliveMotion.route * 0.5);
      expect(live.receivedTransition, isNull);
      expect(live.secondaryAnimation!.isDismissed, isTrue);
      expect(tester.getTopLeft(page), before);
      await tester.pumpAndSettle();
      Get.back();
      await tester.pump();
      await tester.pump(SliveMotion.route * 0.5);
      expect(tester.getTopLeft(page), before);
      await tester.pumpAndSettle();
    });
  });

  testWidgets('Android关闭动画时只保留不透明页面底色', (tester) async {
    final primary = AnimationController(vsync: tester);
    final secondary = AnimationController(vsync: tester);
    final route = SlivePageRoute<void>(
      builder: (_) => const SizedBox.shrink(),
      isLiveRoom: true,
    );
    late Widget result;
    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Builder(
              builder: (context) {
                result = route.buildTransitions(
                  context,
                  primary,
                  secondary,
                  const SizedBox(key: _pageKey),
                );
                return result;
              },
            ),
          ),
        ),
      );
      expect(result, isA<ColoredBox>());
      expect((result as ColoredBox).child, isA<SizedBox>());
      expect(find.byKey(_pageKey), findsOneWidget);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      primary.dispose();
      secondary.dispose();
    }
  });

  testWidgets('iOS原生边缘返回可取消再完成，顶层跟手且下层保持静止', (tester) async {
    await _withNavigator(
      tester,
      (h) async {
        Get.toNamed<int>('/live');
        await tester.pumpAndSettle();
        final route = h.routes.single;
        final controller = h.controllers.single;
        final page = find.byKey(const ValueKey('/live'));
        final home = find.byKey(_homeKey, skipOffstage: false);
        final homeOffset = tester.getTopLeft(home);
        expect(find.byType(CupertinoPageTransition), findsWidgets);
        expect(route.popGestureEnabled, isTrue);

        final cancelled = await tester.startGesture(const Offset(1, 300));
        await cancelled.moveBy(const Offset(30, 0));
        await tester.pump();
        await cancelled.moveBy(const Offset(100, 0));
        await tester.pump();
        expect(Get.key.currentState!.userGestureInProgress, isTrue);
        expect(tester.getTopLeft(page).dx, greaterThan(0));
        expect(tester.getTopLeft(home), homeOffset);
        await tester.pump(const Duration(milliseconds: 250));
        await cancelled.up();
        await tester.pumpAndSettle();
        expect(Get.currentRoute, '/live');
        expect(controller.closeCalls, 0);
        expect(tester.getTopLeft(page).dx, 0);

        await tester.timedDragFrom(
          const Offset(1, 300),
          Offset(tester.getSize(page).width * 0.8, 0),
          const Duration(milliseconds: 500),
        );
        await tester.pumpAndSettle();
        expect(Get.currentRoute, '/');
        expect(controller.closeCalls, 1);
        expect(Get.isRegistered<_RouteProbe>(tag: '/live'), isFalse);
        expect(tester.getTopLeft(home), homeOffset);
      },
      platform: TargetPlatform.iOS,
    );
  });

  testWidgets('iOS关闭动画仍保留边缘返回手势，拖动时视觉位置不变', (tester) async {
    await _withNavigator(
      tester,
      (h) async {
        Get.toNamed<int>('/live');
        await tester.pumpAndSettle();
        final page = find.byKey(const ValueKey('/live'));
        final initial = tester.getTopLeft(page);
        final gesture = await tester.startGesture(const Offset(1, 300));
        await gesture.moveBy(const Offset(30, 0));
        await gesture.moveBy(const Offset(500, 0));
        await tester.pump();
        expect(Get.key.currentState!.userGestureInProgress, isTrue);
        expect(tester.getTopLeft(page), initial);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(Get.currentRoute, '/');
        expect(h.controllers.single.closeCalls, 1);
      },
      platform: TargetPlatform.iOS,
      disableAnimations: true,
    );
  });

  testWidgets('iOS边缘返回尊重PopScope，禁止退出时不释放当前依赖', (tester) async {
    await _withNavigator(
      tester,
      (h) async {
        Get.toNamed<int>('/live');
        await tester.pumpAndSettle();
        expect(h.routes.single.popGestureEnabled, isFalse);
        await tester.timedDragFrom(
          const Offset(1, 300),
          const Offset(650, 0),
          const Duration(milliseconds: 300),
        );
        await tester.pumpAndSettle();
        expect(Get.currentRoute, '/live');
        expect(h.controllers.single.closeCalls, 0);
        expect(Get.key.currentState!.userGestureInProgress, isFalse);
      },
      platform: TargetPlatform.iOS,
      canPop: false,
    );
  });
}

final _site = Site(
  id: 'route-fixture',
  name: 'fixture',
  logo: '',
  iconData: Icons.live_tv,
  liveSite: LiveSite(),
);

Future<void> _withNavigator(
  WidgetTester tester,
  Future<void> Function(_RouteHarness harness) body, {
  TargetPlatform platform = TargetPlatform.android,
  bool disableAnimations = false,
  bool canPop = true,
  PageTransitionsTheme? transitions,
}) async {
  Get.testMode = false;
  final harness = _RouteHarness(canPop);
  final observer = GetObserver(null, Get.routing);
  try {
    await tester.pumpWidget(
      ValueListenableBuilder(
        valueListenable: harness.brightness,
        builder: (context, brightness, _) => MaterialApp(
          navigatorKey: Get.key,
          navigatorObservers: [observer],
          theme: ThemeData(
            platform: platform,
            brightness: brightness,
            scaffoldBackgroundColor: const Color(0x80F6F3ED),
            pageTransitionsTheme: transitions ?? const PageTransitionsTheme(),
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: disableAnimations),
            child: child!,
          ),
          home: const SizedBox.expand(key: _homeKey),
          onGenerateRoute: harness.onGenerateRoute,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await body(harness);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    harness.brightness.dispose();
    Get.reset();
  }
}

class _RouteHarness {
  _RouteHarness(this.canPop);

  final bool canPop;
  final brightness = ValueNotifier(Brightness.light);
  final routes = <SlivePageRoute<int>>[];
  final controllers = <_RouteProbe>[];
  int bindingCalls = 0;
  int builderCalls = 0;

  Route<dynamic> onGenerateRoute(RouteSettings settings) {
    final name = settings.name!;
    final path = Uri.parse(name).path;
    final route = SlivePageRoute<int>(
      settings: settings,
      isLiveRoom: path == '/live',
      bindings: () {
        bindingCalls++;
        final controller = Get.put(
          _RouteProbe(settings.arguments),
          tag: name,
        );
        controllers.add(controller);
      },
      builder: (_) {
        builderCalls++;
        final controller = Get.find<_RouteProbe>(tag: name);
        return PopScope(
          canPop: canPop,
          child: SizedBox.expand(
            key: ValueKey<String>(name),
            child: ColoredBox(
              color: Colors.blue,
              child: Center(child: Text(controller.arguments.toString())),
            ),
          ),
        );
      },
    );
    routes.add(route);
    return route;
  }
}

class _RouteProbe extends GetxController {
  _RouteProbe(this.arguments);

  final Object? arguments;
  Object? argumentsAtInit;
  int initCalls = 0;
  int closeCalls = 0;

  @override
  void onInit() {
    initCalls++;
    argumentsAtInit = Get.arguments;
    super.onInit();
  }

  @override
  void onClose() {
    closeCalls++;
    super.onClose();
  }
}

class _NativeTransitionProbe extends PageTransitionsBuilder {
  const _NativeTransitionProbe(this.calls);

  final List<String?> calls;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    calls.add(route.settings.name);
    return child;
  }
}
