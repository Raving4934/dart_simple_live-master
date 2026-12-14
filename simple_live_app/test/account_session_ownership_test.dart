import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as webview;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:hive_ce/hive_ce.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/modules/mine/account/account_controller.dart';
import 'package:simple_live_app/modules/mine/account/bilibili/qr_login_controller.dart';
import 'package:simple_live_app/modules/mine/account/bilibili/web_login_controller.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/user_account_cookie_sync_resource.dart';
import 'package:simple_live_app/requests/http_client.dart' as app_http;
import 'package:simple_live_app/services/bilibili_account_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/services/platform_service.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart' as core_http;

import 'support/smart_dialog_host.dart';

const _cookieA = 'fixture_session=account-a';
const _cookieB = 'fixture_session=account-b';
const _notifications = [
  '哔哩哔哩登录已失效，请重新登录',
  '获取哔哩哔哩用户信息失败，可前往账号管理重试',
  '抖音登录已失效，请重新登录',
  '获取抖音登录用户信息失败，可前往账号管理重试',
];

Map<String, dynamic> _biliProfile(String name, int uid) => {
  'code': 0,
  'data': {'uname': name, 'mid': uid},
};

Map<String, dynamic> _douyinProfile(String name) => {
  'data': {'nickname': name, 'id_str': 'fixture-user'},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late LocalStorageService storage;
  late BiliBiliAccountService bilibili;
  late PlatformService platform;
  late BiliBiliSite biliSite;
  late DouyinSite douyinSite;
  late Site originalBiliSite;
  late Site originalDouyinSite;
  late Dio originalAppDio;
  late Dio originalCoreDio;
  late _RequestQueue appRequests;
  late _RequestQueue coreRequests;

  void expectBilibili(String cookie, String name, int uid) {
    expect(
      {
        'cookie': bilibili.cookie,
        'name': bilibili.name.value,
        'uid': bilibili.uid,
        'loggedIn': bilibili.logined.value,
        'storedCookie': storage.settingsBox.get(
          LocalStorageService.kBilibiliCookie,
        ),
        'siteCookie': biliSite.cookie,
        'siteUid': biliSite.userId,
      },
      {
        'cookie': cookie,
        'name': name,
        'uid': uid,
        'loggedIn': cookie.isNotEmpty,
        'storedCookie': cookie,
        'siteCookie': cookie,
        'siteUid': uid,
      },
    );
  }

  void expectDouyin(String cookie, String name) {
    expect(
      {
        'cookie': platform.douyinCookie,
        'name': platform.douyinName.value,
        'loggedIn': platform.douyinLogined.value,
        'storedCookie': storage.settingsBox.get(
          LocalStorageService.kDouyinCookie,
        ),
        'siteCookie': douyinSite.cookie,
      },
      {
        'cookie': cookie,
        'name': name,
        'loggedIn': cookie.isNotEmpty,
        'storedCookie': cookie,
        'siteCookie': cookie,
      },
    );
  }

  setUp(() async {
    Get.testMode = true;
    directory = await Directory.systemTemp.createTemp('account_session_');
    Hive.init(directory.path);
    storage = Get.put(LocalStorageService());
    await storage.init();
    originalBiliSite = Sites.allSites[Constant.kBiliBili]!;
    originalDouyinSite = Sites.allSites[Constant.kDouyin]!;
    biliSite = BiliBiliSite();
    douyinSite = DouyinSite();
    Sites.allSites[Constant.kBiliBili] = _withLiveSite(
      originalBiliSite,
      biliSite,
    );
    Sites.allSites[Constant.kDouyin] = _withLiveSite(
      originalDouyinSite,
      douyinSite,
    );
    originalAppDio = app_http.HttpClient.instance.dio;
    originalCoreDio = core_http.HttpClient.instance.dio;
    appRequests = _RequestQueue();
    coreRequests = _RequestQueue();
    app_http.HttpClient.instance.dio = appRequests.dio;
    core_http.HttpClient.instance.dio = coreRequests.dio;
    bilibili = Get.put(BiliBiliAccountService());
    platform = Get.put(PlatformService());
  });

  tearDown(() async {
    app_http.HttpClient.instance.dio = originalAppDio;
    core_http.HttpClient.instance.dio = originalCoreDio;
    Sites.allSites[Constant.kBiliBili] = originalBiliSite;
    Sites.allSites[Constant.kDouyin] = originalDouyinSite;
    appRequests.close();
    coreRequests.close();
    Get.reset();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  void sessionTest(
    String description,
    Future<void> Function() body, {
    String? notification,
  }) {
    testWidgets(description, (tester) async {
      await pumpSmartDialogHost(tester);
      try {
        await tester.runAsync(body);
        await tester.pump();
        for (final text in _notifications) {
          expect(
            find.text(text),
            text == notification ? findsOneWidget : findsNothing,
          );
        }
      } finally {
        await tester.runAsync(() async {
          bilibili.onDelete();
          platform.onDelete();
          appRequests.finishPending();
          coreRequests.finishPending();
          await Future<void>.delayed(Duration.zero);
        });
        await dismissSmartDialogToasts(tester);
      }
    });
  }

  for (final outcome in ['success', 'expired', 'network error']) {
    sessionTest(
      'Bilibili ignores old $outcome after another account signs in',
      () async {
        bilibili.setCookie(_cookieA);
        final oldLoad = bilibili.loadUserInfo();
        final oldRequest = await appRequests.next();
        bilibili.setCookie(_cookieB);
        final newLoad = bilibili.loadUserInfo();
        final newRequest = await appRequests.next();
        expect(oldRequest.options.headers['Cookie'], _cookieA);
        expect(newRequest.options.headers['Cookie'], _cookieB);
        newRequest.reply(_biliProfile('account B', 202));
        await newLoad;

        oldRequest.finish(outcome, _biliProfile('account A', 101), {
          'code': -101,
        });
        await oldLoad;

        expectBilibili(_cookieB, 'account B', 202);
      },
    );

    sessionTest(
      'Douyin ignores old $outcome after another account signs in',
      () async {
        platform.setDouyinCookie(_cookieA);
        final oldLoad = platform.loadDouyinUserInfo();
        final oldRequest = await coreRequests.next();
        platform.setDouyinCookie(_cookieB);
        final newLoad = platform.loadDouyinUserInfo();
        final newRequest = await coreRequests.next();
        expect(oldRequest.options.headers['Cookie'], _cookieA);
        expect(newRequest.options.headers['Cookie'], _cookieB);
        newRequest.reply(_douyinProfile('account B'));
        await newLoad;

        oldRequest.finish(outcome, _douyinProfile('account A'), {'data': {}});
        await oldLoad;

        expectDouyin(_cookieB, 'account B');
      },
    );
  }

  sessionTest('Bilibili logout rejects a pending successful profile', () async {
    bilibili.setCookie(_cookieA);
    final loading = bilibili.loadUserInfo();
    final request = await appRequests.next();
    bilibili.logout();

    request.reply(_biliProfile('logged out account', 101));
    await loading;

    expectBilibili('', '未登录', 0);
  });

  sessionTest('Douyin logout rejects a pending successful profile', () async {
    platform.setDouyinCookie(_cookieA);
    final loading = platform.loadDouyinUserInfo();
    final request = await coreRequests.next();
    platform.douyinLogout();

    request.reply(_douyinProfile('logged out account'));
    await loading;

    expectDouyin('', '未登录');
  });

  for (final outcome in ['success', 'expired']) {
    sessionTest('Bilibili rejects $outcome from before A to B to A', () async {
      bilibili.setCookie(_cookieA);
      final oldLoad = bilibili.loadUserInfo();
      final oldRequest = await appRequests.next();
      bilibili.setCookie(_cookieB);
      bilibili.logout();
      bilibili.setCookie(_cookieA);
      final currentLoad = bilibili.loadUserInfo();
      (await appRequests.next()).reply(_biliProfile('current A', 303));
      await currentLoad;

      oldRequest.finish(outcome, _biliProfile('previous A', 101), {
        'code': -101,
      });
      await oldLoad;

      expectBilibili(_cookieA, 'current A', 303);
    });

    sessionTest('Douyin rejects $outcome from before A to B to A', () async {
      platform.setDouyinCookie(_cookieA);
      final oldLoad = platform.loadDouyinUserInfo();
      final oldRequest = await coreRequests.next();
      platform.setDouyinCookie(_cookieB);
      platform.douyinLogout();
      platform.setDouyinCookie(_cookieA);
      final currentLoad = platform.loadDouyinUserInfo();
      (await coreRequests.next()).reply(_douyinProfile('current A'));
      await currentLoad;

      oldRequest.finish(outcome, _douyinProfile('previous A'), {'data': {}});
      await oldLoad;

      expectDouyin(_cookieA, 'current A');
    });
  }

  sessionTest(
    'Bilibili only accepts the newest refresh for the same cookie',
    () async {
      bilibili.setCookie(_cookieA);
      final first = bilibili.loadUserInfo();
      final older = await appRequests.next();
      final second = bilibili.loadUserInfo();
      (await appRequests.next()).reply(_biliProfile('new profile', 202));
      await second;
      older.reply(_biliProfile('old profile', 101));
      await first;
      expectBilibili(_cookieA, 'new profile', 202);
    },
  );

  sessionTest(
    'Douyin only accepts the newest refresh for the same cookie',
    () async {
      platform.setDouyinCookie(_cookieA);
      final first = platform.loadDouyinUserInfo();
      final older = await coreRequests.next();
      final second = platform.loadDouyinUserInfo();
      (await coreRequests.next()).reply(_douyinProfile('new profile'));
      await second;
      older.reply(_douyinProfile('old profile'));
      await first;
      expectDouyin(_cookieA, 'new profile');
    },
  );

  sessionTest(
    'Bilibili installs a changed cookie without the previous UID or name',
    () async {
      bilibili.setCookie(_cookieA);
      final loading = bilibili.loadUserInfo();
      (await appRequests.next()).reply(_biliProfile('account A', 101));
      await loading;

      bilibili.setCookie(_cookieB);

      expectBilibili(_cookieB, '未登录', 0);
    },
  );

  sessionTest(
    'Douyin installs a changed cookie without the previous name or headers',
    () async {
      platform.setDouyinCookie(_cookieA);
      final loading = platform.loadDouyinUserInfo();
      (await coreRequests.next()).reply(_douyinProfile('account A'));
      await loading;

      platform.setDouyinCookie(_cookieB);

      expectDouyin(_cookieB, '未登录');
    },
  );

  sessionTest(
    'WebDAV account recovery applies both cookies through the running services',
    () async {
      bilibili.setCookie(_cookieA);
      platform.setDouyinCookie(_cookieA);
      final oldBiliLoad = bilibili.loadUserInfo();
      final oldBiliRequest = await appRequests.next();
      final oldDouyinLoad = platform.loadDouyinUserInfo();
      final oldDouyinRequest = await coreRequests.next();

      await UserAccountCookieSyncResource().saveLocal({
        'cookie': _cookieB,
        'douyin_cookie': _cookieB,
      });
      expectBilibili(_cookieB, '未登录', 0);
      expectDouyin(_cookieB, '未登录');
      oldBiliRequest.reply({'code': -101});
      oldDouyinRequest.reply({'data': {}});
      await Future.wait([oldBiliLoad, oldDouyinLoad]);
      expectBilibili(_cookieB, '未登录', 0);
      expectDouyin(_cookieB, '未登录');
      await storage.flush();
    },
  );

  sessionTest(
    'empty cookies skip network and logout remains idempotent',
    () async {
      bilibili.logout();
      platform.douyinLogout();
      bilibili.logout();
      platform.douyinLogout();
      await Future.wait([
        bilibili.loadUserInfo(),
        platform.loadDouyinUserInfo(),
      ]);

      expectBilibili('', '未登录', 0);
      expectDouyin('', '未登录');
      expect(appRequests.requests, isEmpty);
      expect(coreRequests.requests, isEmpty);
    },
  );

  sessionTest('Bilibili current invalid credentials still log out', () async {
    bilibili.setCookie(_cookieA);
    final loading = bilibili.loadUserInfo();
    (await appRequests.next()).reply({'code': -101});
    await loading;
    expectBilibili('', '未登录', 0);
  }, notification: _notifications[0]);

  sessionTest('Douyin current invalid credentials still log out', () async {
    platform.setDouyinCookie(_cookieA);
    final loading = platform.loadDouyinUserInfo();
    (await coreRequests.next()).reply({'data': {}});
    await loading;
    expectDouyin('', '未登录');
  }, notification: _notifications[2]);

  sessionTest(
    'disposed account services ignore their pending profiles',
    () async {
      bilibili.setCookie(_cookieA);
      platform.setDouyinCookie(_cookieA);
      final biliLoading = bilibili.loadUserInfo();
      final biliRequest = await appRequests.next();
      final douyinLoading = platform.loadDouyinUserInfo();
      final douyinRequest = await coreRequests.next();
      bilibili.onDelete();
      platform.onDelete();

      biliRequest.reply(_biliProfile('disposed profile', 101));
      douyinRequest.reply(_douyinProfile('disposed profile'));
      await Future.wait([biliLoading, douyinLoading]);

      expect(bilibili.name.value, '未登录');
      expect(bilibili.uid, 0);
      expect(platform.douyinName.value, '未登录');
    },
  );

  Future<BiliBiliQRLoginController> prepareQrLogin() async {
    final controller = BiliBiliQRLoginController();
    final loading = controller.loadQRCode();
    (await appRequests.next()).reply({
      'code': 0,
      'data': {'qrcode_key': 'fixture-key', 'url': 'https://example.test/qr'},
    });
    await loading;
    return controller;
  }

  for (final change in ['switch', 'logout', 'same cookie again', 'close']) {
    sessionTest('QR login cannot commit a late cookie after $change', () async {
      bilibili.setCookie(_cookieA);
      final controller = await prepareQrLogin();
      try {
        final polling = controller.pollQRStatus();
        final request = await appRequests.next();
        if (change == 'close') {
          controller.onDelete();
        } else {
          bilibili.logout();
          if (change != 'logout') {
            bilibili.setCookie(change == 'switch' ? _cookieB : _cookieA);
          }
        }
        request.reply(
          {
            'code': 0,
            'data': {'code': 0},
          },
          headers: {
            'set-cookie': ['$_cookieA; Path=/'],
          },
        );
        await polling;

        expectBilibili(
          change == 'logout'
              ? ''
              : change == 'switch'
              ? _cookieB
              : _cookieA,
          '未登录',
          0,
        );
        expect(appRequests.requests, hasLength(2));
      } finally {
        controller.onDelete();
      }
    });

    sessionTest(
      'Web login cannot commit delayed browser cookies after $change',
      () async {
        bilibili.setCookie(_cookieA);
        final cookieManager = _PendingCookieManager();
        final controller = BiliBiliWebLoginController(
          cookieManager: cookieManager,
        );
        try {
          final login = controller.logined();
          await cookieManager.requested.future;
          if (change == 'close') {
            controller.onDelete();
          } else {
            bilibili.logout();
            if (change != 'logout') {
              bilibili.setCookie(change == 'switch' ? _cookieB : _cookieA);
            }
          }
          cookieManager.cookies.complete([
            webview.Cookie(name: 'fixture_session', value: 'account-a'),
          ]);

          expect(await login, isFalse);
          expectBilibili(
            change == 'logout'
                ? ''
                : change == 'switch'
                ? _cookieB
                : _cookieA,
            '未登录',
            0,
          );
          expect(appRequests.requests, isEmpty);
        } finally {
          controller.onDelete();
        }
      },
    );
  }

  sessionTest(
    'an old QR generation cannot restart polling under a new account',
    () async {
      final controller = BiliBiliQRLoginController();
      try {
        final loading = controller.loadQRCode();
        final request = await appRequests.next();
        bilibili.setCookie(_cookieB);
        request.reply({
          'code': 0,
          'data': {
            'qrcode_key': 'stale-key',
            'url': 'https://example.test/old-qr',
          },
        });
        await loading;
        expect(controller.qrcodeKey, isEmpty);
        expect(controller.timer, isNull);
        expectBilibili(_cookieB, '未登录', 0);
      } finally {
        controller.onDelete();
      }
    },
  );

  sessionTest(
    'a QR profile response cannot overwrite a later account switch',
    () async {
      final controller = await prepareQrLogin();
      try {
        final polling = controller.pollQRStatus();
        (await appRequests.next()).reply(
          {
            'code': 0,
            'data': {'code': 0},
          },
          headers: {
            'set-cookie': ['$_cookieA; Path=/'],
          },
        );
        final profile = await appRequests.next();
        expect(profile.options.headers['Cookie'], _cookieA);
        expectBilibili(_cookieA, '未登录', 0);
        bilibili.setCookie(_cookieB);
        profile.reply(_biliProfile('old QR account', 101));
        await polling;

        expectBilibili(_cookieB, '未登录', 0);
        expect(controller.qrcodeKey, 'fixture-key');
        expect(controller.timer, isNull);
      } finally {
        controller.onDelete();
      }
    },
  );

  sessionTest(
    'a Web profile response cannot complete a superseded login',
    () async {
      final cookieManager = _PendingCookieManager();
      final controller = BiliBiliWebLoginController(
        cookieManager: cookieManager,
      );
      try {
        final login = controller.logined();
        await cookieManager.requested.future;
        cookieManager.cookies.complete([
          webview.Cookie(name: 'fixture_session', value: 'account-a'),
        ]);
        final profile = await appRequests.next();
        expect(profile.options.headers['Cookie'], _cookieA);
        expectBilibili(_cookieA, '未登录', 0);
        bilibili.setCookie(_cookieB);
        profile.reply(_biliProfile('old Web account', 101));

        expect(await login, isFalse);
        expectBilibili(_cookieB, '未登录', 0);
      } finally {
        controller.onDelete();
      }
    },
  );

  sessionTest('a late browser event from an older login page is ignored before reading cookies', () async {
    final cookieManager = _PendingCookieManager();
    final controller = BiliBiliWebLoginController(cookieManager: cookieManager);
    try {
      bilibili.setCookie(_cookieB);
      expect(await controller.logined(), isFalse);
      expect(cookieManager.requested.isCompleted, isFalse);
      expectBilibili(_cookieB, '未登录', 0);
    } finally {
      controller.onDelete();
    }
  });

  sessionTest(
    'accepted credentials survive a Hive reopen after stale invalid responses',
    () async {
      bilibili.setCookie(_cookieA);
      platform.setDouyinCookie(_cookieA);
      final oldBiliLoad = bilibili.loadUserInfo();
      final oldBiliRequest = await appRequests.next();
      final oldDouyinLoad = platform.loadDouyinUserInfo();
      final oldDouyinRequest = await coreRequests.next();
      bilibili.setCookie(_cookieB);
      platform.setDouyinCookie(_cookieB);
      final currentBiliLoad = bilibili.loadUserInfo();
      (await appRequests.next()).reply(_biliProfile('current B', 202));
      final currentDouyinLoad = platform.loadDouyinUserInfo();
      (await coreRequests.next()).reply(_douyinProfile('current B'));
      await Future.wait([currentBiliLoad, currentDouyinLoad]);
      oldBiliRequest.reply({'code': -101});
      oldDouyinRequest.reply({'data': {}});
      await Future.wait([oldBiliLoad, oldDouyinLoad]);

      await Hive.close();
      await storage.init();

      expectBilibili(_cookieB, 'current B', 202);
      expectDouyin(_cookieB, 'current B');
    },
  );

  testWidgets('QR login completes its own cookie and profile commit', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: Get.key,
        navigatorObservers: [GetObserver(null, Get.routing)],
        theme: AppStyle.light(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6F8FD8)),
        ),
        home: const Scaffold(body: Text('account home')),
      ),
    );
    unawaited(
      Get.key.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('QR login')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final controller = await prepareQrLogin();
      try {
        final polling = controller.pollQRStatus();
        (await appRequests.next()).reply(
          {
            'code': 0,
            'data': {'code': 0},
          },
          headers: {
            'set-cookie': ['$_cookieA; Path=/; HttpOnly'],
          },
        );
        final profile = await appRequests.next();
        expect(profile.options.headers['Cookie'], _cookieA);
        profile.reply(_biliProfile('QR account', 707));
        await polling;

        expect(controller.qrcodeKey, isEmpty);
        expect(controller.timer, isNull);
        await storage.flush();
        expectBilibili(_cookieA, 'QR account', 707);
      } finally {
        controller.onDelete();
      }
    });
    await tester.pumpAndSettle();
    expect(find.text('QR login'), findsNothing);
    expect(find.text('account home'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Web login returns true after its own cookie and profile commit',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: Get.key,
          navigatorObservers: [GetObserver(null, Get.routing)],
          theme: AppStyle.light(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF6F8FD8),
            ),
          ),
          home: const Scaffold(body: Text('account home')),
        ),
      );
      unawaited(
        Get.key.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Web login')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final cookieManager = _PendingCookieManager();
        final controller = BiliBiliWebLoginController(
          cookieManager: cookieManager,
        );
        try {
          final login = controller.logined();
          await cookieManager.requested.future;
          cookieManager.cookies.complete([
            webview.Cookie(name: 'fixture_session', value: 'account-a'),
          ]);
          final profile = await appRequests.next();
          expect(profile.options.headers['Cookie'], _cookieA);
          profile.reply(_biliProfile('Web account', 808));

          expect(await login, isTrue);
          await storage.flush();
          expectBilibili(_cookieA, 'Web account', 808);
        } finally {
          controller.onDelete();
        }
      });
      await tester.pumpAndSettle();
      expect(find.text('Web login'), findsNothing);
      expect(find.text('account home'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final isBilibili in [true, false]) {
    for (final isLogout in [true, false]) {
      testWidgets(
        '${isBilibili ? 'Bilibili' : 'Douyin'} ${isLogout ? 'logout confirmation' : 'cookie dialog'} belongs to its starting session',
        (tester) async {
          await tester.pumpWidget(
            MaterialApp(
              navigatorKey: Get.key,
              navigatorObservers: [GetObserver(null, Get.routing)],
              theme: AppStyle.light(
                colorScheme: ColorScheme.fromSeed(
                  seedColor: const Color(0xFF6F8FD8),
                ),
              ),
              home: const Scaffold(body: SizedBox()),
            ),
          );
          final controller = AccountController();
          try {
            await tester.runAsync(() async {
              bilibili.setCookie(isLogout ? _cookieA : '');
              platform.setDouyinCookie(isLogout ? _cookieA : '');
              await storage.flush();
            });
            if (isBilibili) {
              if (isLogout) {
                controller.bilibiliTap();
              } else {
                controller.doCookieLogin();
              }
            } else {
              controller.douyinTap();
            }
            await tester.pumpAndSettle();
            if (!isLogout) {
              await tester.enterText(find.byType(TextField), _cookieA);
            }
            await tester.runAsync(() async {
              bilibili.setCookie(_cookieB);
              platform.setDouyinCookie(_cookieB);
              await storage.flush();
            });
            await tester.tap(find.text('确定'));
            await tester.pumpAndSettle();

            expectBilibili(_cookieB, '未登录', 0);
            expectDouyin(_cookieB, '未登录');
            expect(appRequests.requests, isEmpty);
            expect(coreRequests.requests, isEmpty);
            expect(tester.takeException(), isNull);
          } finally {
            controller.onDelete();
          }
        },
      );
    }
  }
}

