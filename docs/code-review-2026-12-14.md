# 全链路审查与纵向重构记录（2026-12-14）

## 范围、基准和口径

- 仓库：`Raving4934/dart_simple_live-master`；审查基准：`931d30f1ed81405c60298337c14704287ce77af9`。以下问题定位均使用该提交的行号，避免后续删除/迁移使审查依据漂移。
- 自有生产源码：240 个 Dart 文件、50,243 物理行，以及 4 个 Rust 文件、202 物理行；测试：84 个 Dart 文件、14,737 物理行。统计排除 vendored packages、Cargokit、生成的 Hive/FRB/Protobuf/图标代码；这不是有效代码行数或测试覆盖率。最初按文件名粗统计多包含了 104 行生成代码，下述精确指标按文件头也识别生成代码，前后使用相同口径。
- 审查覆盖启动与持久化、首页/分类/搜索/关注、四个展示平台及隐藏 Twitch 的请求入口、播放/切线/退出、聊天与礼物、账号、局域网/房间/WebDAV 同步、历史配置、路由与 CI。采用全仓引用扫描、关键链人工追踪、现有测试和补充回归用例；不宣称逐行审计所有第三方实现。
- 业务契约以正常输入输出、配置格式、用户数据、请求顺序和生命周期为准。已证实的异常行为由回归用例明确纠正；不能把修复前的错误结果当成必须保留的业务功能。
- 不升级依赖，不改版本号或 `CHANGELOG.md`。每条业务链单独实施、验证并提交。提交作者与提交者均为当前仓库的 `Raving4934`。

## 活跃链路拓扑

```mermaid
flowchart TD
    A[启动与 Get 服务注册] --> B[Hive 设置与业务数据]
    A --> C[MediaKit 与 Rust 初始化]
    B --> D[首页 分类 搜索 关注]
    D --> E[LiveSite 四平台请求]
    E --> F[列表结果与分页状态]
    F --> D
    D --> G[直播间控制器]
    G --> H[线路解析与播放恢复]
    H --> I[PlayerController 与 MediaKit]
    G --> J[LiveDanmaku 与 WebSocket]
    J --> K[关键词过滤 Rust 去重 礼物处理]
    K --> L[聊天列表与视频覆盖层]
    G --> M[HistoryService 观看会话]
    M --> B
```

```mermaid
flowchart TD
    A[关注资料页] --> B[FollowService]
    C[局域网与房间同步] --> D[LocalSyncDataMerger]
    E[WebDAV 资源同步] --> F[关注与历史同步资源]
    D --> G[DBService 写锁]
    F --> G
    B --> G
    G --> H[关注 标签 历史 Hive Box]
    H --> I[响应式列表与事件更新]
    I --> A
```

局域网“不覆盖”合并和 WebDAV“双向增量”合并有不同业务语义，不能只因存在两个 merge 方法便直接合并。Huya 注册 ACK 与通用 WebSocket 重连也各自负责不同层次；本轮不把它们误判为旧轨道。

## 基线测试（已实际执行）

```text
flutter test --no-pub --concurrency=1 --reporter expanded
01:45 +381: All tests passed!

dart test --concurrency=1 --reporter expanded
00:08 +167 ~10: All tests passed!
```

Core 的 10 项跳过由原有测试开关决定，不能计作已验证。Console 只有一个无断言的占位测试，即使执行通过也不代表命令行为得到覆盖。现有 App 套件没有覆盖搜索查询交叠、真实播放恢复状态机、关注资料刷新保留数据这三条已发现的缺陷。

## 基线量化评分：60 / 100

这是有明确扣分依据的审查量表，不是自动工具给出的覆盖率、漏洞概率或线上稳定性分数。没有通过调整分母把未执行的真机/公网验证算作通过。

首轮评分为 64；继续纵向复核确认 R25 的跨网络快照回写和活动计时增量问题后，对基线的数据一致性追加扣 4 分，修订为 60。此分数始终评价重构前状态，不因补测数量增加就自动提高。

| 维度 | 权重 | 得分 | 扣分明细 |
| --- | ---: | ---: | --- |
| 业务正确性 | 30 | 19 | 搜索查询交叠会串结果/类型错误 −6；刷新关注资料破坏标签及用户字段 −5 |
| 异步生命周期与恢复 | 25 | 15 | 播放重试成功判据、恢复任务归属和双线路控制 −6；后台去重队列无界增长 −4 |
| 数据持久化与兼容 | 20 | 10 | 桌面旧数据迁移的全局跳过条件无法中断续迁 −4；多 Box 更新没有整体原子性证明、恢复链测试不足 −2；跨网络旧快照覆盖新状态、活动会话重复写回已上传增量 −4 |
| 结构与维护成本 | 15 | 10 | 存在明确零消费者的多套旧搜索/平台/去重实现 −3；控制器、服务重复维护关注标签关系 −2 |
| 验证与交付证据 | 10 | 6 | 三个关键业务缺陷没有针对性回归测试 −2；Console 无有效行为测试 −1；公网/真机/非 Android 构建覆盖不完整 −1 |
| **合计** | **100** | **60** | **扣分 40** |

