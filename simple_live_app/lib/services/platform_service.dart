import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/account/douyin_user_info.dart';
import 'package:simple_live_app/requests/common_request.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

class PlatformService extends GetxService {
  static PlatformService get instance => Get.find<PlatformService>();

  // ==================== 抖音 ====================

  final _douyinSite =
      (Sites.allSites[Constant.kDouyin]!.liveSite as DouyinSite);

  var douyinLogined = false.obs;
  var _douyinCookie = "";
  var _douyinSession = 0;
  var _douyinProfileGeneration = 0;
  var douyinName = "未登录".obs;
  var douyinHlsFirst = false;

  String get douyinCookie => _douyinCookie;
  int get douyinSession => _douyinSession;

  bool ownsDouyinSession(int? session) =>
      !isClosed && session == _douyinSession;

  void _initDouyin() {
    douyinHlsFirst = LocalStorageService.instance.getValue(
      LocalStorageService.kDouyinHlsFirst,
      false,
    );
    _douyinSite.hlsFirst = douyinHlsFirst;
    // 先应用本地 Cookie，账号昵称的网络刷新延迟到首帧之后执行。
    _applyDouyinCookie(
      LocalStorageService.instance.getValue(
        LocalStorageService.kDouyinCookie,
        "",
      ),
    );
  }

  Future<void> loadDouyinUserInfo() async {
    final requestCookie = douyinCookie;
    if (requestCookie.isEmpty) return;
    final generation = ++_douyinProfileGeneration;
    try {
      final data = await _douyinSite.getUserInfoByCookie(requestCookie);
      if (isClosed || generation != _douyinProfileGeneration) return;
      if (data.isEmpty) {
        SmartDialog.showToast("抖音登录已失效，请重新登录");
        douyinLogout();
        return;
      }
      var info = DouyinUserInfoModel.fromJson(data);
      douyinName.value = info.nickname!;
    } catch (e) {
      if (isClosed || generation != _douyinProfileGeneration) return;
      SmartDialog.showToast("获取抖音登录用户信息失败，可前往账号管理重试");
    }
  }

  void setDouyinCookie(String cookie) {
    _applyDouyinCookie(cookie);
    LocalStorageService.instance.setValue(
      LocalStorageService.kDouyinCookie,
      cookie,
    );
  }

  void _applyDouyinCookie(String cookie) {
    _douyinSession++;
    _douyinProfileGeneration++;
    _douyinCookie = cookie;
    douyinLogined.value = cookie.isNotEmpty;
    douyinName.value = "未登录";
    _douyinSite.cookie = cookie;
  }

  void douyinLogout() async {
    setDouyinCookie("");
    if (Platform.isAndroid || Platform.isIOS) {
      CookieManager cookieManager = CookieManager.instance();
      await cookieManager.deleteAllCookies();
    }
  }

  // ==================== 虎牙 ====================

  static const String defaultHuyaSdkUa =
      "HYSDK(Windows,30000002)_APP(pc_exe&7090000&official)_SDK(trans&2.35.0.5996)";

  var huyaSdkUa = "".obs;

  void _initHuya() {
    huyaSdkUa.value = LocalStorageService.instance
        .getValue(LocalStorageService.kHuyaSdkUa, "");
    _applyHuyaSdkUa();
  }

  void _applyHuyaSdkUa() {
    var ua = huyaSdkUa.value.isNotEmpty ? huyaSdkUa.value : defaultHuyaSdkUa;
    HuyaSite.HYSDK_UA = ua;
    Log.i("HuyaSite.HYSDK_UA 已设置: $ua");
  }

  Future<void> fetchHuyaSdkUa() async {
    try {
      SmartDialog.showLoading(msg: "正在拉取配置...");
      var request = CommonRequest();
      var config = await request.fetchHuyaConfig();
      var ua = config['hysdk_ua'] as String? ?? "";
      if (ua.isEmpty) {
        SmartDialog.dismiss();
        SmartDialog.showToast("配置中未找到 hysdk_ua");
        return;
      }
      huyaSdkUa.value = ua;
      await LocalStorageService.instance
          .setValue(LocalStorageService.kHuyaSdkUa, ua);
      HuyaSite.HYSDK_UA = ua;
      SmartDialog.dismiss();
      SmartDialog.showToast("虎牙配置已更新");
      Log.i("HuyaSite.HYSDK_UA 已更新: $ua");
    } catch (e) {
      SmartDialog.dismiss();
      SmartDialog.showToast("拉取配置失败: $e");
      Log.e("拉取虎牙配置失败: $e", StackTrace.current);
    }
  }

  // ==================== 生命周期 ====================

  @override
  void onInit() {
    _initDouyin();
    _initHuya();
    super.onInit();
  }
}
