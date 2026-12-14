import 'dart:io';

import 'package:simple_live_app/app/theme/legacy_material.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/bilibili_account_service.dart';
import 'package:simple_live_app/services/platform_service.dart';

class AccountController extends GetxController {
  void bilibiliTap() async {
    final account = BiliBiliAccountService.instance;
    final session = account.session;
    if (account.logined.value) {
      var result = await Utils.showAlertDialog("确定要退出哔哩哔哩账号吗？", title: "退出登录");
      if (result && !isClosed && account.ownsSession(session)) {
        account.logout();
      }
    } else {
      //AppNavigator.toBiliBiliLogin();
      bilibiliLogin();
    }
  }

  void bilibiliLogin() {
    Utils.showBottomSheet(
      title: "登录哔哩哔哩",
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Visibility(
            visible: Platform.isAndroid || Platform.isIOS,
            child: ListTile(
              leading: const Icon(Icons.account_circle_outlined),
              title: const Text("Web登录"),
              subtitle: const Text("填写用户名密码登录"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                Get.toNamed(RoutePath.kBiliBiliWebLogin);
              },
            ),
          ),
          ListTile(
            leading: const Icon(Icons.qr_code),
            title: const Text("扫码登录"),
            subtitle: const Text("使用哔哩哔哩APP扫描二维码登录"),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Get.back();
              Get.toNamed(RoutePath.kBiliBiliQRLogin);
            },
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text("Cookie登录"),
            subtitle: const Text("手动输入Cookie登录"),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Get.back();
              doCookieLogin();
            },
          ),
        ],
      ),
    );
  }

  void doCookieLogin() async {
    final account = BiliBiliAccountService.instance;
    final session = account.session;
    var cookie = await Utils.showEditTextDialog(
      "",
      title: "请输入Cookie",
      hintText: "请输入Cookie",
    );
    if (cookie == null ||
        cookie.isEmpty ||
        isClosed ||
        !account.ownsSession(session)) {
      return;
    }
    account.setCookie(cookie);
    await account.loadUserInfo();
  }

  // 需要用户手动复制抖音的Cookie
  void douyinTap() async {
    final platform = PlatformService.instance;
    final session = platform.douyinSession;
    if (platform.douyinLogined.value) {
      var result = await Utils.showAlertDialog(
        "确定要清除抖音Cookie吗？",
        title: "清除Cookie",
      );
      if (result && !isClosed && platform.ownsDouyinSession(session)) {
        platform.douyinLogout();
      }
    } else {
      final cookie = await Utils.showEditTextDialog(
        "",
        title: "请输入抖音Cookie",
        hintText: "__ac_nonce=...;__ac_signature=...;sessionid=...;",
      );
      if (cookie == null ||
          cookie.isEmpty ||
          isClosed ||
          !platform.ownsDouyinSession(session)) {
        return;
      }
      platform.setDouyinCookie(cookie);
      // 检查输入的cookie是否有效
      await platform.loadDouyinUserInfo();
    }
  }
}
