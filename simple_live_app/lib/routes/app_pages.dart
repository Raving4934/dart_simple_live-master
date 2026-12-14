import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/sites.dart' show Site;
import 'package:get/get.dart';
import 'package:simple_live_app/modules/category/detail/category_detail_controller.dart';
import 'package:simple_live_app/modules/category/detail/category_detail_page.dart';
import 'package:simple_live_app/modules/follow_user/follow_app_setting/follow_app_settings_controller.dart';
import 'package:simple_live_app/modules/follow_user/follow_app_setting/follow_app_settings_page.dart';
import 'package:simple_live_app/modules/follow_user/follow_info_setting/follow_info_controller.dart';
import 'package:simple_live_app/modules/follow_user/follow_info_setting/follow_info_page.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_page.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_page.dart';
import 'package:simple_live_app/modules/mine/account/account_controller.dart';
import 'package:simple_live_app/modules/mine/account/account_page.dart';
import 'package:simple_live_app/modules/mine/account/bilibili/qr_login_controller.dart';
import 'package:simple_live_app/modules/mine/account/bilibili/qr_login_page.dart';
import 'package:simple_live_app/modules/mine/account/bilibili/web_login_controller.dart';
import 'package:simple_live_app/modules/mine/account/bilibili/web_login_page.dart';
import 'package:simple_live_app/modules/mine/history/history_controller.dart';
import 'package:simple_live_app/modules/mine/history/history_page.dart';
import 'package:simple_live_app/modules/mine/parse/parse_controller.dart';
import 'package:simple_live_app/modules/mine/parse/parse_page.dart';
import 'package:simple_live_app/modules/search/search_controller.dart';
import 'package:simple_live_app/modules/search/search_page.dart';
import 'package:simple_live_app/modules/settings/appstyle_settings/appstyle_setting_page.dart';
import 'package:simple_live_app/modules/settings/auto_exit_settings_page.dart';
import 'package:simple_live_app/modules/settings/danmu_settings_page.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_controller.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_page.dart';
import 'package:simple_live_app/modules/settings/indexed_settings/indexed_settings_controller.dart';
import 'package:simple_live_app/modules/settings/indexed_settings/indexed_settings_page.dart';
import 'package:simple_live_app/modules/settings/other/other_settings_controller.dart';
import 'package:simple_live_app/modules/settings/other/other_settings_page.dart';
import 'package:simple_live_app/modules/settings/play_settings_page.dart';
import 'package:simple_live_app/modules/sync/local_sync/device/sync_device_controller.dart';
import 'package:simple_live_app/modules/sync/local_sync/device/sync_device_page.dart';
import 'package:simple_live_app/modules/sync/local_sync/local_sync_controller.dart';
import 'package:simple_live_app/modules/sync/local_sync/local_sync_page.dart';
import 'package:simple_live_app/modules/sync/local_sync/scan_qr/sync_scan_qr_controller.dart';
import 'package:simple_live_app/modules/sync/local_sync/scan_qr/sync_scan_qr_page.dart';
import 'package:simple_live_app/modules/sync/remote_sync/room/remote_sync_room_controller.dart';
import 'package:simple_live_app/modules/sync/remote_sync/room/remote_sync_room_page.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_config_page.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_controller.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_page.dart';
import 'package:simple_live_app/routes/slive_route_transition.dart';

import '../modules/indexed/indexed_page.dart';
import 'route_path.dart';

class AppPages {
  AppPages._();

  static Route<dynamic>? onGenerateRoute(RouteSettings settings) {
    final uri = Uri.parse(settings.name ?? '');
    final args = settings.arguments;
    final (Widget, VoidCallback?)? destination = switch (uri.path) {
      RoutePath.kIndex => (
        const IndexedPage(),
        () {
          Get.put(IndexedController());
        },
      ),
      RoutePath.kHistory => (
        const HistoryPage(),
        () {
          Get.put(HistoryController());
        },
      ),
      RoutePath.kFollowUser => (
        const FollowUserPage(),
        () {
          Get.put(FollowUserController());
        },
      ),
      RoutePath.kSearch => (
        const SearchPage(),
        () {
          Get.put(AppSearchController());
        },
      ),
      RoutePath.kCategoryDetail => (
        const CategoryDetailPage(),
        () {
          Get.put(
            CategoryDetailController(
              site: (args as List)[0],
              subCategory: args[1],
            ),
          );
        },
      ),
      RoutePath.kLiveRoomDetail => (
        const LiveRoomPage(),
        () {
          Get.put(
            LiveRoomController(
              pSite: args as Site,
              pRoomId: uri.queryParameters['roomId'] ?? '',
            ),
          );
        },
      ),
      RoutePath.kSettingsDanmu => (const DanmuSettingsPage(), null),
      RoutePath.kAppstyleSetting => (const AppStyleSettingPage(), null),
      RoutePath.kSettingsPlay => (const PlaySettingsPage(), null),
      RoutePath.kSettingsAutoExit => (const AutoExitSettingsPage(), null),
      RoutePath.kTools => (
        const ParsePage(),
        () {
          Get.put(ParseController());
        },
      ),
      RoutePath.kSettingsDanmuShield => (
        const DanmuShieldPage(),
        () {
          Get.put(DanmuShieldController());
        },
      ),
      RoutePath.kSettingsIndexed => (
        const IndexedSettingsPage(),
        () {
          Get.put(IndexedSettingsController());
        },
      ),
      RoutePath.kSettingsAccount => (
        const AccountPage(),
        () {
          Get.put(AccountController());
        },
      ),
      RoutePath.kBiliBiliWebLogin => (
        const BiliBiliWebLoginPage(),
        () {
          Get.put(BiliBiliWebLoginController());
        },
      ),
      RoutePath.kBiliBiliQRLogin => (
        const BiliBiliQRLoginPage(),
        () {
          Get.put(BiliBiliQRLoginController());
        },
      ),
      RoutePath.kLocalSync => (
        const LocalSyncPage(),
        () {
          Get.put(LocalSyncController(args as String? ?? ''));
        },
      ),
      RoutePath.kSyncScan => (
        const SyncScanQRPage(),
        () {
          Get.put(SyncScanQRControlelr());
        },
      ),
      RoutePath.kLocalSyncDevice => (
        const SyncDevicePage(),
        () {
          Get.put(
            SyncDeviceController(
              client: (args as Map)['client'],
              info: args['info'],
            ),
          );
        },
      ),
      RoutePath.kRemoteSyncRoom => (
        const RemoteSyncRoomPage(),
        () {
          Get.put(RemoteSyncRoomController(args as String? ?? ''));
        },
      ),
      RoutePath.kRemoteSyncWebDav => (
        const RemoteSyncWebDAVPage(),
        () {
          Get.put(RemoteSyncWebDAVController());
        },
      ),
      RoutePath.kRemoteSyncWebDavConfig => (
        const RemoteSyncWebDAVConfigPage(),
        null,
      ),
      RoutePath.kSettingsOther => (
        const OtherSettingsPage(),
        () {
          Get.put(OtherSettingsController());
        },
      ),
      RoutePath.kSettingsFollow => (
        const FollowSettingsPage(),
        () {
          Get.put(FollowAppSettingsController());
        },
      ),
      RoutePath.kFollowInfo => (
        const FollowInfoPage(),
        () {
          Get.put(FollowInfoController());
        },
      ),
      _ => null,
    };
    if (destination == null) return null;
    return SlivePageRoute(
      settings: settings,
      builder: (_) => destination.$1,
      bindings: destination.$2,
      isLiveRoom: uri.path == RoutePath.kLiveRoomDetail,
    );
  }
}
