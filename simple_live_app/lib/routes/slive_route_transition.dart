import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoRouteTransitionMixin;
import 'package:get/get.dart' show PageRouteReportMixin;
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/theme/slive_theme.dart';

/// 页面使用同一套 Material 路由；依赖仍随所属路由创建和释放。
class SlivePageRoute<T> extends MaterialPageRoute<T>
    with PageRouteReportMixin<T> {
  SlivePageRoute({
    required super.builder,
    super.settings,
    this.bindings,
    this.isLiveRoom = false,
  }) : super(allowSnapshotting: !isLiveRoom);

  final VoidCallback? bindings;
  final bool isLiveRoom;
  Widget? _child;

  @override
  Widget buildContent(BuildContext context) {
    if (_child == null) {
      bindings?.call();
      _child = super.buildContent(context);
    }
    return _child!;
  }

  @override
  Duration get transitionDuration => SliveMotion.route;

  @override
  Duration get reverseTransitionDuration => SliveMotion.route;

  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) =>
      !isLiveRoom &&
      !(nextRoute is SlivePageRoute && nextRoute.isLiveRoom) &&
      super.canTransitionTo(nextRoute);

  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) =>
      !isLiveRoom && super.canTransitionFrom(previousRoute);

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      isLiveRoom ? null : super.delegatedTransition;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (!isLiveRoom) {
      return super.buildTransitions(
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }
    // 原生视频纹理只移动顶层页面，不截图、不带动下层路由。
    final surface = ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor.withValues(alpha: 1),
      child: child,
    );
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final platform = Theme.of(context).platform;
    if (platform == TargetPlatform.iOS || platform == TargetPlatform.macOS) {
      return CupertinoRouteTransitionMixin.buildPageTransitions<T>(
        this,
        context,
        disableAnimations ? kAlwaysCompleteAnimation : animation,
        kAlwaysDismissedAnimation,
        surface,
      );
    }
    if (disableAnimations) return surface;
    return ClipRect(
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero)
            .animate(
              CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
                reverseCurve: Curves.easeInCubic,
              ),
            ),
        transformHitTests: false,
        child: surface,
      ),
    );
  }
}
