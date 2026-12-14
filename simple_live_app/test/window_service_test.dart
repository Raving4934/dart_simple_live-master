import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/services/app_shutdown_service.dart';
import 'package:simple_live_app/services/window_service.dart';
import 'package:window_manager/window_manager.dart';

import 'support/fake_window.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  test(
    'native close waits for shutdown before allowing the final close',
    () async {
      final shutdown = _GatedShutdownService();
      Get.put<AppShutdownService>(shutdown);
      final window = FakeWindow();
      Get.put(WindowService(window: window));
      final initialRequest = _CloseRequest();

      final closing = window.emit(
        WindowCloseRequestedEvent(windowId: window.id, request: initialRequest),
      );

      expect(initialRequest.isCancelled, isTrue);
      expect(window.calls, isNot(contains('close')));

      shutdown.completion.complete();
      await closing;
      expect(window.calls, contains('close'));
      final finalRequest = _CloseRequest();
      await window.emit(
        WindowCloseRequestedEvent(windowId: window.id, request: finalRequest),
      );
      expect(finalRequest.isCancelled, isFalse);

      expect(shutdown.requests, 1);
    },
  );

  test(
    'restoring a window clears the maximized state and updates focus',
    () async {
      final window = FakeWindow()..maximized = true;
      final service = Get.put(WindowService(window: window));
      await window.emit(WindowMaximizedEvent(windowId: window.id));
      expect(service.isMaximized.value, isTrue);

      window.maximized = false;
      window.isFocused = true;
      await window.emit(WindowRestoredEvent(windowId: window.id));
      expect(service.isMaximized.value, isFalse);
      expect(service.isFocused.value, isTrue);

      await Get.delete<WindowService>(force: true);
      expect(window.listener, isNull);
    },
  );
}

class _GatedShutdownService extends AppShutdownService {
  final completion = Completer<void>();
  int requests = 0;

  @override
  Future<void> requestExit() {
    requests++;
    return completion.future.then(
      (_) => WindowService.instance.closeAfterFlush(),
    );
  }
}

class _CloseRequest implements EventRequest {
  @override
  bool isCancelled = false;

  @override
  bool cancel() {
    isCancelled = true;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