已有的分页失败保留数据、历史写入排队、协议解包 fixture、礼物去重和退出刷新测试是实际优点，已反映在保留分数中。没有发现已证实的 P0；这不等于证明 P0 不存在。

## 结构化审查清单

路径相对于仓库根目录。严重级别：P1 表示明确影响用户数据、核心操作或持续运行的问题；P2 表示有边界条件的功能/效率/维护问题。下表同时记录修复优先级和范围，避免把审查发现冒充已全部修复。

| 编号 | 问题模块与基准路径:行号 | 级别 / 类型 | 原因、触发条件和改进方向 |
| --- | --- | --- | --- |
| R01 | `simple_live_app/lib/app/controller/base_controller.dart:83`；`simple_live_app/lib/modules/search/search_controller.dart:72` | P1 / 逻辑缺陷 | 旧请求未结束时切换关键词或房间/主播类型，新刷新被 busy guard 丢弃；旧响应继续写列表、页码、错误和 loading。应在唯一分页提交点校验请求归属，查询整体重置。 |
| R02 | `simple_live_app/lib/modules/search/douyin/douyin_search_controller.dart:1`、`simple_live_app/lib/modules/search/douyin/douyin_search_view.dart:1` | P2 / 双轨冗余 | 旧 WebView 搜索二文件 278 行，没有活跃路由、注册、测试或导入消费者。删除整套实现及注释分支，保留统一站点搜索。 |
| R03 | `simple_live_app/lib/modules/search/search_list_view.dart:41` | P2 / 代码异味 | 两份 PageGridView 配置只在列数、间距和卡片类型上不同。统一组件，保留原布局参数与卡片。 |
| R04 | `simple_live_app/lib/modules/live_room/live_room_controller.dart:927`、`:948`、`:997` | P1 / 双轨冗余、逻辑缺陷 | Native Playlist 自动前进与应用手动切线并存；`playing=true` 在真正网络成功前也会发出，却被用于清零失败次数。应只打开当前 Media，由唯一恢复流程控制线路，真实进度才确认恢复。 |
| R05 | `simple_live_app/lib/modules/live_room/live_room_controller.dart:61`、`:968` | P1 / 逻辑缺陷 | 旧线路恢复任务等待期间切到新线路，新线路错误加入旧 single-flight 后被吞；旧任务随后因 generation 失效退出。恢复任务必须属于当前播放代际。 |
| R06 | `simple_live_app/lib/modules/follow_user/follow_info_setting/follow_info_controller.dart:168`、`:190`、`:197` | P1 / 逻辑缺陷 | 同 ID 刷新先删加标签成员，再调用取消关注再次删除该成员；新建 FollowUser 未复制备注、同步增量、秒数等字段。刷新和迁移应共用一次明确的资料更新提交，避免借用取消关注链。 |
| R07 | `simple_live_app/lib/modules/follow_user/follow_user_controller.dart:162`；`simple_live_app/lib/modules/follow_user/follow_app_setting/follow_app_settings_controller.dart:188`；`simple_live_app/lib/services/follow_service.dart:275` | P2 / 双轨冗余 | 单项/批量取消关注在 controller 和 service 两次维护相同标签关系。关系写入权应归入服务，调用方只提交意图。 |
| R08 | `simple_live_app/lib/services/migration_service.dart:30`、`:43` | P1 / 逻辑缺陷 | 仅凭目标 followuser.hive 存在就跳过全部旧数据迁移；逐文件 copy→delete 期间中断后，后续历史/标签/设置不会再迁移。还缺少明确的目标目录创建。应按文件提交和续迁，保留历史文件名输入。 |
| R09 | `simple_live_app/lib/modules/live_room/live_room_controller.dart:238`、`:418`、`:1538` | P1 / 性能瓶颈 | 开启去重且聊天条数超过 50 后，后台仍向原始队列追加，但处理定时器暂停。已有 400/100 条聊天缓冲位于过滤之后，不能限制原始队列。直接加 cap 会改变“去重后保留最近记录”的语义，需先确定后台保留策略。 |
| R10 | `simple_live_app/lib/modules/live_room/danmu/danmaku_mask.dart:1` | P2 / 双轨冗余 | 253 行 Dart/Isolate 去重实现没有任何 import/export/调用；当前执行链使用生成的 Rust DanmakuMask。可独立删除旧实现，不能修改 Rust 去重语义来凑减行。 |
| R11 | `simple_live_core/lib/src/common/douyin/abogus.dart:1`、`simple_live_core/lib/src/common/douyin/douyin_utils.dart:1`、`simple_live_core/lib/src/common/douyin/douyinRequestParams.dart:1` | P2 / 双轨冗余 | 整个 534 行目录只有内部引用，没有外部导入或导出。活跃实现位于 platforms/douyin；该死目录不是旧 WebView 搜索的实际下游，应单独删除提交。 |
| R12 | `simple_live_app/lib/modules/home/home_list_controller.dart:20`；`simple_live_app/lib/modules/category/detail/category_detail_controller.dart:14`；`simple_live_app/lib/modules/search/search_list_controller.dart:24` | P2 / 性能瓶颈 | 丢弃 core 返回的 hasMore，基类把非空页当成还能继续。最后一页非空会多请求至少一页；需要跨全部 adapter 统一分页结果契约。 |
| R13 | `simple_live_core/lib/src/platforms/douyin/douyin_site.dart:189` | P2 / 逻辑缺陷 | 推荐请求不使用传入 page；第 1/2 页请求参数相同。服务端响应稳定时重复追加，是否随机推荐尚未实测。应先核实端点是分页还是采样接口，不能猜 cursor。 |
| R14 | `simple_live_core/lib/src/platforms/douyin/douyin_site.dart:32`；`simple_live_app/lib/services/follow_service.dart:488` | P2 / 性能瓶颈 | 缺少 ttwid 时多个关注详情请求并发触发相同 HEAD 初始化。默认并发 4 时可有 4 个初始化请求；可以统一为一个在途任务，失败可重试。这里是源码推导，非线上性能实测。 |
| R15 | `simple_live_app/lib/modules/settings/indexed_settings/indexed_settings_page.dart:62`；`simple_live_app/lib/modules/settings/indexed_settings/indexed_settings_controller.dart:14` | P2 / 逻辑缺陷 | 展示列表隐藏 Twitch，重排却按显示索引改完整列表；旧配置把隐藏项放前/中间时会移动错误站点。需以站点身份映射排序，而非混用两个索引空间。 |
| R16 | `simple_live_app/lib/services/bilibili_account_service.dart:39`；`simple_live_app/lib/services/platform_service.dart:50` | P2 / 逻辑缺陷 | 账号资料请求缺少 cookie/代际归属；换账号或登出后旧响应仍可能提交昵称、UID 或登出新账号。应以当前凭据快照界定提交权，补异步完成顺序测试。 |
| R17 | `simple_live_console/bin/simple_live_console.dart:13`、`:63`；`simple_live_console/test/all_live_console_test.dart:1` | P2 / 逻辑缺陷、测试缺口 | `-h` 先被少参数分支拒绝；清晰度输入只验证大于零而未验证上界；唯一测试无断言。应统一命令分发并测试参数/选择/错误出口。 |
| R18 | `simple_live_app/lib/widgets/page_grid_view.dart:227`；`simple_live_app/lib/app/theme/legacy_material.dart:1` | P2 / 结构债务 | EasyRefresh/原生刷新仍有不同平台的活跃消费者；旧 Flutter Material 与新插件类型也因 Get 4.x 仍有实际依赖。它们不是无消费者死代码。统一须覆盖所有消费者、平台手势和主题类型，不能先删入口再遗留悬空调用。 |
| R19 | `simple_live_app/lib/modules/live_room/live_room_controller.dart:1601`；`simple_live_app/lib/services/history_service.dart:178` | P1 / 逻辑缺陷 | 退出清理先 await 历史保存；写入重试仍失败时抛出，后面的 WebSocket stop 与 Rust dispose 被跳过。需要一条保证各资源均尝试释放、同时报告历史错误的清理链。 |
| R20 | `simple_live_app/lib/modules/live_room/live_room_controller.dart:225`、`:1511`；`simple_live_app/rust/src/api/danmaku_mask.rs:172` | P2 / 逻辑缺陷 | 去重实例只创建一次，设置变化及换房 reset 不重新应用配置；频次判断在已出现 hash 被拒绝之后执行，需先明确去重/频次配置语义再统一，而非直接改过滤结果。 |
| R21 | `simple_live_core/lib/src/platforms/huya/utils.dart:1` | P2 / 双轨冗余 | 与被实际导入的 huya_utils.dart 逐字节相同，旧文件没有导入/导出消费者。可独立删除 7 行。 |
| R22 | `simple_live_app/lib/modules/live_room/live_room_controller.dart:634`、`:637` | P1 / 双轨冗余、逻辑缺陷 | 抖音详情返回规范房间号后，另一条迁移链直接 deleteFollow→新建 FollowUser，且不等待写入；同样丢备注、时长、标签关系和历史。应与资料页身份迁移共用唯一服务入口，并处理活动历史会话和已排队写入，防止随后写回旧身份。 |
| R23 | `simple_live_app/lib/models/db/follow_user_sync_time.dart:4`；`simple_live_app/lib/modules/sync/remote_sync/webdav/resources/follow_sync_resource.dart:226`；`simple_live_app/lib/modules/sync/remote_sync/webdav/resources/history_sync_resource.dart:80` | P1 / 逻辑缺陷 | 身份迁移保留原 addTime 时，下次双向同步可能把新目标视为旧本地残留而移除，或由目标的旧墓碑覆盖。迁入已同步累计量还必须转成目标身份的待同步增量；只相加两份 pending 会丢失时长。旧 History 物理删除也不能阻止远端重新带回，需要与普通取消关注区别的持久删除语义。 |
| R24 | `simple_live_core/test/simple_live_core_test.dart:95`、`:148`；`simple_live_core/lib/src/platforms/bilibili/bilibili_site.dart:179` | P2 / 测试缺口、逻辑缺陷 | 公网测试固定请求房间 1111，并假定开播且 30 秒内必有聊天。实际测试时该房间 status=false；播放信息为空时 quality 解引用 null，后续 URL 测试连锁失败，弹幕握手成功但消息数为 0。需要有效的在播夹具与可靠清理；不能把这三次失败抹成通过。 |
| R25 | `simple_live_app/lib/modules/sync/remote_sync/webdav/executor/sync_executor.dart:109`、`:131`、`:144`、`:150`；`simple_live_app/lib/services/history_service.dart:151` | P1 / 逻辑缺陷 | 上传前读取的关注/历史快照在网络等待后精确回写，会撤销期间完成的迁移、删除新目标和恢复源记录；上传确认后的活动计时快照还会写回已消费的 pending。需要冻结本轮快照，在确认时只扣已上传增量，并使准备与确认分别使用同一观看会话边界，网络等待不持锁。 |
| R26 | `simple_live_app/lib/services/history_service.dart:140`、`:151` | P2 / 逻辑缺陷 | 每次用 delta.inSeconds 单独截断，小数秒会随多次 checkpoint 丢失，累计时长与待同步增量可能不一致。应按累计 elapsed 的整数秒差计算增量；重设计时基线也必须采用同一秒精度。 |

