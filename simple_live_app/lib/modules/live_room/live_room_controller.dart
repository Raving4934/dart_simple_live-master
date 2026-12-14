import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';
import 'package:share_plus/share_plus.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/theme/slive_theme.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/app/utils/operation_generation.dart';
import 'package:simple_live_app/app/utils/playback_url_policy.dart';
import 'package:simple_live_app/app/utils/sandbox.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/live_room/chat/bounded_deferred_buffer.dart';
import 'package:simple_live_app/modules/live_room/chat/danmaku_shield_matcher.dart';
import 'package:simple_live_app/modules/live_room/gift/huya_gift_danmaku_event.dart';
import 'package:simple_live_app/modules/live_room/player/player_controller.dart';
import 'package:simple_live_app/modules/settings/danmu_settings_page.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/app_shutdown_service.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/services/history_service.dart';
import 'package:simple_live_app/src/rust/api/danmaku_mask.dart';
import 'package:simple_live_app/widgets/desktop_refresh_button.dart';
import 'package:simple_live_app/widgets/follow_user_item.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

class LiveRoomController extends PlayerController with WidgetsBindingObserver {
  final Site pSite;
  final String pRoomId;
  late LiveDanmaku liveDanmaku;
  DanmakuMask? rustDanmakuMask;
  ({bool enabled, int window, bool normalize, int frequency})? _danmakuSettings;
  List<LiveMessage> _danmakuBuffer = [];
  Timer? _routeStartTimer;
  Timer? _danmakuTimer;
  Timer? _superChatTimer;
  Timer? _superChatExpiryTimer;
  bool _superChatTabVisible = false;

  final OperationGeneration _roomGeneration = OperationGeneration();
  final OperationGeneration _playbackGeneration = OperationGeneration();
  int? _playerPlaybackGeneration;
  int? _recoveringPlaybackGeneration;
  Duration? _playbackPosition;
  Future<void> _playerOperation = Future<void>.value();
  int? _loadingDialogGeneration;

  LiveRoomController({
    required this.pSite,
    required this.pRoomId,
  }) {
    rxSite = pSite.obs;
    rxRoomId = pRoomId.obs;
    liveDanmaku = site.liveSite.getDanmaku();
    // 抖音应该默认是竖屏的
    if (site.id == "douyin") {
      isVertical.value = true;
    }
  }

  late Rx<Site> rxSite;
  Site get site => rxSite.value;
  late Rx<String> rxRoomId;
  String get roomId => rxRoomId.value;

  Rx<LiveRoomDetail?> detail = Rx<LiveRoomDetail?>(null);
  var online = 0.obs;
  var fansCount = 0.obs;
  final RxnInt vipCount = RxnInt();
  var followed = false.obs;
  var liveStatus = false.obs;
  RxList<LiveSuperChatMessage> superChats = RxList<LiveSuperChatMessage>();

  /// 滚动控制
  final ScrollController scrollController = ScrollController();

  /// 聊天信息
  RxList<LiveMessage> messages = RxList<LiveMessage>();
  final BoundedDeferredBuffer<LiveMessage> _chatMessageBuffer =
      BoundedDeferredBuffer<LiveMessage>(maxVisible: 400, maxDeferred: 100);
  final List<LiveMessage> _chatMessages = <LiveMessage>[];
  final List<LiveMessage> _pendingChatMessages = <LiveMessage>[];
  final ListQueue<LiveMessage> _recentChatMessages = ListQueue<LiveMessage>();
  bool _chatMessagesDirty = false;
  Timer? _chatFlushTimer;
  bool _chatScrollScheduled = false;
  final DanmakuShieldMatcher _shieldMatcher = DanmakuShieldMatcher();
  int _shieldedMessageCount = 0;

  /// 虎牙礼物特效只保留一个活动项和少量待显示项，防止礼物高峰堆积动画。
  final Rxn<HuyaGiftDanmakuEvent> activeHuyaGiftEffect =
      Rxn<HuyaGiftDanmakuEvent>();
  final HuyaGiftDanmakuQueue _huyaGiftQueue =
      HuyaGiftDanmakuQueue(maxPending: 3);
  Timer? _huyaGiftEffectTimer;
  Worker? _huyaGiftSettingWorker;
  Worker? _huyaGiftLiveStatusWorker;
  int _huyaGiftEffectSequence = 0;

  /// 清晰度数据
  RxList<LivePlayQuality> qualites = RxList<LivePlayQuality>();

  /// 当前清晰度
  var currentQuality = -1;
  var currentQualityInfo = "".obs;

  /// 线路数据
  RxList<String> playUrls = RxList<String>();

  Map<String, String>? playHeaders;

  /// 当前线路
  var currentLineIndex = -1;
  var currentLineInfo = "".obs;

  /// 退出倒计时
  var countdown = 60.obs;

  Timer? autoExitTimer;
  Timer? _autoExitGraceTimer;

  /// 设置的自动关闭时间（分钟）
  var autoExitMinutes = 60.obs;

  ///是否延迟自动关闭
  var delayAutoExit = false.obs;

  /// 是否启用自动关闭
  var autoExitEnable = false.obs;

  /// 是否禁用自动滚动聊天栏
  /// - 当用户向上滚动聊天栏时，不再自动滚动
  var disableAutoScroll = false.obs;

  /// 是否处于后台
  var isBackground = false;

  /// 直播间加载失败
  var loadError = false.obs;
  Object? error;
  StackTrace? errorStackTrace;