Site _withLiveSite(Site original, LiveSite site) => Site(
  id: original.id,
  liveSite: site,
  name: original.name,
  logo: original.logo,
  iconData: original.iconData,
);

class _RequestQueue {
  _RequestQueue() {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final request = _PendingRequest(options, handler);
          requests.add(request);
          if (_waiters.isEmpty) {
            _pending.add(request);
          } else {
            _waiters.removeFirst().complete(request);
          }
        },
      ),
    );
  }

  final dio = Dio();
  final requests = <_PendingRequest>[];
  final _pending = Queue<_PendingRequest>();
  final _waiters = Queue<Completer<_PendingRequest>>();

  Future<_PendingRequest> next() {
    if (_pending.isNotEmpty) return Future.value(_pending.removeFirst());
    final waiting = Completer<_PendingRequest>();
    _waiters.add(waiting);
    return waiting.future;
  }

  void finishPending() {
    for (final request in requests.where((request) => !request.completed)) {
      request.reject();
    }
  }

  void close() {
    dio.close(force: true);
  }
}

class _PendingRequest {
  _PendingRequest(this.options, this.handler);

  final RequestOptions options;
  final RequestInterceptorHandler handler;
  bool completed = false;

  void reply(Object data, {Map<String, List<String>> headers = const {}}) {
    completed = true;
    handler.resolve(
      Response(
        requestOptions: options,
        statusCode: 200,
        data: data,
        headers: Headers.fromMap(headers),
      ),
    );
  }

  void reject() {
    completed = true;
    handler.reject(
      DioException(
        requestOptions: options,
        type: DioExceptionType.connectionTimeout,
      ),
    );
  }

  void finish(String outcome, Object success, Object expired) {
    if (outcome == 'network error') {
      reject();
    } else {
      reply(outcome == 'success' ? success : expired);
    }
  }
}

class _PendingCookieManager extends Fake implements webview.CookieManager {
  final requested = Completer<void>();
  final cookies = Completer<List<webview.Cookie>>();

  @override
  Future<List<webview.Cookie>> getCookies({
    required webview.WebUri url,
    webview.InAppWebViewController? iosBelow11WebViewController,
    webview.InAppWebViewController? webViewController,
  }) {
    requested.complete();
    return cookies.future;
  }
}
