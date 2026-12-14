import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/services/app_shutdown_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:window_manager/window_manager.dart';

class WindowService extends GetxService {
  WindowService({Window? window}) : _window = window {
    if (window != null) _attachListener();
  }

  static WindowService get instance => Get.find<WindowService>();

  final RxBool isPIP = false.obs;
  final RxBool isMaximized = false.obs;
  final RxBool isFullScreen = false.obs;
  final RxBool isFocused = true.obs;

  Window? _window;
  ListenerId? _listenerId;
  bool _allowClose = false;

  Window get window => _window ?? (throw StateError('应用窗口尚未初始化'));

  @override
  void onClose() {
    final listenerId = _listenerId;
    if (listenerId != null) _window?.removeListener(listenerId);
    _listenerId = null;
    super.onClose();
  }

  Future<void> init() async {
    _window ??= _findApplicationWindow();
    if (_window == null) {
      // The desktop runners show their host window after the first Flutter
      // frame. Windows may have no current window until that point.
      await WidgetsBinding.instance.endOfFrame;
      _window = _findApplicationWindow();
    }
    final appWindow = window;
    _attachListener();

    appWindow.minimumSize = const Size(280, 280).toNative();
    appWindow.title = 'Slive';
    // Linux 的系统标题栏保持隐藏，全屏与小窗由应用窗口壳控制。
    appWindow.titleBarStyle =
        Platform.isLinux ? TitleBarStyle.hidden : TitleBarStyle.normal;
    appWindow.isWindowControlButtonsVisible = !Platform.isLinux;
    if (appWindow.isFullScreen) appWindow.isFullScreen = false;
    if (appWindow.isMaximized) appWindow.unmaximize();
    if (appWindow.isMinimized) appWindow.restore();
    await resize();
    _syncWindowState();
    appWindow.show();
    appWindow.focus();
    isFocused.value = true;
  }

  Window? _findApplicationWindow() {
    final manager = WindowManager.instance;
    final current = manager.getCurrent();
    if (current != null) return current;
    final windows = manager.getAll();
    return windows.length == 1 ? windows.single : null;
  }

  void _attachListener() {
    _listenerId ??= window.addListener(_handleWindowEvent);
  }

  Future<void> resize() async {
    final width = LocalStorageService.instance
        .getValue(LocalStorageService.kWindowWidth, 1280.0);
    final height = LocalStorageService.instance
        .getValue(LocalStorageService.kWindowHeight, 720.0);
    final x = LocalStorageService.instance
        .getValue(LocalStorageService.kWindowX, 320.0);
    final y = LocalStorageService.instance
        .getValue(LocalStorageService.kWindowY, 180.0);
    window.bounds = Rect.fromLTWH(x, y, width, height).toNative();
  }

  Future<void> toggleMaximize() async {
    if (window.isMaximized) {
      window.unmaximize();
    } else {
      window.maximize();
    }
    isMaximized.value = window.isMaximized;
  }

  Future<void> minimize() async {
    window.minimize();
  }

  Future<void> close() async {
    window.close();
  }

  /// Called by AppShutdownService after pending storage and history are flushed.
  Future<void> closeAfterFlush() async {
    _allowClose = true;
    var accepted = false;
    try {
      accepted = window.close();
      if (!accepted) throw StateError('无法关闭应用窗口');
    } finally {
      if (!accepted) _allowClose = false;
    }
  }

  void setPIP(bool value) {
    isPIP.value = value;
  }

  void setFullScreenState(bool value) {
    isFullScreen.value = value;
  }

  void _syncWindowState() {
    isMaximized.value = window.isMaximized;
    isFullScreen.value = window.isFullScreen;
    isFocused.value = window.isFocused;
  }

  Future<void> _handleWindowEvent(WindowEvent event) async {
    switch (event) {
      case WindowCloseRequestedEvent(:final request):
        if (!_allowClose) {
          request.cancel();
          await AppShutdownService.instance.requestExit();
        }
      case WindowBlurredEvent():
        isFocused.value = false;
      case WindowFocusedEvent():
        isFocused.value = true;
      case WindowEnteredFullScreenEvent():
        isFullScreen.value = true;
      case WindowExitedFullScreenEvent():
        isFullScreen.value = false;
      case WindowMaximizedEvent():
        isMaximized.value = true;
      case WindowMinimizedEvent():
        isFocused.value = false;
      case WindowRestoredEvent():
        _syncWindowState();
      case WindowMovedEvent() || WindowResizedEvent():
        if (!isPIP.value) _saveBounds(window.bounds.toRect());
      default:
        break;
    }
  }

  void _saveBounds(Rect bounds) {
    LocalStorageService.instance
        .setValue(LocalStorageService.kWindowX, bounds.left);
    LocalStorageService.instance
        .setValue(LocalStorageService.kWindowY, bounds.top);
    LocalStorageService.instance
        .setValue(LocalStorageService.kWindowWidth, bounds.width);
    LocalStorageService.instance
        .setValue(LocalStorageService.kWindowHeight, bounds.height);
  }
}
