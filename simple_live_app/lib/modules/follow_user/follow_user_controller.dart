// ignore_for_file: invalid_use_of_protected_member

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

class FollowUserController extends BasePageController<FollowUser> {
  StreamSubscription<dynamic>? onUpdatedIndexedStream;
  StreamSubscription<dynamic>? onUpdatedListStream;

  /// 0:全部 1:直播中 2:未直播
  var filterMode = FollowUserTag(id: "0", tag: "全部", userId: []).obs;
  RxList<FollowUserTag> tagList = [
    FollowUserTag(id: "0", tag: "全部", userId: []),
    FollowUserTag(id: "1", tag: "直播中", userId: []),
    FollowUserTag(id: "2", tag: "未开播", userId: []),
  ].obs;

  // 用户自定义标签
  RxList<FollowUserTag> userTagList = <FollowUserTag>[].obs;

  // 用户自定义显示顺序 - default：watchDuration
  Rx<SortMethod> sortMethod = SortMethod.watchDuration.obs;

  // 排序方式
  var sortMap = {
    SortMethod.watchDuration: "观看时长",
    SortMethod.siteId: "直播平台",
    SortMethod.recently: "最近添加",
    SortMethod.userNameASC: "用户名A-Z",
    SortMethod.userNameDESC: "用户名Z-A",
  };

  // 关注列表样式
  var followStyleMap = {true: "紧凑模式", false: "卡片模式"};

  @override
  void onInit() {
    onUpdatedIndexedStream = EventBus.instance.listen(
      EventBus.kBottomNavigationBarClicked,
      (index) {
        if (index == 1) {
          scrollToTopOrRefresh();
        }
      },
    );
    onUpdatedListStream = FollowService.instance.updatedListStream.listen(
      (event) {
        updateTagList();
        filterData();
      },
    );

    sortMethod = AppSettingsController.instance.followSortMethod;
    super.onInit();
  }

  @override
  Future refreshData() async {
    await FollowService.instance.loadData();
    updateTagList();
    super.refreshData();
  }

  @override
  Future<LivePage<FollowUser>> getData(int page) async {
    final service = FollowService.instance;
    final items = switch (filterMode.value.tag) {
      '全部' => service.followList.value,
      '直播中' => service.liveList.value,
      '未开播' => service.notLiveList.value,
      _ => null,
    };
    if (items == null) {
      service.filterDataByTag(filterMode.value);
    }
    return LivePage(
      items: items ?? service.curTagFollowList.value,
      hasMore: false,
    );
  }

  void updateTagList() {
    userTagList.assignAll(FollowService.instance.followTagList);
    tagList.value = tagList.take(3).toList();
    tagList.addAll(userTagList);
    final selected = filterMode.value;
    filterMode.value = tagList.firstWhere(
      (tag) => tag.tag == selected.tag,
      orElse: () => tagList.firstWhere(
        (tag) => tag.id == selected.id,
        orElse: () => tagList.first,
      ),
    );
  }

  // 数据清洗：不关心中间 data_flow，最终由filterData决定显示数据
  void filterData() {
    bool hideOffline = AppSettingsController.instance.hideOfflineFollow.value;

    if (filterMode.value.tag == "全部") {
      list.assignAll(FollowService.instance.followList.value);
    } else if (filterMode.value.tag == "直播中") {
      list.assignAll(FollowService.instance.liveList.value);
    } else if (filterMode.value.tag == "未开播") {
      list.assignAll(FollowService.instance.notLiveList.value);
    } else {
      FollowService.instance.filterDataByTag(filterMode.value);
      list.assignAll(FollowService.instance.curTagFollowList);
    }

    if (hideOffline && filterMode.value.tag != "未开播") {
      list.retainWhere((user) => user.liveStatus.value == 2);
    }
  }

  // 用户自定义关注样式
  Future<void> showFollowStyleDialog() async {
    var res = await Utils.showMapOptionDialog(
      title: "关注样式切换",
      followStyleMap,
      AppSettingsController.instance.followStyleNotGrid.value,
    );
    if (res != null) {
      AppSettingsController.instance.setFollowStyleNotGrid(res);
    }
  }

