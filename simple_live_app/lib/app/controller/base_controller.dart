import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:simple_live_app/app/log.dart';

import 'package:flutter_easyrefresh/easy_refresh.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

class BaseController extends GetxController {
  /// 加载中，更新页面
  var pageLoadding = false.obs;

  /// 加载中,不会更新页面
  var loadding = false;

  /// 空白页面
  var pageEmpty = false.obs;

  /// 页面错误
  var pageError = false.obs;

  /// 未登录
  var notLogin = false.obs;

  /// 错误信息
  var errorMsg = "".obs;

  /// 显示错误
  /// * [msg] 错误信息
  /// * [showPageError] 显示页面错误
  /// * 只在第一页加载错误时showPageError=true，后续页加载错误时使用Toast弹出通知
  void handleError(Object exception, {bool showPageError = false}) {
    Log.e(exception.toString(), StackTrace.current);
    var msg = exceptionToString(exception);

    if (showPageError) {
      pageError.value = true;
      errorMsg.value = msg;
    } else {
      SmartDialog.showToast(exceptionToString(msg));
    }
  }

  String exceptionToString(Object exception) {
    return exception.toString().replaceAll("Exception:", "");
  }

  void onLogin() {}
  void onLogout() {}
}

class BasePageController<T> extends BaseController {
  final ScrollController scrollController = ScrollController();
  final EasyRefreshController easyRefreshController = EasyRefreshController();
  int currentPage = 1;
  int count = 0;
  int maxPage = 0;
  int pageSize = 24;
  var canLoadMore = false.obs;
  var list = <T>[].obs;
  int _dataGeneration = 0;
  Object? _refreshEntrypointToken;
  Future<void> Function()? _refreshEntrypoint;

  /// 将顶部重复点击连接到当前挂载的刷新组件。
  ///
  /// 返回的 token 必须交给 [unbindRefreshEntrypoint]，这样旧组件卸载时不会
  /// 清掉同一控制器上后来挂载的新组件。
  Object bindRefreshEntrypoint(Future<void> Function() entrypoint) {
    final token = Object();
    _refreshEntrypointToken = token;
    _refreshEntrypoint = entrypoint;
    return token;
  }

  void unbindRefreshEntrypoint(Object token) {
    if (!identical(_refreshEntrypointToken, token)) return;
    _refreshEntrypointToken = null;
    _refreshEntrypoint = null;
  }

  /// 更换数据源时同时重置分页和请求归属，旧请求不能提交结果或结束新加载。
  /// 返回的代次可用于重建与旧数据源绑定的刷新组件。
  @protected
  int resetData() {
    _dataGeneration++;
    loadding = false;
    currentPage = 1;
    list.clear();
    canLoadMore.value = false;
    pageLoadding.value = false;
    pageEmpty.value = false;
    pageError.value = false;
    notLogin.value = false;
    errorMsg.value = '';
    return _dataGeneration;
  }

  Future<void> refreshData() => _loadPage(1, replaceOnSuccess: true);

  Future<void> loadData() =>
      _loadPage(currentPage, replaceOnSuccess: currentPage == 1);

  Future<void> _loadPage(
    int requestedPage, {
    required bool replaceOnSuccess,
  }) async {
    // 这个 guard 必须位于 try/finally 之外。并发调用直接返回时不能执行
    // 正在进行的请求所拥有的 finally，否则会提前释放 loadding。
    if (loadding || isClosed) return;
    final generation = _dataGeneration;
    loadding = true;

    final isFirstPage = requestedPage == 1;
    try {
      pageError.value = false;
      pageEmpty.value = false;
      notLogin.value = false;
      // 已有数据刷新时保留旧列表，避免整页卡片销毁、闪白和重复图片解码。
      pageLoadding.value = isFirstPage && list.isEmpty;

      final result = await getData(requestedPage, pageSize);
      if (generation != _dataGeneration) return;
      // 只有请求成功后才推进页码；失败时 currentPage 保持原 next 页，便于重试。
      if (result.isNotEmpty) {
        currentPage = requestedPage + 1;
        canLoadMore.value = true;
        pageEmpty.value = false;
      } else {
        currentPage = requestedPage;
        canLoadMore.value = false;
        if (isFirstPage) {
          pageEmpty.value = true;
        }
      }

      if (replaceOnSuccess) {
        list.value = List<T>.of(result);
      } else if (result.isNotEmpty) {
        list.addAll(result);
      }
    } catch (e) {
      // 刷新请求尚未成功前不触碰旧列表、currentPage 或 canLoadMore，因此失败
      // 后仍保留原数据和原 next 页码；第一页空列表仍显示页面错误。
      if (generation == _dataGeneration) {
        handleError(e, showPageError: isFirstPage && list.isEmpty);
      }
    } finally {
      if (generation == _dataGeneration) {
        loadding = false;
        pageLoadding.value = false;
      }
    }
  }

  Future<List<T>> getData(int page, int pageSize) async {
    return [];
  }

  void scrollToTopOrRefresh() {
    if (isClosed) return;
    if (scrollController.hasClients && scrollController.offset > 0) {
      final distance = scrollController.offset;
      final durationMs = (220 + distance / 24).round().clamp(220, 520);
      scrollController.animateTo(
        0,
        duration: Duration(milliseconds: durationMs),
        curve: Curves.easeOutCubic,
      );
      return;
    }

    final refreshEntrypoint = _refreshEntrypoint;
    if (refreshEntrypoint != null) {
      unawaited(refreshEntrypoint());
      return;
    }
    // EasyRefresh 没有显式解绑旧 State；没有挂载的列表时不调用旧入口。
    if (scrollController.hasClients) {
      easyRefreshController.callRefresh();
    }
  }

  @override
  void onClose() {
    _dataGeneration++;
    _refreshEntrypointToken = null;
    _refreshEntrypoint = null;
    scrollController.dispose();
    easyRefreshController.dispose();
    super.onClose();
  }
}
