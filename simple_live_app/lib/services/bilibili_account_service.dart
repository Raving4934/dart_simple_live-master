import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/account/bilibili_user_info_page.dart';
import 'package:simple_live_app/requests/http_client.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

class BiliBiliAccountService extends GetxService {
  static BiliBiliAccountService get instance =>
      Get.find<BiliBiliAccountService>();

  var logined = false.obs;

  var _cookie = "";
  var _session = 0;
  var _profileGeneration = 0;
  var uid = 0;
  var name = "未登录".obs;

  String get cookie => _cookie;
  int get session => _session;

  bool ownsSession(int? session) => !isClosed && session == _session;

  @override
  void onInit() {
    // Cookie 是直播请求的首屏依赖，先同步应用；用户名与 UID 的网络刷新
    // 由启动首帧之后的延迟任务完成，避免阻塞冷启动。
    _applyCookie(
      LocalStorageService.instance.getValue(
        LocalStorageService.kBilibiliCookie,
        "",
      ),
    );
    super.onInit();
  }

  Future<void> loadUserInfo() async {
    final requestCookie = cookie;
    if (requestCookie.isEmpty) return;
    final generation = ++_profileGeneration;
    try {
      var result = await HttpClient.instance.getJson(
        "https://api.bilibili.com/x/member/web/account",
        header: {
          "Cookie": requestCookie,
        },
      );
      if (isClosed || generation != _profileGeneration) return;
      if (result["code"] == 0) {
        var info = BiliBiliUserInfoModel.fromJson(result["data"]);
        name.value = info.uname ?? "未登录";
        uid = info.mid ?? 0;
        _setSite();
      } else {
        SmartDialog.showToast("哔哩哔哩登录已失效，请重新登录");
        logout();
      }
    } catch (e) {
      if (isClosed || generation != _profileGeneration) return;
      SmartDialog.showToast("获取哔哩哔哩用户信息失败，可前往账号管理重试");
    }
  }

  void _setSite() {
    var site = (Sites.allSites[Constant.kBiliBili]!.liveSite as BiliBiliSite);
    site.userId = uid;
    site.cookie = cookie;
  }

  void setCookie(String cookie) {
    _applyCookie(cookie);
    LocalStorageService.instance.setValue(
      LocalStorageService.kBilibiliCookie,
      cookie,
    );
  }

  void _applyCookie(String cookie) {
    _session++;
    _profileGeneration++;
    _cookie = cookie;
    uid = 0;
    name.value = "未登录";
    logined.value = cookie.isNotEmpty;
    _setSite();
  }

  void logout() async {
    setCookie("");
    if (Platform.isAndroid || Platform.isIOS) {
      CookieManager cookieManager = CookieManager.instance();
      await cookieManager.deleteAllCookies();
    }
  }
}