  // 用户自定义顺序dialog
  Future<void> showSortDialog() async {
    var res = await Utils.showMapOptionDialog(
      sortMap,
      sortMethod.value,
      title: "排序方式",
    );
    if (res != null) {
      sortMethod.value = res;
      AppSettingsController.instance.setFollowSortMethod(sortMethod.value);
      if (filterMode.value.tag == "未开播" ||
          filterMode.value.tag == "全部" ||
          filterMode.value.tag == "直播中") {
        FollowService.instance.liveListSort();
      }
      filterData();
    }
  }

  void setFilterMode(FollowUserTag tag) {
    filterMode.value = tag;
    filterData();
  }

  void removeFollow(FollowUser follow) async {
    var result = await Utils.showAlertDialog(
      "确定要取消关注${follow.userName}吗?",
      title: "取消关注",
    );
    if (!result) {
      return;
    }
    await FollowService.instance.removeFollowUser(follow.id);
  }

  Future<void> setFollowTag(FollowUser follow, FollowUserTag targetTag) async {
    await FollowService.instance.setFollowTag(follow, targetTag);
  }

  // 弹出底部菜单栏
  void showBottomMenu(FollowUser item) {
    showModalBottomSheet(
      context: Get.context!,
      barrierColor: Colors.black54,
      sheetAnimationStyle: AppStyle.bottomSheetAnimationStyle,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Remix.price_tag_3_line),
              title: const Text('设置标签'),
              onTap: () {
                Get.back();
                setFollowTagDialog(item);
              },
            ),
            ListTile(
              leading: const Icon(Remix.information_line),
              title: const Text('查看详情'),
              onTap: () {
                Get.back();
                AppNavigator.toFollowInfo(item);
              },
            ),
          ],
        ),
      ),
      backgroundColor: Theme.of(Get.context!).cardColor,
    );
  }

  void setFollowTagDialog(FollowUser follow) {
    final tags = <FollowUserTag>[
      tagList.first,
      ...tagList.skip(3),
    ];
    final initialTag = tagList.indexOf(filterMode.value) < 3
        ? tags.first
        : filterMode.value;

    showDialog<void>(
      context: Get.context!,
      barrierColor: Colors.black54,
      animationStyle: AppStyle.dialogAnimationStyle,
      builder: (context) => _FollowTagDialog(
        follow: follow,
        tags: tags,
        initialTag: initialTag,
        onConfirm: setFollowTag,
      ),
    );
  }

  @override
  void onClose() {
    onUpdatedIndexedStream?.cancel();
    onUpdatedListStream?.cancel();
    super.onClose();
  }
}

class _FollowTagDialog extends StatefulWidget {
  const _FollowTagDialog({
    required this.follow,
    required this.tags,
    required this.initialTag,
    required this.onConfirm,
  });

  final FollowUser follow;
  final List<FollowUserTag> tags;
  final FollowUserTag initialTag;
  final Future<void> Function(FollowUser follow, FollowUserTag tag) onConfirm;

  @override
  State<_FollowTagDialog> createState() => _FollowTagDialogState();
}

class _FollowTagDialogState extends State<_FollowTagDialog> {
  late FollowUserTag _selectedTag;
  late final ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    _selectedTag = widget.initialTag;
    _scrollController = ScrollController();
    WidgetsBinding.instance.addPostFrameCallback(_scrollToSelectedTag);
  }

  void _scrollToSelectedTag(Duration _) {
    if (!mounted || !_scrollController.hasClients) return;
    final selectedIndex = widget.tags.indexOf(_selectedTag);
    if (selectedIndex < 0) return;
    final target = (selectedIndex * 60.0).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _scrollController.jumpTo(target);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    await widget.onConfirm(widget.follow, _selectedTag);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      contentPadding: const EdgeInsets.all(16),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '设置标签',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              IconButton(
                tooltip: '保存',
                onPressed: _confirm,
                icon: const Icon(Icons.check),
              ),
            ],
          ),
          const Divider(),
          SizedBox(
            height: 300,
            width: 300,
            child: RadioGroup<FollowUserTag>(
              groupValue: _selectedTag,
              onChanged: (value) {
                if (value != null) setState(() => _selectedTag = value);
              },
              child: ListView.separated(
                controller: _scrollController,
                itemCount: widget.tags.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final tag = widget.tags[index];
                  return RadioListTile<FollowUserTag>(
                    title: Text(tag.tag),
                    value: tag,
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
