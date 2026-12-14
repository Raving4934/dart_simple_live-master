import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show AsyncCallback;
import 'package:simple_live_app/app/theme/legacy_material.dart';
import 'package:flutter_easyrefresh/easy_refresh.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/widgets/status/app_empty_widget.dart';
import 'package:simple_live_app/widgets/status/app_error_widget.dart';
import 'package:simple_live_app/widgets/status/app_loadding_widget.dart';

/// Slive 高频列表统一使用的平台原生滚动物理。
///
/// iOS/macOS 保留系统弹性，其它平台使用直接的边界减速；始终允许内容不足
/// 一屏时下拉刷新。
ScrollPhysics get slivePlatformScrollPhysics =>
    Platform.isIOS || Platform.isMacOS
        ? const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics())
        : const ClampingScrollPhysics(parent: AlwaysScrollableScrollPhysics());

/// 首页、关注、分类共用的原生刷新容器。
///
/// 加载更多仅在纵向 fling 完全结束后触发，避免滚动过程中网络回调、列表追加
/// 和图片解码同时抢占帧预算。没有 [onLoad] 时只提供原生下拉刷新。
class SliveNativeRefreshView extends StatefulWidget {
  const SliveNativeRefreshView({
    required this.onRefresh,
    required this.child,
    this.refreshController,
    this.onLoad,
    this.canLoadMore,
    this.isLoading,
    this.firstRefresh = false,
    this.loadTriggerExtent = 560,
    super.key,
  });

  final RefreshCallback onRefresh;
  final BasePageController? refreshController;
  final Widget child;
  final AsyncCallback? onLoad;
  final bool Function()? canLoadMore;
  final bool Function()? isLoading;
  final bool firstRefresh;
  final double loadTriggerExtent;

  @override
  State<SliveNativeRefreshView> createState() => _SliveNativeRefreshViewState();
}

class _SliveNativeRefreshViewState extends State<SliveNativeRefreshView> {
  bool _initialRefreshRequested = false;
  Completer<void>? _loadCompletion;
  Future<void>? _refreshTask;
  Future<void>? _showTask;
  Object? _refreshBindingToken;
  final GlobalKey<RefreshIndicatorState> _refreshIndicatorKey =
      GlobalKey<RefreshIndicatorState>();

  @override
  void initState() {
    super.initState();
    _bindRefreshEntrypoint();
    _scheduleInitialRefresh();
  }

  @override
  void didUpdateWidget(covariant SliveNativeRefreshView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.refreshController, widget.refreshController)) {
      _unbindRefreshEntrypoint(oldWidget.refreshController);
      _bindRefreshEntrypoint();
    }
    if (!oldWidget.firstRefresh && widget.firstRefresh) {
      _scheduleInitialRefresh();
    }
  }

  void _bindRefreshEntrypoint() {
    final controller = widget.refreshController;
    if (controller == null) return;
    _refreshBindingToken = controller.bindRefreshEntrypoint(_showRefresh);
  }

  void _unbindRefreshEntrypoint(BasePageController? controller) {
    final token = _refreshBindingToken;
    if (controller != null && token != null) {
      controller.unbindRefreshEntrypoint(token);
    }
    _refreshBindingToken = null;
  }

  void _scheduleInitialRefresh() {
    if (!widget.firstRefresh || _initialRefreshRequested) return;
    _initialRefreshRequested = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_refresh());
      }
    });
  }

  Future<void> _loadMore(AsyncCallback load) async {
    final completion = Completer<void>();
    _loadCompletion = completion;
    try {
      await load();
    } finally {
      _loadCompletion = null;
      // 该信号只表示分页已结束，不吞掉 onLoad 的异常，也不把异常重复
      // 传给排队的刷新。失败处理仍由原分页调用链负责。
      completion.complete();
    }
  }

  Future<void> _refresh() {
    return _refreshTask ??= _refreshAfterLoad().whenComplete(() {
      _refreshTask = null;
    });
  }

  /// 供控制器的顶部重复点击使用。通过 RefreshIndicator.show 进入同一条
  /// onRefresh 回调链，不绕过原生反馈直接调用业务 refreshData。
  Future<void> _showRefresh() {
    return _showTask ??= _showRefreshIndicator().whenComplete(() {
      _showTask = null;
    });
  }

  Future<void> _showRefreshIndicator() async {
    if (!mounted) return;
    // 先显示反馈，分页等待统一由 onRefresh -> _refreshAfterLoad 处理。
    // 不能等到慢分页结束才让顶部点击产生可见反馈。

    final indicator = _refreshIndicatorKey.currentState;
    if (indicator == null) {
      // 首帧尚未把 RefreshIndicator 挂上时，仍复用串行 _refresh 任务；
      // 正常挂载后的顶部点击都会走 show() 保留原生反馈。
      await _refresh();
      return;
    }
    await indicator.show();
  }

  Future<void> _refreshAfterLoad() async {
    // BasePageController 在 loadding 时会直接忽略刷新；先等待已发出的
    // 分页结束，并在这段等待/刷新期间阻止新的分页，避免刷新手势被吞掉。
    final loadCompletion = _loadCompletion;
    if (loadCompletion != null) {
      await loadCompletion.future;
    }
    if (mounted) {
      await widget.onRefresh();
    }
  }

  @override
  void dispose() {
    _unbindRefreshEntrypoint(widget.refreshController);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        final load = widget.onLoad;
        final metrics = notification.metrics;
        if (load != null &&
            notification is ScrollEndNotification &&
            notification.depth == 0 &&
            _loadCompletion == null &&
            _refreshTask == null &&
            _showTask == null &&
            metrics.axis == Axis.vertical &&
            metrics.extentAfter < widget.loadTriggerExtent &&
            metrics.pixels > 0 &&
            (widget.canLoadMore?.call() ?? true) &&
            !(widget.isLoading?.call() ?? false)) {
          unawaited(_loadMore(load));
        }
        return false;
      },
      child: RefreshIndicator.adaptive(
        key: _refreshIndicatorKey,
        onRefresh: _refresh,
        child: widget.child,
      ),
    );
  }
}

