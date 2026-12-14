import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/app/utils/url_parse.dart';
import 'package:simple_live_app/models/db/follow_user.dart' show FollowUser;
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/services/db_service.dart';

class FollowInfoController extends BaseController {
  final Rxn<FollowUser> followUser = Rxn<FollowUser>();

  // 下拉可选标签：只包含“全部”+用户自定义标签
  final RxList<FollowUserTag> tagOptions = <FollowUserTag>[].obs;
  final Rx<FollowUserTag?> selectedTag = Rx<FollowUserTag?>(null);

  // 平台迁移：输入链接
  final TextEditingController migrationUrlController = TextEditingController();

  @override
  void onInit() {
    super.onInit();
    // 读取传入的 FollowUser
    final args = Get.arguments;
    if (args is FollowUser) {
      followUser.value = args;
    } else if (args is Map && args['follow'] is FollowUser) {
      followUser.value = args['follow'] as FollowUser;
    }

    _initTagOptions();
  }

  void _initTagOptions() {
    final options = FollowService.instance.getTagOptionsWithAll();
    tagOptions.assignAll(options);
    final current = followUser.value;
    if (current != null) {
      selectedTag.value = options.firstWhere(
        (tag) => tag.tag == current.tag,
        orElse: () => options.first,
      );
    }
  }

  Future<void> changeTag(FollowUserTag newTag) async {
    final current = followUser.value;
    if (current == null) return;
    final updated = await FollowService.instance.setFollowTag(current, newTag);
    if (updated != null) followUser.value = updated;
    _initTagOptions();
  }

  Future<void> updateRemark(String newRemark) async {
    final current = followUser.value;
    if (current == null) return;
    final updated = await FollowService.instance.updateRemark(
      current.id,
      newRemark,
    );
    if (updated != null) followUser.value = updated;
  }

  Future<void> pasteFromClipboard() async {
    final content = await Utils.getClipboard();
    if (content != null) {
      migrationUrlController.text = content;
    }
  }

  Future<void> parseAndMigrate() async {
    final url = migrationUrlController.text.trim();
    if (url.isEmpty) {
      SmartDialog.showToast('链接不能为空');
      return;
    }
    final result = await UrlParse.instance.parse(url);
    if (result.isEmpty || result.first == '') {
      SmartDialog.showToast('无法解析此链接');
      return;
    }
    final String newRoomId = result.first as String;
    final Site newSite = result[1] as Site;

    final current = followUser.value;
    if (current == null) return;

    if (DBService.instance.getFollowExist("${newSite.id}_$newRoomId")) {
      SmartDialog.showToast('目标主播已关注，无需迁移');
      return;
    }

    final confirmed = await showDialog<bool>(
      context: Get.context!,
      barrierColor: Colors.black54,
      animationStyle: AppStyle.dialogAnimationStyle,
      builder: (context) => AlertDialog(
        title: const Text('确认迁移'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '从：${Sites.allSites[current.siteId]?.name}  房间号：${current.roomId}',
            ),
            const SizedBox(height: 8),
            Text('到：${newSite.name}  房间号：$newRoomId'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Get.back(result: true),
            child: const Text('确定'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    if (await _migrateTo(newSite, newRoomId)) SmartDialog.showToast('迁移成功');
  }

  Future<void> refreshData() async {
    final current = followUser.value;
    if (current != null &&
        await _migrateTo(Sites.allSites[current.siteId]!, current.roomId)) {
      SmartDialog.showToast('已刷新用户信息');
    }
  }

  Future<bool> _migrateTo(Site targetSite, String targetRoomId) async {
    final sourceId = followUser.value?.id;
    if (sourceId == null || pageLoadding.value) return false;
    pageLoadding.value = true;
    try {
      final detail = await targetSite.liveSite.getRoomDetail(
        roomId: targetRoomId,
      );
      followUser.value = await FollowService.instance.updateFollowInfo(
        sourceId,
        targetSite.id,
        detail.roomId,
        detail,
      );
      _initTagOptions();
      return true;
    } catch (error) {
      handleError(error);
      return false;
    } finally {
      pageLoadding.value = false;
    }
  }

  @override
  void onClose() {
    migrationUrlController.dispose();
    super.onClose();
  }
}