  @override
  void onInit() {
    WidgetsBinding.instance.addObserver(this);
    initAutoExit();
    showDanmakuState.value = AppSettingsController.instance.danmuEnable.value;
    _huyaGiftSettingWorker = ever<bool>(
      AppSettingsController.instance.huyaGiftDanmakuEnable,
      (enabled) {
        if (!enabled) _clearHuyaGiftEffects();
      },
    );
    _huyaGiftLiveStatusWorker = ever<bool>(liveStatus, (isLive) {
      if (!isLive) _clearHuyaGiftEffects();
    });
    followed.value =
        DBService.instance.getFollowExist("${site.id}_$roomId");
    // 等顶层路由转场完成后再启动关注数据和直播间网络请求。之前只延后一帧，
    // 房间详情、WebSocket 与响应式更新仍会撞进 180ms 的进入动画窗口。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isClosed) return;
      _routeStartTimer = Timer(SliveMotion.route, () {
        _routeStartTimer = null;
        if (isClosed) return;
        if (FollowService.instance.followList.isEmpty) {
          FollowService.instance.loadData();
        }
        loadData();
      });
    });

    scrollController.addListener(scrollListener);

    _updateDanmakuMask();
    super.onInit();
  }

  bool _isRoomGenerationActive(int generation) {
    return !isClosed && _roomGeneration.isCurrent(generation);
  }

  bool _isPlaybackGenerationActive(
    int roomGeneration,
    int playbackGeneration,
  ) {
    return _isRoomGenerationActive(roomGeneration) &&
        _playbackGeneration.isCurrent(playbackGeneration);
  }

  Future<void> _queuePlayerOperation(
    Future<void> Function() operation,
  ) {
    final queued = _playerOperation.catchError((_) {}).then((_) => operation());
    _playerOperation = queued.catchError(
      (Object error, StackTrace stackTrace) {
        Log.e('播放器操作失败: $error', stackTrace);
      },
    );
    return queued;
  }

  void _clearDanmakuBuffer() {
    _danmakuTimer?.cancel();
    _danmakuTimer = null;
    _danmakuBuffer.clear();
  }

  void _updateDanmakuMask({bool reset = false}) {
    final settings = AppSettingsController.instance;
    final next = (
      enabled: settings.danmakuMaskEnable.value,
      window: settings.danmuWindowMs.value,
      normalize: settings.danmuTextNormalization.value,
      frequency: settings.danmuFrequencyControl.value
          ? settings.danmuMaxFrequency.value
          : 1,
    );
    if (!reset && next == _danmakuSettings) return;
    // 已接收的消息先按旧设置处理，新设置从下一条消息开始生效。
    _processDanmakuBuffer();
    rustDanmakuMask?.dispose();
    rustDanmakuMask = next.enabled
        ? DanmakuMask(
            windowSeconds: next.window,
            useNormalization: next.normalize,
            maxFrequency: next.frequency,
          )
        : null;
    _danmakuSettings = next;
  }

  void _scheduleDanmakuBufferProcessing() {
    // 满批立即处理，不丢弃原始输入，也不积累等待 Rust 的异步任务。
    if (_danmakuBuffer.length >= 256) {
      _processDanmakuBuffer();
      return;
    }
    _danmakuTimer ??= Timer(
      const Duration(milliseconds: 500),
      _processDanmakuBuffer,
    );
  }

  void _processDanmakuBuffer() {
    _danmakuTimer?.cancel();
    _danmakuTimer = null;
    if (_danmakuBuffer.isEmpty) return;
    final batch = _danmakuBuffer;
    _danmakuBuffer = [];
    final allowed = rustDanmakuMask!.allowListBatch(
      texts: batch.map((message) => message.message).toList(),
      nowMs: BigInt.from(DateTime.now().millisecondsSinceEpoch),
    );
    final filtered = [
      for (var index = 0; index < batch.length; index++)
        if (allowed[index] == 1) batch[index],
    ];
    if (filtered.isNotEmpty) _displayChatMessages(filtered);
  }

  void _displayChatMessages(List<LiveMessage> batch) {
    _appendChatMessages(batch);
    if (!liveStatus.value || isBackground) return;
    addDanmaku(batch
        .map((message) => DanmakuContentItem(
              message.message,
              color: Color.fromARGB(
                255,
                message.color.r,
                message.color.g,
                message.color.b,
              ),
            ))
        .toList());
  }

  void scrollListener() {
    if (scrollController.position.userScrollDirection ==
        ScrollDirection.forward) {
      disableAutoScroll.value = true;
    }
  }

  /// 初始化自动关闭倒计时
  void initAutoExit() {
    if (AppSettingsController.instance.autoExitEnable.value) {
      autoExitEnable.value = true;
      autoExitMinutes.value =
          AppSettingsController.instance.autoExitDuration.value;
      setAutoExit();
    } else {
      autoExitMinutes.value =
          AppSettingsController.instance.roomAutoExitDuration.value;
    }
  }

  void setAutoExit() {
    autoExitTimer?.cancel();
    autoExitTimer = null;
    _autoExitGraceTimer?.cancel();
    _autoExitGraceTimer = null;
    if (!autoExitEnable.value) return;

    countdown.value = autoExitMinutes.value * 60;
    autoExitTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      countdown.value -= 1;
      if (countdown.value > 0) return;

      timer.cancel();
      autoExitTimer = null;
      _autoExitGraceTimer = Timer(const Duration(seconds: 10), () async {
        await WakelockPlus.disable();
        await AppShutdownService.instance.requestExit();
      });
      final delay = await Utils.showAlertDialog(
        "定时关闭已到时,是否延迟关闭?",
        title: "延迟关闭",
        confirm: "延迟",
        cancel: "关闭",
        selectable: true,
      );
      if (isClosed) {
        _autoExitGraceTimer?.cancel();
        _autoExitGraceTimer = null;
        return;
      }
      if (delay) {
        _autoExitGraceTimer?.cancel();
        _autoExitGraceTimer = null;
        delayAutoExit.value = true;
        showAutoExitSheet();
        setAutoExit();
      } else {
        delayAutoExit.value = false;
        await WakelockPlus.disable();
        await AppShutdownService.instance.requestExit();
      }
    });
  }
  // 弹窗逻辑

  Future<void> refreshRoom() async {
    _roomGeneration.next();
    _playbackGeneration.next();
    _clearDanmakuBuffer();
    _clearHuyaGiftEffects();
    superChats.clear();
    _superChatTimer?.cancel();
    _superChatTimer = null;
    final currentDanmaku = liveDanmaku;
    await currentDanmaku.stop();
    if (isClosed) return;
    await loadData();
  }

  /// 聊天栏始终滚动到底部
  void chatScrollToBottom() {
    if (scrollController.hasClients) {
      // 如果手动上拉过，就不自动滚动到底部
      if (disableAutoScroll.value) {
        return;
      }
      scrollController.jumpTo(scrollController.position.maxScrollExtent);
    }
  }

  /// 初始化弹幕接收事件
  void initDanmau(LiveDanmaku danmaku, int generation) {
    danmaku.onMessage = (message) {
      if (_isRoomGenerationActive(generation)) onWSMessage(message);
    };
    danmaku.onClose = (message) {
      if (_isRoomGenerationActive(generation)) onWSClose(message);
    };
    danmaku.onReady = () {
      if (_isRoomGenerationActive(generation)) onWSReady();
    };
  }

  /// 接收到WebSocket信息
  void onWSMessage(LiveMessage msg) {
    if (isClosed) return;
    if (msg.type == LiveMessageType.chat) {
      final matchedRule = _shieldMatcher.match(
        msg.message,
        AppSettingsController.instance.shieldList,
        onInvalidRegex: (rule) => Log.d("关键词：$rule 正则格式错误"),
      );
      if (matchedRule != null) {
        _shieldedMessageCount++;
        // 高频命中只做采样日志，避免热门房间反复写入完整弹幕内容。
        if (_shieldedMessageCount == 1 || _shieldedMessageCount % 50 == 0) {
          Log.d("弹幕屏蔽命中：$matchedRule，累计 $_shieldedMessageCount 条");
        }
        return;
      }

      _updateDanmakuMask();
      // 前台仍按已发布的聊天数预加载；后台按同一有界聊天快照计数。
      final chatCount = isBackground ? _chatMessages.length : messages.length;
      if (rustDanmakuMask != null && chatCount > 50) {
        _danmakuBuffer.add(msg);
        _scheduleDanmakuBufferProcessing();
      } else {
        _displayChatMessages([msg]);
      }
    } else if (msg.type == LiveMessageType.online) {
      online.value = msg.data;
    } else if (msg.type == LiveMessageType.superChat) {
      superChats.add(msg.data);
      _scheduleSuperChatExpiry();
      _ensureSuperChatTimer();
    } else if (msg.type == LiveMessageType.gift) {
      _handleGiftMessage(msg);
    } else if (msg.type == LiveMessageType.vipCount) {
      final count = _parseVipCount(msg.data);
      if (count != null) {
        // 贵宾总数是服务端快照，只能覆盖，不能通过进场事件推算。
        vipCount.value = count;
      }
    } else if (msg.type == LiveMessageType.vipEnter) {
      // 进场事件只进入普通聊天流，不参与贵宾人数推算，也不再占用独立
      // 固定区域；其视觉样式由聊天气泡设置统一控制。
      if (msg.message.isNotEmpty) {
        _appendChatMessages([msg]);
      }
    }
  }

  int? _parseVipCount(dynamic data) {
    dynamic value = data;
    if (data is Map) {
      value = data["count"];
    }
    if (value is num) {
      final count = value.toInt();
      return count >= 0 ? count : null;
    }
    return null;
  }

  void _appendChatMessages(Iterable<LiveMessage> newMessages) {
    if (isBackground) {
      _storeChatMessages(newMessages);
      return;
    }
    // 保留前400条和后400条，发布时才能沿用原有的滚动状态决定策略：
    // 上拉时补足最早记录并留最后100条，自动滚动时只留最后400条。
    final visibleLimit = _chatMessageBuffer.maxVisible;
    for (final message in newMessages) {
      if (_pendingChatMessages.length < visibleLimit) {
        _pendingChatMessages.add(message);
      } else {
        if (_recentChatMessages.length == visibleLimit) {
          _recentChatMessages.removeFirst();
        }
        _recentChatMessages.addLast(message);
      }
    }
    _chatFlushTimer ??= Timer(
      const Duration(milliseconds: 24),
      _flushChatMessages,
    );
  }

  void _storeChatMessages(Iterable<LiveMessage> batch) {
    final added = _chatMessageBuffer.append(
      _chatMessages,
      batch,
      preserveVisible: disableAutoScroll.value,
    );
    if (added > 0) _chatMessagesDirty = true;
  }

  void _flushChatMessages() {
    _chatFlushTimer?.cancel();
    _chatFlushTimer = null;
    _storeChatMessages(_pendingChatMessages.followedBy(_recentChatMessages));
    _pendingChatMessages.clear();
    _recentChatMessages.clear();
    _publishChatMessages();
  }

  void _publishChatMessages() {
    if (!_chatMessagesDirty || isBackground || isClosed) return;
    _chatMessagesDirty = false;
    messages.value = List.of(_chatMessages);
    _scheduleChatScrollToBottom();
  }

  void _scheduleChatScrollToBottom() {
    if (_chatScrollScheduled || isClosed) return;
    _chatScrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _chatScrollScheduled = false;
      if (!isClosed && !isBackground) chatScrollToBottom();
    });
  }

  void resumeChatAutoScroll() {
    disableAutoScroll.value = false;
    if (_chatMessageBuffer.resume(_chatMessages) > 0) {
      _chatMessagesDirty = true;
    }
    _publishChatMessages();
    _scheduleChatScrollToBottom();
  }

  void _handleGiftMessage(LiveMessage message) {
    final action = resolveGiftMessageUiAction(
      isHuya: site.id == Constant.kHuya,
      giftDanmakuEnabled:
          AppSettingsController.instance.huyaGiftDanmakuEnable.value,
      isLive: liveStatus.value,
      isBackground: isBackground,
    );

    switch (action) {
      case GiftMessageUiAction.appendText:
        // 非虎牙平台仍保留原有的文字礼物事件。
        _appendChatMessages([message]);
        return;
      case GiftMessageUiAction.discard:
        return;
      case GiftMessageUiAction.showHuyaEffect:
        final event = HuyaGiftDanmakuEvent.fromMessage(
          message,
          sequence: ++_huyaGiftEffectSequence,
        );
        final previousActive = _huyaGiftQueue.active;
        final shouldPresentImmediately = _huyaGiftQueue.enqueue(event);
        if (shouldPresentImmediately) {
          _presentActiveHuyaGift();
        } else if (!identical(previousActive, _huyaGiftQueue.active)) {
          // 特效后的真实交易只回填同一张卡片，不重置原来的退场时刻。
          activeHuyaGiftEffect.value = _huyaGiftQueue.active;
        }
        return;
    }
  }

  void _presentActiveHuyaGift() {
    _huyaGiftEffectTimer?.cancel();
    activeHuyaGiftEffect.value = _huyaGiftQueue.active;
    final event = _huyaGiftQueue.active;
    if (event == null) return;

    _huyaGiftEffectTimer = Timer(resolveHuyaGiftDisplayDuration(event), () {
      _huyaGiftQueue.advance();
      _presentActiveHuyaGift();
    });
  }

  void _clearHuyaGiftEffects() {
    _huyaGiftEffectTimer?.cancel();
    _huyaGiftEffectTimer = null;
    _huyaGiftQueue.clear();
    activeHuyaGiftEffect.value = null;
  }

  /// 添加一条系统消息
  void addSysMsg(String msg) {
    _storeChatMessages([
      LiveMessage(
        type: LiveMessageType.chat,
        userName: "LiveSysMessage",
        message: msg,
        color: LiveMessageColor.white,
      ),
    ]);
    _publishChatMessages();
  }

  /// 接收到WebSocket关闭信息
  void onWSClose(String msg) {
    addSysMsg(msg);
  }

  /// WebSocket准备就绪
  void onWSReady() {
    addSysMsg("弹幕服务器连接正常");
  }

  /// 加载直播间信息。每次调用都会创建新代际，旧请求只能自然结束，
  /// 不能再提交详情、播放地址、弹幕连接或错误状态。
  Future<void> loadData() async {
    final roomGeneration = _roomGeneration.next();
    final playbackGeneration = _playbackGeneration.next();
    final siteSnapshot = site;
    final roomIdSnapshot = roomId;
    final danmakuSnapshot = liveDanmaku;
    _clearDanmakuBuffer();

    final showLoadingDialog = detail.value != null;
    if (showLoadingDialog) {
      _loadingDialogGeneration = roomGeneration;
      SmartDialog.showLoading(msg: "");
    }

    try {
      loadError.value = false;
      error = null;
      errorStackTrace = null;
      vipCount.value = siteSnapshot.id == Constant.kHuya ? null : 0;
      addSysMsg("正在读取直播间信息");

      final roomDetail = await siteSnapshot.liveSite.getRoomDetail(
        roomId: roomIdSnapshot,
      );
      if (!_isRoomGenerationActive(roomGeneration)) return;
      detail.value = roomDetail;

      if (siteSnapshot.id == Constant.kDouyin &&
          roomDetail.roomId != roomIdSnapshot) {
        rxRoomId.value = roomDetail.roomId;
        if (followed.value) {
          await FollowService.instance.updateFollowInfo(
            "${siteSnapshot.id}_$roomIdSnapshot",
            siteSnapshot.id,
            roomDetail.roomId,
            roomDetail,
          );
        } else {
          followed.value = DBService.instance.getFollowExist(
            "${siteSnapshot.id}_${roomDetail.roomId}",
          );
        }
      }

      if (!_isRoomGenerationActive(roomGeneration)) return;
      unawaited(
        _loadSuperChatMessages(
          roomGeneration: roomGeneration,
          siteSnapshot: siteSnapshot,
          roomDetail: roomDetail,
        ),
      );

      await addHistory();
      if (!_isRoomGenerationActive(roomGeneration)) return;
      followed.value = DBService.instance.getFollowExist(
        "${siteSnapshot.id}_${rxRoomId.value}",
      );
      online.value = roomDetail.online;
      fansCount.value = roomDetail.fansCount ?? 0;
      if (siteSnapshot.id != Constant.kHuya) {
        vipCount.value = roomDetail.vipCount ?? 0;
      }
      liveStatus.value = roomDetail.status || roomDetail.isRecord;

      if (liveStatus.value) {
        addSysMsg("开始连接弹幕服务器");
        initDanmau(danmakuSnapshot, roomGeneration);
        await Future.wait<void>([
          _loadPlayQualities(
            roomGeneration: roomGeneration,
            playbackGeneration: playbackGeneration,
            siteSnapshot: siteSnapshot,
            roomDetail: roomDetail,
          ),
          _startDanmakuSession(
            generation: roomGeneration,
            danmaku: danmakuSnapshot,
            args: roomDetail.danmakuData,
          ),
        ]);
      }
      if (_isRoomGenerationActive(roomGeneration) && roomDetail.isRecord) {
        addSysMsg("当前主播未开播，正在轮播录像");
      }
    } catch (exception, stackTrace) {
      if (!_isRoomGenerationActive(roomGeneration)) return;
      Log.e('直播间加载失败: $exception', stackTrace);
      error = exception;
      errorStackTrace = stackTrace;
      loadError.value = true;
    } finally {
      if (_loadingDialogGeneration == roomGeneration) {
        _loadingDialogGeneration = null;
        SmartDialog.dismiss(status: SmartStatus.loading);
      }
    }
  }

  Future<void> _startDanmakuSession({
    required int generation,
    required LiveDanmaku danmaku,
    required dynamic args,
  }) async {
    try {
      await danmaku.start(args);
      if (!_isRoomGenerationActive(generation)) {
        await danmaku.stop();
      }
    } catch (exception, stackTrace) {
      if (!_isRoomGenerationActive(generation)) return;
      Log.e('弹幕连接失败: $exception', stackTrace);
      addSysMsg("弹幕服务器连接失败");
    }
  }

  /// 初始化播放器清晰度。
  Future<void> getPlayQualites() async {
    final roomDetail = detail.value;
    if (roomDetail == null) return;
    final roomGeneration = _roomGeneration.current;
    final playbackGeneration = _playbackGeneration.next();
    await _loadPlayQualities(
      roomGeneration: roomGeneration,
      playbackGeneration: playbackGeneration,
      siteSnapshot: site,
      roomDetail: roomDetail,
    );
  }

  Future<void> _loadPlayQualities({
    required int roomGeneration,
    required int playbackGeneration,
    required Site siteSnapshot,
    required LiveRoomDetail roomDetail,
  }) async {
    currentQuality = -1;
    try {
      final qualities = await siteSnapshot.liveSite.getPlayQualites(
        detail: roomDetail,
      );
      if (!_isPlaybackGenerationActive(
        roomGeneration,
        playbackGeneration,
      )) {
        return;
      }
      if (qualities.isEmpty) {
        SmartDialog.showToast("无法读取播放清晰度");
        return;
      }

      qualites.assignAll(qualities);
      final qualityLevel = await getQualityLevel();
      if (!_isPlaybackGenerationActive(
        roomGeneration,
        playbackGeneration,
      )) {
        return;
      }
      currentQuality = switch (qualityLevel) {
        2 => 0,
        0 => qualities.length - 1,
        _ => (qualities.length / 2).floor(),
      };
      await _loadPlayUrl(
        roomGeneration: roomGeneration,
        playbackGeneration: playbackGeneration,
        siteSnapshot: siteSnapshot,
        roomDetail: roomDetail,
        quality: qualities[currentQuality],
      );
    } catch (exception, stackTrace) {
      if (!_isPlaybackGenerationActive(
        roomGeneration,
        playbackGeneration,
      )) {
        return;
      }
      Log.e('读取播放清晰度失败: $exception', stackTrace);
      SmartDialog.showToast("无法读取播放清晰度");
    }
  }

  Future<int> getQualityLevel() async {
    var qualityLevel = AppSettingsController.instance.qualityLevel.value;
    try {
      final connectivityResult = await Connectivity().checkConnectivity();
      if (connectivityResult.contains(ConnectivityResult.mobile)) {
        qualityLevel =
            AppSettingsController.instance.qualityLevelCellular.value;
      }
    } catch (exception, stackTrace) {
      Log.e('读取网络类型失败: $exception', stackTrace, false);
    }
    return qualityLevel;
  }

  Future<void> getPlayUrl() async {
    final roomDetail = detail.value;
    if (roomDetail == null ||
        currentQuality < 0 ||
        currentQuality >= qualites.length) {
      return;
    }
    final roomGeneration = _roomGeneration.current;
    final playbackGeneration = _playbackGeneration.next();
    await _loadPlayUrl(
      roomGeneration: roomGeneration,
      playbackGeneration: playbackGeneration,
      siteSnapshot: site,
      roomDetail: roomDetail,
      quality: qualites[currentQuality],
    );
  }

  Future<void> _loadPlayUrl({
    required int roomGeneration,
    required int playbackGeneration,
    required Site siteSnapshot,
    required LiveRoomDetail roomDetail,
    required LivePlayQuality quality,
  }) async {
    currentQualityInfo.value = quality.quality;
    currentLineInfo.value = "";
    currentLineIndex = -1;
    final playUrl = await siteSnapshot.liveSite.getPlayUrls(
      detail: roomDetail,
      quality: quality,
    );
    if (!_isPlaybackGenerationActive(
      roomGeneration,
      playbackGeneration,
    )) {
      return;
    }
    if (playUrl.urls.isEmpty) {
      SmartDialog.showToast("无法读取播放地址");
      return;
    }

    playUrls.assignAll(playUrl.urls);
    playHeaders = playUrl.headers == null
        ? null
        : Map<String, String>.of(playUrl.headers!);
    await changePlayLine(0, playbackGeneration: playbackGeneration);
  }

  Future<void> changePlayLine(int index, {int? playbackGeneration}) async {
    if (index < 0 || index >= playUrls.length) return;
    currentLineIndex = index;
    mediaErrorRetryCount = 0;
    _lastPlaybackError = null;
    // 初次地址加载沿用请求代次，让上游仍能报告本次打开失败。
    await _openMedia(
      _roomGeneration.current,
      playbackGeneration ?? _playbackGeneration.next(),
    );
  }

  Future<void> _openMedia(int roomGeneration, int playbackGeneration) async {
    final index = currentLineIndex;
    currentLineInfo.value = "线路${index + 1}";
    errorMsg.value = "";
    final media = Media(
      applyPlaybackUrlPolicy(
        playUrls[index],
        forceHttps: AppSettingsController.instance.playerForceHttps.value,
      ),
      httpHeaders: playHeaders == null
          ? null
          : Map<String, String>.of(playHeaders!),
    );

    await _queuePlayerOperation(() async {
      if (!_isPlaybackGenerationActive(
        roomGeneration,
        playbackGeneration,
      )) {
        return;
      }
      await ensurePlayerRuntimeReady();
      if (!_isPlaybackGenerationActive(
        roomGeneration,
        playbackGeneration,
      )) {
        return;
      }
      await initializePlayer();
      if (!_isPlaybackGenerationActive(
        roomGeneration,
        playbackGeneration,
      )) {
        return;
      }
      // 一个 open 对应一次尝试；线路选择只由本控制器负责。
      _playerPlaybackGeneration = playbackGeneration;
      _playbackPosition = null;
      await player.open(media);
      if (_isPlaybackGenerationActive(roomGeneration, playbackGeneration)) {
        _playbackPosition = Duration.zero;
      }
    });
  }

  int mediaErrorRetryCount = 0;
  String? _lastPlaybackError;

  @override
  void mediaPosition(Duration position) {
    final generation = _playerPlaybackGeneration;
    final previous = _playbackPosition;
    // playing 在媒体加载前就可能为 true；只接受当前已打开、未失败尝试的进度。
    if (generation == null ||
        previous == null ||
        generation == _recoveringPlaybackGeneration ||
        !_isPlaybackGenerationActive(_roomGeneration.current, generation) ||
        position <= previous) {
      return;
    }
    _playbackPosition = position;
    mediaErrorRetryCount = 0;
    _lastPlaybackError = null;
  }

  @override
  void mediaEnd() {
    super.mediaEnd();
    unawaited(_recoverPlayback());
  }

  @override
  void mediaError(String error) {
    super.mediaError(error);
    if (_playerPlaybackGeneration == _playbackGeneration.current) {
      _lastPlaybackError = error;
    }
    unawaited(_recoverPlayback());
  }

  Future<void> _recoverPlayback() async {
    final roomGeneration = _roomGeneration.current;
    final playbackGeneration = _playerPlaybackGeneration;
    if (playbackGeneration == null ||
        playbackGeneration == _recoveringPlaybackGeneration ||
        !_isPlaybackGenerationActive(roomGeneration, playbackGeneration)) {
      return;
    }
    // 合并同一次失败的 error/completed，不阻止新 generation 接收自己的错误。
    _recoveringPlaybackGeneration = playbackGeneration;

    if (mediaErrorRetryCount < 2) {
      final attempt = mediaErrorRetryCount + 1;
      Log.d("播放中断，尝试第$attempt次恢复");
      if (attempt > 1) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (!_isPlaybackGenerationActive(roomGeneration, playbackGeneration)) {
        return;
      }
      mediaErrorRetryCount = attempt;
      await _openMedia(roomGeneration, _playbackGeneration.next());
      return;
    }

    final nextIndex = currentLineIndex + 1;
    if (nextIndex < playUrls.length) {
      await changePlayLine(nextIndex);
      return;
    }

    final lastError = _lastPlaybackError;
    if (lastError == null || lastError.isEmpty) {
      Log.d("播放结束，所有线路均已结束");
      liveStatus.value = false;
    } else {
      errorMsg.value = "播放失败";
      SmartDialog.showToast("播放失败:$lastError");
    }
  }

  /// 读取SC
  Future<void> _loadSuperChatMessages({
    required int roomGeneration,
    required Site siteSnapshot,
    required LiveRoomDetail roomDetail,
  }) async {
    try {
      final sc = await siteSnapshot.liveSite.getSuperChatMessage(
        roomId: roomDetail.roomId,
      );
      if (!_isRoomGenerationActive(roomGeneration)) return;
      superChats.addAll(sc);
      _scheduleSuperChatExpiry();
      _ensureSuperChatTimer();
    } catch (exception, stackTrace) {
      if (!_isRoomGenerationActive(roomGeneration)) return;
      Log.e('SC读取失败: $exception', stackTrace);
      addSysMsg("SC读取失败");
    }
  }

  /// 移除掉已到期的SC
  void removeSuperChats() {
    var now = DateTime.now().millisecondsSinceEpoch;
    superChats.removeWhere((x) => x.endTime.millisecondsSinceEpoch <= now);
    if (superChats.isEmpty) {
      _superChatTimer?.cancel();
      _superChatTimer = null;
      _superChatExpiryTimer?.cancel();
      _superChatExpiryTimer = null;
    }
  }

  void setLiveRoomTabIndex(int index) {
    final visible = index == 1;
    if (_superChatTabVisible == visible) return;
    _superChatTabVisible = visible;
    if (visible) {
      removeSuperChats();
      _ensureSuperChatTimer();
    } else {
      _superChatTimer?.cancel();
      _superChatTimer = null;
    }
  }

  void _scheduleSuperChatExpiry() {
    _superChatExpiryTimer?.cancel();
    if (superChats.isEmpty) return;
    final now = DateTime.now();
    final nextExpiry = superChats
        .map((item) => item.endTime)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final delay = nextExpiry.difference(now);
    _superChatExpiryTimer = Timer(
      delay.isNegative ? Duration.zero : delay,
      () {
        removeSuperChats();
        _scheduleSuperChatExpiry();
      },
    );
  }

  void _ensureSuperChatTimer() {
    if (isBackground ||
        !_superChatTabVisible ||
        superChats.isEmpty ||
        _superChatTimer?.isActive == true) {
      return;
    }
    _superChatTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      superChats.refresh();
      removeSuperChats();
    });
  }

  /// 添加历史记录
  Future<void> addHistory() async {
    if (detail.value == null) {
      return;
    }
    var id = "${site.id}_$roomId";
    History history = History(
      id: id,
      roomId: roomId,
      siteId: site.id,
      userName: detail.value?.userName ?? "",
      face: detail.value?.userAvatar ?? "",
      updateTime: DateTime.now(),
    );
    await HistoryService.instance.start(history);
  }

  /// 关注用户
  Future<void> followUser() async {
    if (detail.value == null) {
      return;
    }
    var id = "${site.id}_$roomId";
    var historyDuration =
        DBService.instance.getHistory(id)?.watchDuration ?? "00:00:00";
    await FollowService.instance.addFollow(
      FollowUser(
        id: id,
        roomId: roomId,
        siteId: site.id,
        userName: detail.value?.userName ?? "",
        face: detail.value?.userAvatar ?? "",
        addTime: DateTime.now(),
        watchDuration: historyDuration,
      )
        ..liveStatus.value = liveStatus.value ? 2 : 1
        ..cover.value = detail.value?.cover ?? "",
    );
    followed.value = true;
    EventBus.instance.emit(Constant.kUpdateFollow, id);
  }

  /// 取消关注用户
  void removeFollowUser() async {
    if (detail.value == null) {
      return;
    }
    if (!await Utils.showAlertDialog("确定要取消关注该用户吗？", title: "取消关注")) {
      return;
    }

    var id = "${site.id}_$roomId";
    await FollowService.instance.removeFollowUser(id);
    followed.value = false;
    EventBus.instance.emit(Constant.kUpdateFollow, id);
  }

  void share() {
    if (detail.value == null) {
      return;
    }
    SharePlus.instance.share(ShareParams(text: detail.value!.url));
  }

  void copyUrl() {
    if (detail.value == null) {
      return;
    }
    Utils.copyToClipboard(detail.value!.url);
    SmartDialog.showToast("已复制直播间链接");
  }

  Future<void> visitWebLive() async {
    Uri uri = Uri.parse(detail.value!.url);
    if (await canLaunchUrl(uri) || runningInSandbox()) {
      await launchUrl(uri);
    } else {
      throw '无法打开网页 $uri';
    }
  }

  /// 底部打开播放器设置
  void showDanmuSettingsSheet() {
    Utils.showBottomSheet(
      title: "弹幕设置",
      child: ListView(
        padding: AppStyle.edgeInsetsA12,
        children: [
          DanmuSettingsView(
            danmakuController: danmakuController,
            onTapDanmuShield: () {
              Get.back();
              showDanmuShield();
            },
          ),
        ],
      ),
    );
  }

  void showVolumeSlider(BuildContext targetContext) {
    SmartDialog.showAttach(
      targetContext: targetContext,
      alignment: Alignment.topCenter,
      displayTime: const Duration(seconds: 3),
      maskColor: const Color(0x00000000),
      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            borderRadius: AppStyle.radius12,
            color: Theme.of(context).cardColor,
          ),
          padding: AppStyle.edgeInsetsA4,
          child: Obx(
            () => SizedBox(
              width: 200,
              child: Slider(
                min: 0,
                max: 100,
                value: AppSettingsController.instance.playerVolume.value,
                onChanged: (newValue) {
                  player.setVolume(newValue);
                  AppSettingsController.instance.setPlayerVolume(newValue);
                },
              ),
            ),
          ),
        );
      },
    );
  }

  void showQualitySheet() {
    Utils.showBottomSheet(
      title: "切换清晰度",
      child: RadioGroup(
        groupValue: currentQuality,
        onChanged: (e) async {
          Get.back();
          currentQuality = e ?? 0;
          await getPlayUrl();
        },
        child: ListView.builder(
          itemCount: qualites.length,
          itemBuilder: (_, i) {
            var item = qualites[i];
            return RadioListTile(
              value: i,
              title: Text(item.quality),
            );
          },
        ),
      ),
    );
  }

  void showPlayUrlsSheet() {
    Utils.showBottomSheet(
      title: "切换线路",
      child: RadioGroup(
        groupValue: currentLineIndex,
        onChanged: (e) {
          Get.back();
          changePlayLine(e ?? 0);
        },
        child: ListView.builder(
          itemCount: playUrls.length,
          itemBuilder: (_, i) {
            return RadioListTile(
              value: i,
              title: Text("线路${i + 1}"),
              secondary: Text(
                playUrls[i].contains(".flv") ? "FLV" : "HLS",
              ),
            );
          },
        ),
      ),
    );
  }

  void showPlayerSettingsSheet() {
    Utils.showBottomSheet(
      title: "画面尺寸",
      child: Obx(
        () => ListView(
          padding: AppStyle.edgeInsetsV12,
          children: [
            RadioGroup(
              groupValue: AppSettingsController.instance.scaleMode.value,
              onChanged: (e) {
                AppSettingsController.instance.setScaleMode(e ?? 0);
                updateScaleMode();
              },
              child: Column(
                children: [
                  RadioListTile(
                    value: 0,
                    title: const Text("适应"),
                    visualDensity: VisualDensity.compact,
                  ),
                  RadioListTile(
                    value: 1,
                    title: const Text("拉伸"),
                    visualDensity: VisualDensity.compact,
                  ),
                  RadioListTile(
                    value: 2,
                    title: const Text("铺满"),
                    visualDensity: VisualDensity.compact,
                  ),
                  RadioListTile(
                    value: 3,
                    title: const Text("16:9"),
                    visualDensity: VisualDensity.compact,
                  ),
                  RadioListTile(
                    value: 4,
                    title: const Text("4:3"),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void showDanmuShield() {
    Utils.showBottomSheet(
      title: "关键词屏蔽",
      child: const _DanmuShieldSheet(),
    );
  }

  void showFollowUserSheet() {
    Utils.showBottomSheet(
      title: "关注列表",
      child: Obx(
        () => Stack(
          children: [
            RefreshIndicator(
              onRefresh: FollowService.instance.loadData,
              child: ListView.builder(
                itemCount: FollowService.instance.liveList.length,
                itemBuilder: (_, i) {
                  var item = FollowService.instance.liveList[i];
                  return Obx(
                    () => FollowUserItem(
                      item: item,
                      playing: rxSite.value.id == item.siteId &&
                          rxRoomId.value == item.roomId,
                      onTap: () {
                        Get.back();
                        resetRoom(
                          Sites.allSites[item.siteId]!,
                          item.roomId,
                        );
                      },
                    ),
                  );
                },
              ),
            ),
            if (Platform.isLinux || Platform.isWindows || Platform.isMacOS)
              Positioned(
                right: 12,
                bottom: 12,
                child: Obx(
                  () => DesktopRefreshButton(
                    refreshing: FollowService.instance.updating.value,
                    onPressed: FollowService.instance.loadData,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void showAutoExitSheet() {
    if (AppSettingsController.instance.autoExitEnable.value &&
        !delayAutoExit.value) {
      SmartDialog.showToast("已设置了全局定时关闭");
      return;
    }
    Utils.showBottomSheet(
      title: "定时关闭",
      child: ListView(
        children: [
          Obx(
            () => SwitchListTile(
              title: Text(
                "启用定时关闭",
                style: Theme.of(Get.context!).textTheme.titleMedium,
              ),
              value: autoExitEnable.value,
              onChanged: (e) {
                autoExitEnable.value = e;

                setAutoExit();
                //controller.setAutoExitEnable(e);
              },
            ),
          ),
          Obx(
            () => ListTile(
              enabled: autoExitEnable.value,
              title: Text(
                "自动关闭时间：${autoExitMinutes.value ~/ 60}小时${autoExitMinutes.value % 60}分钟",
                style: Theme.of(Get.context!).textTheme.titleMedium,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                var value = await showTimePicker(
                  context: Get.context!,
                  initialTime: TimeOfDay(
                    hour: autoExitMinutes.value ~/ 60,
                    minute: autoExitMinutes.value % 60,
                  ),
                  initialEntryMode: TimePickerEntryMode.inputOnly,
                  builder: (_, child) {
                    return MediaQuery(
                      data: Get.mediaQuery.copyWith(
                        alwaysUse24HourFormat: true,
                      ),
                      child: child!,
                    );
                  },
                );
                if (value == null || (value.hour == 0 && value.minute == 0)) {
                  return;
                }
                var duration =
                    Duration(hours: value.hour, minutes: value.minute);
                autoExitMinutes.value = duration.inMinutes;
                AppSettingsController.instance
                    .setRoomAutoExitDuration(autoExitMinutes.value);
                //setAutoExitDuration(duration.inMinutes);
                setAutoExit();
              },
            ),
          ),
        ],
      ),
    );
  }

  void openNaviteAPP() async {
    var naviteUrl = "";
    var webUrl = "";
    if (site.id == Constant.kBiliBili) {
      naviteUrl = "bilibili://live/${detail.value?.roomId}";
      webUrl = "https://live.bilibili.com/${detail.value?.roomId}";
    } else if (site.id == Constant.kDouyin) {
      var args = detail.value?.danmakuData as DouyinDanmakuArgs;
      naviteUrl = "snssdk1128://webcast_room?room_id=${args.roomId}";
      webUrl = "https://live.douyin.com/${args.webRid}";
    } else if (site.id == Constant.kHuya) {
      var args = detail.value?.danmakuData as HuyaDanmakuArgs;
      naviteUrl =
          "yykiwi://homepage/index.html?banneraction=https%3A%2F%2Fdiy-front.cdn.huya.com%2Fzt%2Ffrontpage%2Fcc%2Fupdate.html%3Fhyaction%3Dlive%26channelid%3D${args.subSid}%26subid%3D${args.subSid}%26liveuid%3D${args.subSid}%26screentype%3D1%26sourcetype%3D0%26fromapp%3Dhuya_wap%252Fclick%252Fopen_app_guide%26&fromapp=huya_wap/click/open_app_guide";
      webUrl = "https://www.huya.com/${detail.value?.roomId}";
    } else if (site.id == Constant.kDouyu) {
      naviteUrl =
          "douyulink://?type=90001&schemeUrl=douyuapp%3A%2F%2Froom%3FliveType%3D0%26rid%3D${detail.value?.roomId}";
      webUrl = "https://www.douyu.com/${detail.value?.roomId}";
    }
    try {
      await launchUrlString(naviteUrl, mode: LaunchMode.externalApplication);
    } catch (e) {
      Log.logPrint(e);
      SmartDialog.showToast("无法打开APP，将使用浏览器打开");
      await launchUrlString(webUrl, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> resetRoom(Site site, String roomId) async {
    if (this.site == site && this.roomId == roomId) {
      return;
    }

    _roomGeneration.next();
    _playbackGeneration.next();
    _clearDanmakuBuffer();
    _chatFlushTimer?.cancel();
    _chatFlushTimer = null;
    _chatMessages.clear();
    _pendingChatMessages.clear();
    _recentChatMessages.clear();
    _chatMessagesDirty = false;
    _loadingDialogGeneration = null;
    SmartDialog.dismiss(status: SmartStatus.loading);

    final previousDanmaku = liveDanmaku;
    final historyReset = HistoryService.instance.stop();
    _clearHuyaGiftEffects();
    rxSite.value = site;
    rxRoomId.value = roomId;
    // 房间身份切换后立即清空旧房间快照，避免播放器停止期间短暂串房。
    vipCount.value = site.id == Constant.kHuya ? null : 0;
    detail.value = null;
    loadError.value = false;
    error = null;
    errorStackTrace = null;
    liveStatus.value = false;

    // 清除全部消息
    messages.clear();
    _chatMessageBuffer.clear();
    superChats.clear();
    _superChatTimer?.cancel();
    _superChatTimer = null;
    _superChatExpiryTimer?.cancel();
    _superChatExpiryTimer = null;
    danmakuController?.clear();

    // 重新设置LiveDanmaku
    liveDanmaku = site.liveSite.getDanmaku();
    _updateDanmakuMask(reset: true);

    await Future.wait<void>([
      previousDanmaku.stop(),
      _queuePlayerOperation(() => player.stop()),
      historyReset,
    ]);
    if (isClosed) return;

    // 刷新信息
    await loadData();
  }

  void copyErrorDetail() {
    Utils.copyToClipboard('''直播平台：${rxSite.value.name}
房间号：${rxRoomId.value}
错误信息：
${error?.toString()}
----------------
$errorStackTrace''');
    SmartDialog.showToast("已复制错误信息");
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    if (state != AppLifecycleState.resumed) {
      if (isBackground) return;
      // 离开前台时暂停绘制与短周期任务，避免切应用或锁屏后继续耗电。
      isBackground = true;
      danmakuController?.clear();
      danmakuController?.pause();
      _flushChatMessages();
      _superChatTimer?.cancel();
      _superChatTimer = null;
      _superChatExpiryTimer?.cancel();
      _superChatExpiryTimer = null;
      _clearHuyaGiftEffects();
      return;
    }

    if (!isBackground) return;
    // 先处理最后一批后台输入，不把它们补播为滚动弹幕。
    _processDanmakuBuffer();
    isBackground = false;
    danmakuController?.resume();
    _flushChatMessages();
    _scheduleSuperChatExpiry();
    _ensureSuperChatTimer();
  }

  @override
  void onClose() {
    _roomGeneration.next();
    _playbackGeneration.next();
    _clearDanmakuBuffer();
    WidgetsBinding.instance.removeObserver(this);
    scrollController.removeListener(scrollListener);
    _routeStartTimer?.cancel();
    _routeStartTimer = null;
    autoExitTimer?.cancel();
    _autoExitGraceTimer?.cancel();
    _chatFlushTimer?.cancel();
    _superChatTimer?.cancel();
    _superChatExpiryTimer?.cancel();
    _huyaGiftEffectTimer?.cancel();
    _huyaGiftSettingWorker?.dispose();
    _huyaGiftLiveStatusWorker?.dispose();

    // 返回手势/动画的关键帧里只停止会继续触发 UI 的监听与计时器。
    // WebSocket 关闭、历史持久化、Rust 资源释放都延后到页面已经稳定后，
    // 避免直播间返回叠加同步清理造成 16/24/33ms 长帧。
    final closingDanmaku = liveDanmaku;
    closingDanmaku.onMessage = null;
    closingDanmaku.onClose = null;
    closingDanmaku.onReady = null;
    final danmakuMask = rustDanmakuMask;
    final expectedHistoryId = '${site.id}_$roomId';
    danmakuController = null;
    super.onClose();

    Future<void>.delayed(SliveMotion.liveRoomCleanup, () {
      SchedulerBinding.instance.scheduleTask<void>(
        () async {
          _huyaGiftQueue.clear();
          _chatMessageBuffer.clear();
          _chatMessages.clear();
          _pendingChatMessages.clear();
          _recentChatMessages.clear();
          await Future.wait<void>([
            HistoryService.instance.stop(expectedRoomId: expectedHistoryId),
            closingDanmaku.stop(),
          ]).whenComplete(() => danmakuMask?.dispose());
        },
        Priority.idle,
        debugLabel: 'slive-live-room-cleanup',
      );
    });
  }
}

class _DanmuShieldSheet extends StatefulWidget {
  const _DanmuShieldSheet();

  @override
  State<_DanmuShieldSheet> createState() => _DanmuShieldSheetState();
}

class _DanmuShieldSheetState extends State<_DanmuShieldSheet> {
  final TextEditingController _keywordController = TextEditingController();
  bool _isAdding = false;

  @override
  void dispose() {
    _keywordController.dispose();
    super.dispose();
  }

  Future<void> _addKeyword() async {
    final keyword = _keywordController.text.trim();
    if (keyword.isEmpty) {
      SmartDialog.showToast("请输入关键词");
      return;
    }
    if (_isAdding) return;

    setState(() => _isAdding = true);
    try {
      await AppSettingsController.instance.addShieldList(keyword);
      if (mounted) _keywordController.clear();
    } finally {
      if (mounted) setState(() => _isAdding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: AppStyle.edgeInsetsA12,
      children: [
        TextField(
          controller: _keywordController,
          decoration: InputDecoration(
            contentPadding: AppStyle.edgeInsetsH12,
            border: const OutlineInputBorder(),
            hintText: "请输入关键词",
            suffixIcon: TextButton.icon(
              onPressed: _isAdding ? null : _addKeyword,
              icon: const Icon(Icons.add),
              label: const Text("添加"),
            ),
          ),
          onSubmitted: (_) => _addKeyword(),
        ),
        AppStyle.vGap12,
        Obx(
          () => Text(
            "已添加${AppSettingsController.instance.shieldList.length}个关键词（点击移除）",
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        AppStyle.vGap12,
        Obx(
          () => Wrap(
            runSpacing: 12,
            spacing: 12,
            children: AppSettingsController.instance.shieldList
                .map(
                  (item) => InkWell(
                    borderRadius: AppStyle.radius24,
                    onTap: () =>
                        AppSettingsController.instance.removeShieldList(item),
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey),
                        borderRadius: AppStyle.radius24,
                      ),
                      padding: AppStyle.edgeInsetsH12.copyWith(
                        top: 4,
                        bottom: 4,
                      ),
                      child: Text(
                        item,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ),
                )
                .toList(growable: false),
          ),
        ),
      ],
    );
  }
}
