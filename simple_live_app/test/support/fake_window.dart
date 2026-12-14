import 'dart:async';

import 'package:window_manager/window_manager.dart';

class FakeWindow implements Window {
  final calls = <String>[];
  bool maximized = false;
  bool closeResult = true;
  FutureOr<void> Function(WindowEvent)? listener;

  @override
  final WindowId id = 1;

  @override
  bool isFullScreen = false;

  @override
  bool isFocused = true;

  @override
  bool get isMaximized {
    calls.add('isMaximized');
    return maximized;
  }

  @override
  void maximize() {
    calls.add('maximize');
    maximized = true;
  }

  @override
  void unmaximize() {
    calls.add('unmaximize');
    maximized = false;
  }

  @override
  void minimize() {
    calls.add('minimize');
  }

  @override
  bool close() {
    calls.add('close');
    return closeResult;
  }

  @override
  ListenerId addListener(FutureOr<void> Function(WindowEvent) callback) {
    listener = callback;
    return 1;
  }

  @override
  bool removeListener(ListenerId listenerId) {
    calls.add('removeListener');
    listener = null;
    return true;
  }

  Future<void> emit(WindowEvent event) async {
    await listener?.call(event);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