R04 的依赖证据使用锁文件固定的 MediaKit 提交 `f8f6cd518b8ae96d1f322dc7a17b2b321b0c2779`：`media_kit/lib/src/player/native/player/real.dart:202` 在真正开始媒体前发送 playing，`:1374` 的 START_FILE 同时发 playing 和 buffering，`:2134` 设置 keep-open=yes。[mpv 官方手册](https://mpv.io/manual/stable/#options-keep-open) 区分 yes 与 always：yes 仅保留最后一项，always 才禁止自动前进。结论由依赖源码与官方语义共同支持，不把 playing 布尔值推断成解码成功。

## 本轮优先实施计划

1. **搜索请求归属与分页提交。** 修改已有唯一状态机；全量迁移查询设置接口；删除旧 WebView 搜索轨道。验证新旧请求反序完成、失败污染、分页中切查询、类型切换和销毁。
2. **播放恢复与线路归属。** 单一线路控制；恢复任务按代际隔离；真实进度确认恢复；保留每线重试次数、线路顺序、URL 策略和 headers。用本地可控播放器/流验证。
3. **关注资料刷新/迁移与关系持久化。** 先整理底层写入所有权，再迁移资料页与直播间房间号纠正的全部消费者；保留历史字段、备注、时长、标签和重复调用行为；覆盖异常失败、活动观看会话及批量数据。

已证实零消费者的旧平台/去重实现分别做纯删除提交，不混入上述业务状态机修改。桌面文件迁移、后台队列策略等未选入的问题继续保留真实级别，不降级为 P2 或宣称已经解决。

## 实施与验收记录

### 1. 搜索请求、分页提交与刷新组件归属

提交：`d0277bc4c66ace35df7544af26e399dd6934ab0d`。

- 只保留 BasePageController 的 `_loadPage` 一条分页状态机。成功、失败、finally 和关闭都使用同一个查询代次判断提交权，删除重复入口 guard。
- 查询作为一个不可变 record 提交；旧 clear/关键词赋值/类型赋值入口整体迁移成 setQuery，不保留转发接口。所有站点一起失效，仍仅主动加载当前站点。
- 同一代次贯穿到搜索网格的 Key，旧原生刷新组件随旧查询卸载。重复提交同样关键词也能建立新归属；普通刷新/翻页不重建组件。全平台刷新策略保持。
- 删除无消费者的两个抖音 WebView 搜索文件，合并两套搜索网格配置。
- 8 个请求与真实 Widget 回归先在旧代码全部失败；独立复核后额外增加的 2 个真实滚动/排队刷新场景也先失败。修复后 10 项新用例加 44 项已有分页/首页/分类/刷新用例，共 54 项通过。

```text
# 修复前真实关键失败
Expected: ['old', 'new']
  Actual: MappedListIterable<_RoomRequest, String>:['old']
Expected: <1>
Actual: <7>
type 'LiveRoomItem' is not a subtype of type 'LiveAnchorItem' in type cast

# 补充滚动回归修复前：新查询第 2 页未发出
Expected: an object with length of <4>
  Actual: [
            Instance of '_RoomRequest',
            Instance of '_RoomRequest',
            Instance of '_RoomRequest'
          ]
   Which: has length of <3>

# 最终定向门禁
00:07 +54: All tests passed!
# test exit 0；dart analyze --format machine 无输出，exit 0
```

生产代码 +106 / −390，净减少 **284 行**；测试增加 386 行；全部文件合计净增加 102 行。没有通过压缩或删除测试伪造整体减行。Dart AST 决策点从 3,863 降到 3,856（−7），生产文件减少 2 个。`_loadPage` 为保护异步提交增加了必要检查，不能声称每一个方法复杂度都下降。

已发出的旧 HTTP 请求会自然完成，本轮确保它们无法污染数据、错误、loading 和刷新组件；不宣称底层网络已经取消。

### 2. 播放尝试、重试与退出资源释放

提交：`40ce5b548325d07a566aebd16804d77ca845ca7e`。

- 初次地址加载、手动选线和失败自动切线共用一个线路入口，只向播放器传入当前 `Media`。删除 Playlist 自动前进轨道、全量 Media 列表构造、`setPlayer` 转发入口和过时调用注释。
- 每次实际打开有独立代次；同一失败的 error/completed 合并处理，新线路不再加入旧线路的恢复任务。旧等待结束也不会清掉新线路的恢复状态。保留每线两次重试、第二次等待一秒及顺序切线。
- 只有当前 open 完成后、未进入失败恢复的前进 position 才重置预算。暂停/继续播放和 MediaKit 提前发出的 playing 不再代表恢复成功。
- 初次地址请求沿用既有代次，确保 runtime、native 配置和 open 异常仍能到达原有日志/提示。独立复核发现并修正了统一入口时可能误吞此类异常的问题。
- 退出时历史保存与 WebSocket stop 都会被尝试，等待二者结束后释放 Rust 去重资源；保存错误继续传出。删除重复取消同一弹幕计时器的语句。

```text
# 旧实现的 12 个行为场景：7 个失败、5 个通过
00:01 +5 -7: Some tests failed.

# 最终：15 个新增场景 + 13 个相关已有测试
00:06 +28: All tests passed!
Analyzing live_room_controller.dart, player_controller.dart, player_controls.dart, live_room_playback_recovery_test.dart...
No issues found!
# test exit 0；analyze exit 0
```

初次统一入口的 3 个异常归属场景也先取得真实失败，再修正。环境依赖、fixture 编译和 Toast 清理等待问题的失败日志另外保留，不把它们计作业务缺陷的 red 证据。

生产代码 +85 / −120，净减少 **35 行**；测试增加 696 行；全部文件净增加 661 行。相关文件 AST 决策点增加 1；恢复方法含闭包的子树复杂度保持 10。本切片按生产代码减少满足减法要求，不声称复杂度下降。每次选线从构造 N 个 Media 改为 1 个，构造数量从 O(N) 降为 O(1)，不据此宣称实际起播耗时或帧率提升。

MediaKit 的 position/error/completed 事件没有媒体身份字段。测试证明了已明确打开代次、排队和等待窗口的归属；对任意极晚到达、缺少身份信息的原生事件，不能宣称应用层能够完全区分来源。真实解码、系统恢复和各 Android 版本仍需实机验证。

### 3. 无消费者的旧实现物理下线

| 提交 | 删除范围 | 生产代码净变化 |
| --- | --- | ---: |
| `b6fd23f678bb72dedb559fb587bc587fba3073f9` | Core 的旧 common/douyin 三文件、Huya 重复工具文件 | −541 行 |
| `f640f3f02b933880c8152dbcfed5b848cfcd786c` | App 未被导入的 Dart/Isolate 弹幕去重实现 | −253 行 |

删除前检索整个仓库的 import、export、类名、路径和测试。旧 Douyin 目录只有内部引用；Huya 旧工具与保留的 huya_utils.dart 字节一致；Dart 去重实现没有消费者。活跃的平台实现及 Rust 去重 API 保持不变。不能由仓库扫描证明外部用户没有直接引用未公开的 src 路径。

删除 Core 文件后实际执行 168 项本地测试，包括原先默认跳过的 15.2 秒 Huya TTL 场景；9 项公网测试仍单独计数。删除 Dart 去重后，15 项播放/退出回归通过。Core analyze 无 error/warning，保留 16 项既有 info；删除死代码也删除了其中原有的 5 项 info。纯删除减少维护面，不据此声称运行性能提升。

### 4. 关注身份、标签、历史会话与增量同步

提交：`86a412902e028a8cf07108c148a087dab81bdbbf`。

这一纵向切片从资料页和直播间规范房间号纠正出发，沿全部消费者追到标签索引、活动观看会话、Hive、局域网/房间同步及 WebDAV 上传确认。仅修资料页会在下一次计时写入或同步时恢复旧身份，因此这些属于同一数据链，必须一起迁移。

- `FollowService.updateFollowInfo` 成为唯一资料刷新/身份迁移入口。保留备注、原关注时间、累计时长、同步增量、标签及四个运行状态字段；同 ID 刷新不借用取消关注。迁移时用当前锁内记录更新标签成员位置，源关注和源历史留下删除记录，目标累计值只计算一次。
- `HistoryService.commitHistory` 统一资料提交和上传确认的会话边界。先排空旧写入，再提交、重设当前观看基线；保留原播放器的会话 owner，让迁移后退出仍能正确停止。开始、停止、Timer 与提交按同一顺序串行，网络上传期间不持该锁。
- `History` 保持 typeId 2 和字段 0–7，新增字段 8 deleted；旧 Hive/JSON 缺少字段时按 false 读取。普通取关继续保留观看历史；身份迁出才写历史删除记录。显示读取过滤删除记录，三种同步读取携带删除记录。
- 关注字段编辑、取关与标签结构编辑各自只有一个服务写入入口；调用方不再重复改标签或用旧对象重新 addFollow。提交后从数据库发布列表，标签选择重新绑定当前对象；筛选不再反向写数据库。
- `IncrementalSyncResource` 直接替换原首次同步接口，不保留旧别名。准备阶段冻结独立副本，确认阶段基于 original、uploaded 和当前值合并：`新累计 = 已上传累计 + 当前累计 − 原快照累计`；只消费原快照中已经上传的增量，保留网络等待期间的迁移、新记录和元数据编辑。
- Follow 和 History 的整批准备共用一次会话边界，整批上传确认也共用一次边界，避免 Timer 夹在两个模型之间。双向同步记录本轮开始时间，使上传等待期间新建的身份在下一轮仍被识别为新记录。显式“恢复全部”保留精确恢复语义。
- 按累计 elapsed 的整数秒差计算 pending，避免每次 checkpoint 截断小数秒造成累计与增量漂移。标签筛选使用一次 ID 索引，将逐成员两次线性查找改为 O(N+M)；这属于算法计数，不是实机耗时测量。

重构前通过实际旧公开入口复现资料损坏：原备注变为空、watchDurationSec 100 变 0、pending 11 变 0，标签成员丢失，运行状态和历史字段被重建。另两条真实 Hive + SyncExecutor 上传门闩测试复现了源删除记录被旧快照恢复，以及观看增长到 103 秒后被确认写回 100 秒。测试夹具的导入/环境错误单独记录，不计作业务缺陷证据。

写入失败时尝试恢复所有相关记录并继续报告原始写入错误；这验证的是进程内异常补偿。Hive 三个 Box 之间未新增事务日志，不宣称突然断电/强杀期间具有跨 Box 原子性。

这一切片 20 个手写生产文件从 5,520 行降至 5,514 行（+1,032 / −1,038，净 −6）；生成的 Hive 适配器增加 3 行，计入后 21 个生产文件净减少 **3 行**。测试净增加 2,553 行，整个提交净增加 2,550 行。没有新增生产文件，没有把测试行数排除后又宣称“整个提交净减少”。

手写代码 AST 决策点从 523 增至 602，最大完整子树 CC 保持 21。新增的上传确认、迁移身份与补偿检查有实际分支成本；本切片满足的是生产代码净减少，不是整体 CC 下降。局部简化为：资料页 `_migrateTo` 从 61 行 / CC 7 降到 23 行 / CC 4；Follow 同步原 `merge` 37 行加私有合并 87 行，合成 47 行 / CC 13 的单入口；标签筛选从 23 行 / CC 4 降到 13 行 / CC 3。最终不保留旧接口、无消费者 DB 标签入口或纯搬运历史查询入口。

最后独立复核补回了标签重名时的错误反馈，并验证了成功提示不会误报。完整 App 分析 0 问题，完整回归 464 项通过；最后一处等价复制表达式精简后，再次分析该文件并执行 3 个同步测试文件共 7 项，全部通过。

### 5. 公网集成测试前提修正

提交：`e3d4494`，只修改 Core 测试文件，生产代码不变；测试净增加 28 行。

原测试唯一注册 Bilibili，却固定使用房间 1111，并让后面的测试依赖前面测试留下的变量。此次实测该房间未开播，原完整一轮为 6 通过、3 失败。测试改为共享惰性前置数据，从已有推荐中最多检查 5 个候选，只跳过明确离线的房间；HTTP、解析错误仍失败。原 9 个测试职责和 39 个有效断言保留，增加在播与弹幕参数两个断言。连接首次 ready 后完整观察 30 秒，期间关闭标记不会被重连清除，finally 始终停止连接。

中间草稿完整一轮是 8 通过、1 失败，另一次单项诊断通过；它们不被拼接成全绿。确定版最后只执行一次完整 Core 套件，开启两个原有环境开关，实际结果如下：

```text
RUN_LIVE_INTEGRATION_TESTS=true HUYA_RUN_SLOW_TESTS=1 dart test --concurrency=1 --reporter expanded
01:32 +177: All tests passed!
# exit 0；177 通过、0 失败、0 跳过
```

这一轮包含全部 9 项公网测试：4,321 ms 首次就绪，之后完整观察 30 秒，收到 3 条真实消息，ready=true、closed=false。Core analyze 退出 0、无 error/warning，16 项 info 均在未修改文件。公网服务的后续波动仍可能影响此类测试；此结果证明的是本轮真实执行，不能推出所有平台均已完成在线端到端验证。

### 最终门禁与统计

最终生产源码基准：`86a412902e028a8cf07108c148a087dab81bdbbf`；之后只有本报告的文档提交。所有代码提交作者及提交者均为 `Raving4934`。本轮不修改依赖锁文件、版本号和 CHANGELOG；没有推送远端。

#### 实际门禁结果

| 验证 | 实际结果 | 退出码与边界 |
| --- | --- | --- |
| App 完整静态检查 | No issues found | 0 |
| App 完整测试 | 464 通过，0 失败 | 0；基线 381，增加 83 项 |
| 最终同步表达式精简复核 | 3 个文件、7 项通过；单文件分析 0 问题 | 均为 0；未改变测试数量与业务行为 |
| Core 完整测试 | 177 通过，0 失败，0 跳过 | 0；同一轮包括 9 项公网与慢速 TTL |
| Core 静态检查 | 0 error、0 warning、16 info | 0；info 位于未修改文件 |
| Console 静态检查 / 测试 | 0 问题 / 1 项通过 | 均为 0；唯一测试无断言，不能当作有效功能覆盖 |
| Android ARM64 Debug 构建 | assembleDebug 成功，48.4 秒 | 0 |
| APK 包体检查 | ABI、ELF、debuggable、签名、追踪器扫描通过 | 0 |
| Git 差异检查 | git diff --check 无输出 | 0；暂存只包含指定代码/测试，报告单独提交 |

真实终端片段：

```text
# App 完整测试
00:38 +464: All tests passed!

# App 完整静态分析
No issues found! (ran in 4.4s)

# 最后一处复制表达式调整后的定向测试
00:01 +7: All tests passed!

# Core 全开关完整测试
01:32 +177: All tests passed!

# Android 构建
flutter build apk --debug --target-platform android-arm64 --split-per-abi --no-pub
INFO: Building rust_lib_simple_live_app for aarch64-linux-android
Running Gradle task 'assembleDebug'...                             48.4s
✓ Built build/app/outputs/flutter-apk/app-arm64-v8a-debug.apk
```

测试环境使用 Flutter 3.50.3 / Dart 3.14.3，Android 构建沿用当前工具链和依赖。验证包含 Flutter Widget 测试，本轮未运行模拟器或 Android 11/15/17 实机。公网在线验证实际覆盖 Bilibili，其他站点的协议/解析主要由本地 fixture 验证。

#### 四类业务验收

| 要求 | 已执行的实际验证 | 保留的边界 |
| --- | --- | --- |
| 标准主路径 | 全套 App/Core；搜索、分页、刷新、播放/礼物/退出等原有用例；确定版公网推荐→详情→清晰度→播放 URL→弹幕 | 没有验证每个设备的硬件解码与系统生命周期 |
| 批量与跨模块 | 24 条混合资料更新→标签→两种资源合并→重开 Hive；迁移后继续观看 3 秒、二次同步最终 103 秒；真实 Timer 在上传前后推进，二次同步最终 105 秒 | 未进行超大库压测，不能声称线上吞吐提升 |
| 鲁棒性与幂等 | 请求反序、旧错误迟到、重复刷新、重复迁移；5 个写点逐一故障注入；一个补偿失败仍尝试其余补偿并保留原错误；上传等待期间迁移/计时；历史排队写入、停止与 Timer 交错 | 进程内异常与队列中断得到验证，未证明硬断电时跨 Box 事务原子性 |
| 历史数据与配置 | 旧 8 字段 Hive 实际写入后换新 adapter 读取；旧 JSON 缺 deleted；nullable 字段、旧时长字符串和时间戳；Box 关闭重开；普通取消关注保留历史；现有设置 key/格式不变 | 桌面旧目录逐文件迁移仍有 R08，不能宣称所有历史迁移路径均已无损 |

#### 代码量与复杂度

AST 指标使用 analyzer 14.7.0，从 Git 提交中的文件内容计算。排除第三方、生成代码和测试；物理行包含注释及空行。CC 口径为 1 加 if、循环、catch、非 default case、条件表达式及 &&/||/??，闭包内分支计入完整子树，不只统计外层方法。

| 指标 | 重构前 931d30f | 重构后 86a4129 | 变化 |
| --- | ---: | ---: | ---: |
| 手写生产 Dart 文件 | 240 | 233 | −7；未新增生产文件 |
| 手写生产 Dart 物理行 | 50,243 | 49,124 | **−1,119** |
| 可调用声明，含闭包 | 3,345 | 3,291 | −54 |
| AST 决策点，去重计数 | 3,863 | 3,868 | **+5** |
| Dart 测试文件 | 84 | 91 | +7 |
| Dart 测试物理行 | 14,737 | 18,400 | +3,663 |

生成的 History 适配器净增加 3 行，其余生成代码与 Rust 源码没有改动。因此包括适配器的生产代码合计为 **+1,228 / −2,344，净减少 1,116 行**。决策点没有整体降低；没有用平均值、删除测试或忽略闭包把指标修饰为全面下降。

| 独立交付 | 生产代码净变化 | 验证与提交 |
| --- | ---: | --- |
| 搜索与分页归属 | −284 | 54 项定向通过；d0277bc |
| 播放恢复与资源释放 | −35 | 28 项定向通过；40ce5b5 |
| Core 无消费者旧工具 | −541 | 168 项本地通过；b6fd23f |
| 旧 Dart 弹幕去重 | −253 | 15 项生命周期回归通过；f640f3f |
| 关注/历史/同步链，含 adapter | −3 | 完整 App 464 项 + 最终定向 7 项；86a4129 |
| 公网测试前提 | 0 | 单次完整 Core 177 项；e3d4494 |
| **合计** | **−1,116** | 文档独立提交 |

可由源码推导的效率收益只有：每次选线构造 Media 数量 N→1；标签筛选从 O(MN) 到 O(M+N)；一次标签关系变更用一个非空 putAll 替代逐条 put；移除多次关系写入与单消费者转发层。没有进行起播耗时、帧率、内存峰值或大数据量吞吐基准，因此不提供虚构百分比。

#### ARM64 Debug 产物

- 文件：`Slive-1.8.20-86a4129-arm64-debug.apk`，145,449,712 字节（约 138.7 MiB）。
- 包名 `com.slotsun.slive`，版本 `1.8.20`，versionCode `12824`；沿用现有版本。
- 唯一 ABI 为 arm64-v8a，8 个 .so 均验证为 ELF64/AArch64；manifest debuggable=true；apksigner 验证通过。
- 与上次提供的 Debug 包签名相同；与原正式版签名不同。覆盖安装应使用同签名的 Debug 系列，不能据此保证覆盖原正式版。
- DEX 中 Measurement、Firebase Analytics、Crashlytics 三组原有特征均为 0，原生追踪器规则命中 0；这是所用静态规则的扫描结论，不等于证明所有网络请求均不存在跟踪行为。
- SHA-256：`c6672da4ff37ca595d34d78cbbd3d5a6540cb1c060bf629c534eed5f1a54ef66`。

## 未完成项与下一轮顺序

已完成 R01–R07、R10–R11、R19、R21–R23、R25–R26，共 15 项。R24 的测试前提已修，离线播放信息空值仍属后续项。以下问题保留原级别，没有为了交付把 P1 降成 P2。

| 优先级 | 编号 | 后续独立纵向切片 | 验收重点 |
| --- | --- | --- | --- |
| P1 | R08 | 桌面旧目录逐文件迁移与中断续迁 | 各文件复制/提交中断、目标已部分存在、历史/标签/设置完整保留 |
| P1 | R09 | 后台弹幕接收→原始队列→去重→展示 | 先明确后台保留语义，再统一队列边界；长时间后台与恢复时顺序和内存上界 |
| P2 | R12、R13 | 统一分页结果契约及抖音推荐语义 | hasMore 跨 adapter 到界面不丢失；验证端点分页或采样事实后再处理重复 |
| P2 | R14 | 抖音 ttwid 初始化在途复用 | 并发首次加载只发一次初始化，失败后可重新执行 |
| P2 | R15 | 隐藏站点的排序身份映射 | Twitch 在旧配置前/中/后位置时，用户移动的是正确站点 |
| P2 | R16 | 账号请求归属与注销 | 换账号/登出后旧响应不得提交资料或注销新账号 |
| P2 | R17 | Console 参数与清晰度选择 | 修 -h 分发、上界校验，并替换无断言的占位测试 |
| P2 | R18 | 仍有活跃消费者的刷新与 Material 兼容层 | 所有消费者迁移、移动/桌面手势与主题验证完成后才物理下线 |
| P2 | R20 | Rust 去重配置和频次语义 | 明确去重与频次先后关系，换房/改设置时更新生效，输出行为有回归夹具 |
| P2 | R24 | Bilibili 离线或空播放信息的错误出口 | quality/URL 调用在无 playurl 时有明确错误结果；不能靠换测试房间掩盖生产边界 |

本轮已完成选定的三条业务链、确认无消费者的清理及对应验收。其余问题按上表跟进：先推进两项 P1，再逐个建立清晰输入输出契约处理 P2。
