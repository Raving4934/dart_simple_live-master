import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/bilibili_account_service.dart';

class BiliBiliWebLoginController extends BaseController {
  BiliBiliWebLoginController({CookieManager? cookieManager})
    : cookieManager = cookieManager ?? CookieManager.instance();

  InAppWebViewController? webViewController;
  final CookieManager cookieManager;
  final _account = BiliBiliAccountService.instance;
  final _session = BiliBiliAccountService.instance.session;

  bool get _canLogin => !isClosed && _account.ownsSession(_session);
  void onWebViewCreated(InAppWebViewController controller) {
    webViewController = controller;
    webViewController!.loadUrl(
      urlRequest: URLRequest(
        url: WebUri("https://passport.bilibili.com/login"),
      ),
    );
  }

  void toQRLogin() async {
    await Get.toNamed(RoutePath.kBiliBiliQRLogin);
    Get.back();
  }

  void onLoadStop(InAppWebViewController controller, Uri? uri) async {
    if (uri == null) {
      return;
    }
    if (uri.host == "m.bilibili.com") {
      logined();
    }
  }

  Future<bool> logined() async {
    if (!_canLogin) return false;
    try {
      var cookies = await cookieManager.getCookies(
        url: WebUri("https://bilibili.com"),
      );
      if (!_canLogin || cookies.isEmpty) {
        return false;
      }
      var cookieStr = cookies.map((e) => "${e.name}=${e.value}").join(";");
      _account.setCookie(cookieStr);
      final session = _account.session;
      await _account.loadUserInfo();
      if (isClosed || !_account.ownsSession(session)) return false;
      Get.back();
      return true;
    } catch (e) {
      return false;
    }
  }
}