class PageGridView extends StatelessWidget {
  const PageGridView({
    required this.itemBuilder,
    required this.pageController,
    required this.crossAxisCount,
    this.padding,
    this.firstRefresh = false,
    this.showPageLoadding = false,
    this.onLoginSuccess,
    this.crossAxisSpacing = 0.0,
    this.mainAxisSpacing = 0.0,
    this.showPCRefreshButton = true,
    this.mainAxisExtent,
    this.cacheExtent = 360,
    this.useNativeScrollPhysics,
    super.key,
  });

  final BasePageController pageController;
  final IndexedWidgetBuilder itemBuilder;
  final EdgeInsets? padding;
  final bool firstRefresh;
  final Function()? onLoginSuccess;
  final bool showPageLoadding;
  final double crossAxisSpacing;
  final double mainAxisSpacing;
  final int crossAxisCount;
  final bool showPCRefreshButton;
  final double? mainAxisExtent;
  final double cacheExtent;

  /// 未指定时 Android 默认使用原生刷新和滚动物理，避免详情、搜索、历史页
  /// 继续被旧版 EasyRefresh 套用弹性减速。其它平台保持原有默认行为，
  /// 首页等显式指定的页面不受影响；false 仍可选择兼容模式。
  final bool? useNativeScrollPhysics;

  bool get _isDesktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  @override
  Widget build(BuildContext context) {
    final useNativeScroll = useNativeScrollPhysics ??
        Theme.of(context).platform == TargetPlatform.android;
    // 网格和状态层分开订阅：加载/错误状态切换不再重建刷新容器与 GridView。
    // 兼容模式仍直接将 ScrollView 交给 EasyRefresh，避免无界嵌套 viewport。
    return Stack(
      children: [
        Obx(
          () => useNativeScroll
              ? _buildNativeScrollable()
              : EasyRefresh(
                  header: MaterialHeader(
                    completeDuration: const Duration(milliseconds: 400),
                  ),
                  footer: MaterialFooter(
                    completeDuration: const Duration(milliseconds: 400),
                  ),
                  scrollController: pageController.scrollController,
                  controller: pageController.easyRefreshController,
                  firstRefresh: firstRefresh,
                  onLoad: pageController.loadData,
                  onRefresh: pageController.refreshData,
                  child: _buildGrid(),
                ),
        ),
        Positioned.fill(
          child: Obx(
            () => Stack(children: _buildStatusLayer()),
          ),
        ),
      ],
    );
  }

  Widget _buildNativeScrollable() {
    return SliveNativeRefreshView(
      refreshController: pageController,
      onRefresh: () async {
        await pageController.refreshData();
      },
      onLoad: () async {
        await pageController.loadData();
      },
      canLoadMore: () => pageController.canLoadMore.value,
      isLoading: () => pageController.loadding,
      firstRefresh: firstRefresh,
      child: _buildGrid(
        controller: pageController.scrollController,
        physics: slivePlatformScrollPhysics,
      ),
    );
  }

  Widget _buildGrid({
    ScrollController? controller,
    ScrollPhysics? physics,
  }) {
    final itemCount = pageController.list.length;
    if (mainAxisExtent case final extent?) {
      return GridView.builder(
        controller: controller,
        physics: physics,
        padding: padding,
        scrollCacheExtent: ScrollCacheExtent.pixels(cacheExtent),
        itemCount: itemCount,
        addAutomaticKeepAlives: false,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: crossAxisCount,
          crossAxisSpacing: crossAxisSpacing,
          mainAxisSpacing: mainAxisSpacing,
          mainAxisExtent: extent,
        ),
        itemBuilder: itemBuilder,
      );
    }

    return MasonryGridView.count(
      controller: controller,
      physics: physics,
      padding: padding,
      cacheExtent: cacheExtent,
      itemCount: itemCount,
      itemBuilder: itemBuilder,
      crossAxisCount: crossAxisCount,
      crossAxisSpacing: crossAxisSpacing,
      mainAxisSpacing: mainAxisSpacing,
    );
  }

  List<Widget> _buildStatusLayer() {
    final hasItems = pageController.list.isNotEmpty;
    final canUseDesktopActions = _isDesktop &&
        hasItems &&
        pageController.canLoadMore.value &&
        !pageController.pageLoadding.value &&
        !pageController.pageEmpty.value;

    return [
      if (canUseDesktopActions)
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Center(
            child: TextButton(
              onPressed: pageController.loadData,
              child: const Text('加载更多'),
            ),
          ),
        ),
      if (canUseDesktopActions && showPCRefreshButton)
        Positioned(
          bottom: 12,
          right: 12,
          child: IconButton(
            style: IconButton.styleFrom(
              backgroundColor: Get.theme.cardColor.withAlpha(200),
              elevation: 0,
            ),
            onPressed: pageController.refreshData,
            icon: const Icon(Icons.refresh),
          ),
        ),
      if (!hasItems && pageController.pageEmpty.value)
        Positioned.fill(
          child: AppEmptyWidget(onRefresh: pageController.refreshData),
        ),
      if (!hasItems && showPageLoadding && pageController.pageLoadding.value)
        const Positioned.fill(child: AppLoaddingWidget()),
      if (!hasItems && pageController.pageError.value)
        Positioned.fill(
          child: AppErrorWidget(
            errorMsg: pageController.errorMsg.value,
            onRefresh: pageController.refreshData,
          ),
        ),
    ];
  }
}
