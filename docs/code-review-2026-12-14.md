# 全链路审查与纵向重构记录（2026-12-14）

## 交付状态与范围

本报告对应仓库 `Raving4934/dart_simple_live-master`。审查基线为 `931d30f1ed81405c60298337c14704287ce77af9`，第一轮结束点为 `2da19db75625f9e0a6f23802244ecdf91860348e`，本次最终代码提交为 `caa381b1eebb0e20a17e2f73f048a54102610840`。报告单独提交，不改变已验收的生产代码。

**原审查清单 R01–R26 已全部完成代码修复、消费者迁移和验收。** 用户要求先推送时，先将第一轮成果推送，再逐条实施剩余 11 项；独立业务链分别提交。提交作者、提交者均为 `Raving4934 <freemax.fun@gmail.com>`，没有写入其他仓库作者的提交身份。

最终同轮门禁：App **581 PASS**，Core **217 PASS、0 跳过**，Console **39 PASS**，Rust **10 PASS**；App 与 Console 分析无问题，Core 无 error／warning，保留 16 个原有命名／风格 info。Android ARM64 Debug 构建和 APK 包体验证通过。测试通过说明已执行场景没有发现回归，不能替代未执行的真机、硬断电或全部平台在线验证。

正常输入输出、用户数据、配置 key／格式、请求归属和资源释放是本轮行为契约。已证实的错误行为由回归用例纠正。没有更改版本号或 `CHANGELOG.md`，没有批量升级依赖；删除 EasyRefresh，移除应用对旧 Material 本地化的直接依赖，并把已经锁定的 Cupertino 组件声明为直接依赖。依赖库内部仍可能导入 SDK 旧 Material，但应用活跃 UI 路径只有一套 Material／Cupertino 类型。

审查覆盖启动与持久化、首页／分类／搜索／关注、平台解析、播放／切线／退出、聊天与礼物、账号、局域网／房间／WebDAV 同步、旧配置、路由与构建。使用全仓引用扫描、关键链人工追踪、真实测试、受控异常和实际公网请求；没有声称逐行审计所有第三方源码。

## 当前活跃链路拓扑

```mermaid
flowchart TD
    A[启动与服务注册] --> B[逐文件迁移与 Hive]
    A --> C[Material 根与原生路由]
    C --> D[首页 分类 搜索 关注]
    D --> E[请求归属与 LivePage]
    E --> F[平台适配器]
    F --> E
    D --> G[直播间控制器]
    G --> H[唯一播放恢复流程]
    H --> I[MediaKit]
    G --> J[弹幕接收与 Rust 过滤]
    J --> K[有界聊天快照与覆盖层]
    G --> L[观看会话与历史]
    L --> B
```

```mermaid
flowchart TD
    A[资料刷新与身份迁移] --> B[FollowService]
    C[局域网与房间合并] --> D[DBService 写入]
    B --> D
    D --> E[关注 标签 历史 Hive]
    E --> F[冻结上传快照]
    F --> G[WebDAV 网络等待]
    G --> H[确认已上传增量]
    H --> D
```

局域网“不覆盖”与 WebDAV“双向增量”具有不同业务语义，保留各自合并规则。Huya 注册 ACK 和通用 WebSocket 重连分别负责协议握手与连接管理，也没有为了减少文件而错误合并。

## 重构前量化评分：60 / 100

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


该 60 分始终表示重构前的审查量表，不随新增测试数量自动改写。本次交付用逐项关闭状态、同口径源码指标和实际门禁结果评价变化；没有把未经真机验证的部分折算为通过率或编造综合高分。

## 结构化审查清单及关闭结果

以下路径和行号固定指向基线 `931d30f`，已删除或迁移的文件也保留原始定位。P1 表示已证实影响数据、核心操作或持续运行的问题；P2 表示有边界条件的功能、效率或维护问题。没有发现已证实的 P0，这不等于证明 P0 不存在。

| 编号 | 基线模块与路径:行号 | 级别／类型 | 具体原因及改进要求 | 关闭提交 |
| --- | --- | --- | --- | --- |
| R01 | `simple_live_app/lib/app/controller/base_controller.dart:83`；`simple_live_app/lib/modules/search/search_controller.dart:72` | P1 / 逻辑缺陷 | 旧请求未结束时切换关键词或房间/主播类型，新刷新被 busy guard 丢弃；旧响应继续写列表、页码、错误和 loading。应在唯一分页提交点校验请求归属，查询整体重置。 | 已完成 `d0277bc` |
| R02 | `simple_live_app/lib/modules/search/douyin/douyin_search_controller.dart:1`、`simple_live_app/lib/modules/search/douyin/douyin_search_view.dart:1` | P2 / 双轨冗余 | 旧 WebView 搜索二文件 278 行，没有活跃路由、注册、测试或导入消费者。删除整套实现及注释分支，保留统一站点搜索。 | 已完成 `d0277bc` |
| R03 | `simple_live_app/lib/modules/search/search_list_view.dart:41` | P2 / 代码异味 | 两份 PageGridView 配置只在列数、间距和卡片类型上不同。统一组件，保留原布局参数与卡片。 | 已完成 `d0277bc` |
| R04 | `simple_live_app/lib/modules/live_room/live_room_controller.dart:927`、`:948`、`:997` | P1 / 双轨冗余、逻辑缺陷 | Native Playlist 自动前进与应用手动切线并存；`playing=true` 在真正网络成功前也会发出，却被用于清零失败次数。应只打开当前 Media，由唯一恢复流程控制线路，真实进度才确认恢复。 | 已完成 `40ce5b5` |
| R05 | `simple_live_app/lib/modules/live_room/live_room_controller.dart:61`、`:968` | P1 / 逻辑缺陷 | 旧线路恢复任务等待期间切到新线路，新线路错误加入旧 single-flight 后被吞；旧任务随后因 generation 失效退出。恢复任务必须属于当前播放代际。 | 已完成 `40ce5b5` |
| R06 | `simple_live_app/lib/modules/follow_user/follow_info_setting/follow_info_controller.dart:168`、`:190`、`:197` | P1 / 逻辑缺陷 | 同 ID 刷新先删加标签成员，再调用取消关注再次删除该成员；新建 FollowUser 未复制备注、同步增量、秒数等字段。刷新和迁移应共用一次明确的资料更新提交，避免借用取消关注链。 | 已完成 `86a4129` |
| R07 | `simple_live_app/lib/modules/follow_user/follow_user_controller.dart:162`；`simple_live_app/lib/modules/follow_user/follow_app_setting/follow_app_settings_controller.dart:188`；`simple_live_app/lib/services/follow_service.dart:275` | P2 / 双轨冗余 | 单项/批量取消关注在 controller 和 service 两次维护相同标签关系。关系写入权应归入服务，调用方只提交意图。 | 已完成 `86a4129` |
| R08 | `simple_live_app/lib/services/migration_service.dart:30`、`:43` | P1 / 逻辑缺陷 | 仅凭目标 followuser.hive 存在就跳过全部旧数据迁移；逐文件 copy→delete 期间中断后，后续历史/标签/设置不会再迁移。还缺少明确的目标目录创建。应按文件提交和续迁，保留历史文件名输入。 | 已完成 `8b146d0` |
| R09 | `simple_live_app/lib/modules/live_room/live_room_controller.dart:238`、`:418`、`:1538` | P1 / 性能瓶颈 | 开启去重且聊天条数超过 50 后，后台仍向原始队列追加，但处理定时器暂停。已有 400/100 条聊天缓冲位于过滤之后，不能限制原始队列。直接加 cap 会改变“去重后保留最近记录”的语义，需先确定后台保留策略。 | 已完成 `522aaa3` |
| R10 | `simple_live_app/lib/modules/live_room/danmu/danmaku_mask.dart:1` | P2 / 双轨冗余 | 253 行 Dart/Isolate 去重实现没有任何 import/export/调用；当前执行链使用生成的 Rust DanmakuMask。可独立删除旧实现，不能修改 Rust 去重语义来凑减行。 | 已完成 `f640f3f` |
| R11 | `simple_live_core/lib/src/common/douyin/abogus.dart:1`、`simple_live_core/lib/src/common/douyin/douyin_utils.dart:1`、`simple_live_core/lib/src/common/douyin/douyinRequestParams.dart:1` | P2 / 双轨冗余 | 整个 534 行目录只有内部引用，没有外部导入或导出。活跃实现位于 platforms/douyin；该死目录不是旧 WebView 搜索的实际下游，应单独删除提交。 | 已完成 `b6fd23f` |
| R12 | `simple_live_app/lib/modules/home/home_list_controller.dart:20`；`simple_live_app/lib/modules/category/detail/category_detail_controller.dart:14`；`simple_live_app/lib/modules/search/search_list_controller.dart:24` | P2 / 性能瓶颈 | 丢弃 core 返回的 hasMore，基类把非空页当成还能继续。最后一页非空会多请求至少一页；需要跨全部 adapter 统一分页结果契约。 | 已完成 `b249504` |
| R13 | `simple_live_core/lib/src/platforms/douyin/douyin_site.dart:189` | P2 / 逻辑缺陷 | 推荐请求不使用传入 page；第 1/2 页请求参数相同。服务端响应稳定时重复追加，是否随机推荐尚未实测。应先核实端点是分页还是采样接口，不能猜 cursor。 | 已完成 `b249504` |
| R14 | `simple_live_core/lib/src/platforms/douyin/douyin_site.dart:32`；`simple_live_app/lib/services/follow_service.dart:488` | P2 / 性能瓶颈 | 缺少 ttwid 时多个关注详情请求并发触发相同 HEAD 初始化。默认并发 4 时可有 4 个初始化请求；可以统一为一个在途任务，失败可重试。这里是源码推导，非线上性能实测。 | 已完成 `456055c` |
| R15 | `simple_live_app/lib/modules/settings/indexed_settings/indexed_settings_page.dart:62`；`simple_live_app/lib/modules/settings/indexed_settings/indexed_settings_controller.dart:14` | P2 / 逻辑缺陷 | 展示列表隐藏 Twitch，重排却按显示索引改完整列表；旧配置把隐藏项放前/中间时会移动错误站点。需以站点身份映射排序，而非混用两个索引空间。 | 已完成 `1448a96` |
| R16 | `simple_live_app/lib/services/bilibili_account_service.dart:39`；`simple_live_app/lib/services/platform_service.dart:50` | P2 / 逻辑缺陷 | 账号资料请求缺少 cookie/代际归属；换账号或登出后旧响应仍可能提交昵称、UID 或登出新账号。应以当前凭据快照界定提交权，补异步完成顺序测试。 | 已完成 `456055c` |
| R17 | `simple_live_console/bin/simple_live_console.dart:13`、`:63`；`simple_live_console/test/all_live_console_test.dart:1` | P2 / 逻辑缺陷、测试缺口 | `-h` 先被少参数分支拒绝；清晰度输入只验证大于零而未验证上界；唯一测试无断言。应统一命令分发并测试参数/选择/错误出口。 | 已完成 `3e1961c` |
| R18 | `simple_live_app/lib/widgets/page_grid_view.dart:227`；`simple_live_app/lib/app/theme/legacy_material.dart:1` | P2 / 结构债务 | EasyRefresh/原生刷新仍有不同平台的活跃消费者；旧 Flutter Material 与新插件类型也因 Get 4.x 仍有实际依赖。它们不是无消费者死代码。统一须覆盖所有消费者、平台手势和主题类型，不能先删入口再遗留悬空调用。 | 已完成 `0bef900 / caa381b` |
| R19 | `simple_live_app/lib/modules/live_room/live_room_controller.dart:1601`；`simple_live_app/lib/services/history_service.dart:178` | P1 / 逻辑缺陷 | 退出清理先 await 历史保存；写入重试仍失败时抛出，后面的 WebSocket stop 与 Rust dispose 被跳过。需要一条保证各资源均尝试释放、同时报告历史错误的清理链。 | 已完成 `40ce5b5` |
| R20 | `simple_live_app/lib/modules/live_room/live_room_controller.dart:225`、`:1511`；`simple_live_app/rust/src/api/danmaku_mask.rs:172` | P2 / 逻辑缺陷 | 去重实例只创建一次，设置变化及换房 reset 不重新应用配置；频次判断在已出现 hash 被拒绝之后执行，需先明确去重/频次配置语义再统一，而非直接改过滤结果。 | 已完成 `522aaa3` |
| R21 | `simple_live_core/lib/src/platforms/huya/utils.dart:1` | P2 / 双轨冗余 | 与被实际导入的 huya_utils.dart 逐字节相同，旧文件没有导入/导出消费者。可独立删除 7 行。 | 已完成 `b6fd23f` |
| R22 | `simple_live_app/lib/modules/live_room/live_room_controller.dart:634`、`:637` | P1 / 双轨冗余、逻辑缺陷 | 抖音详情返回规范房间号后，另一条迁移链直接 deleteFollow→新建 FollowUser，且不等待写入；同样丢备注、时长、标签关系和历史。应与资料页身份迁移共用唯一服务入口，并处理活动历史会话和已排队写入，防止随后写回旧身份。 | 已完成 `86a4129` |
| R23 | `simple_live_app/lib/models/db/follow_user_sync_time.dart:4`；`simple_live_app/lib/modules/sync/remote_sync/webdav/resources/follow_sync_resource.dart:226`；`simple_live_app/lib/modules/sync/remote_sync/webdav/resources/history_sync_resource.dart:80` | P1 / 逻辑缺陷 | 身份迁移保留原 addTime 时，下次双向同步可能把新目标视为旧本地残留而移除，或由目标的旧墓碑覆盖。迁入已同步累计量还必须转成目标身份的待同步增量；只相加两份 pending 会丢失时长。旧 History 物理删除也不能阻止远端重新带回，需要与普通取消关注区别的持久删除语义。 | 已完成 `86a4129` |
| R24 | `simple_live_core/test/simple_live_core_test.dart:95`、`:148`；`simple_live_core/lib/src/platforms/bilibili/bilibili_site.dart:179` | P2 / 测试缺口、逻辑缺陷 | 公网测试固定请求房间 1111，并假定开播且 30 秒内必有聊天。实际测试时该房间 status=false；播放信息为空时 quality 解引用 null，后续 URL 测试连锁失败，弹幕握手成功但消息数为 0。需要有效的在播夹具与可靠清理；不能把这三次失败抹成通过。 | 已完成 `e3d4494 / 2f03ba3` |
| R25 | `simple_live_app/lib/modules/sync/remote_sync/webdav/executor/sync_executor.dart:109`、`:131`、`:144`、`:150`；`simple_live_app/lib/services/history_service.dart:151` | P1 / 逻辑缺陷 | 上传前读取的关注/历史快照在网络等待后精确回写，会撤销期间完成的迁移、删除新目标和恢复源记录；上传确认后的活动计时快照还会写回已消费的 pending。需要冻结本轮快照，在确认时只扣已上传增量，并使准备与确认分别使用同一观看会话边界，网络等待不持锁。 | 已完成 `86a4129` |
| R26 | `simple_live_app/lib/services/history_service.dart:140`、`:151` | P2 / 逻辑缺陷 | 每次用 delta.inSeconds 单独截断，小数秒会随多次 checkpoint 丢失，累计时长与待同步增量可能不一致。应按累计 elapsed 的整数秒差计算增量；重设计时基线也必须采用同一秒精度。 | 已完成 `86a4129` |

## 纵向实施与关键决策

第一轮优先处理搜索归属、播放恢复、关注／历史／同步一致性；本轮先处理剩余两项 P1（迁移和后台弹幕），再完成统一分页、账号会话、排序、Console、空播放结果和 UI 迁移。每条链先确定输入输出与故障夹具，再全仓平移消费者、删除旧入口、验证并提交。

### 1. 搜索、播放、关注与同步（第一轮保留成果）

搜索请求拥有自己的代次，切换关键词／类型时旧成功和旧错误不能提交列表、页码或 loading。原来没有消费者的 WebView 搜索、Dart 去重、旧抖音工具和重复 Huya 工具已物理删除。

播放只打开当前 Media，由一条恢复流程切换线路；不再把 `playing=true` 当作解码或网络恢复成功。恢复任务属于当前播放代次，退出时历史写入出错也会继续尝试关闭连接和释放 Rust 对象。构造的 Media 数量从线路数 N 降为 1，但没有据此宣称起播时间提升某个百分比。

资料刷新和直播间规范房号纠正共用 FollowService 入口，保留备注、标签、时长与待同步增量。同步准备冻结本轮快照，网络等待不持写锁；确认时只消费本轮上传的增量，不精确覆盖期间的新状态。真实 Hive 与网络门闩覆盖迁移、删除、计时交错和二次同步，旧八字段 History 及缺少 deleted 的 JSON 均实际读取。进程内异常补偿已经测试，跨 Box 硬断电事务原子性仍不作承诺。

### 2. 桌面历史文件迁移 R08

删除“目标 followuser.hive 存在就跳过全部文件”的总开关，逐文件判断和提交。启动在 Hive 打开前完成迁移；创建目标目录，复制到同目录临时文件，rename 提交成功后才删除源。已有目标优先、同目录、旧 history 拼写、陈旧临时文件及重复执行均有明确行为。失败进入已有启动错误界面，避免打开空库掩盖迁移失败。

旧实现红测有 26 个真实失败；修复后 **28 项真实目录／Hive 用例通过**，覆盖复制、提交和删除源失败后的重试。生产 105→100 行，方法完整子树 CC 9→8。

### 3. 分页契约与推荐采样 R12／R13

统一为 `LivePage<T>(items, hasMore)`，从 Core 全部适配器传到 BasePageController 的六个消费者。旧分页结果模型、未使用的总量／最大页数／页大小字段全部移除，仓内没有旧调用。非空最后一页也会停止续页；刷新可重新请求，失败保留既有数据。

抖音推荐端点是重复采样，公开客户端的 fetchMore 不传 page／cursor。实际两次取回各 20 个房间、交集 16、两次 has_more=true。保留继续采样和服务端 has_more，由当前首页列表按 room ID 去掉批内／跨批重复；刷新重置集合，重复整批经空页规则停止。没有猜测不存在的 cursor，也没有把第一次采样误当成全部推荐。

### 4. 弹幕接收、Rust 过滤、后台与恢复 R09／R20

原始输入在 500ms 或达到 256 条时执行过滤，256 是触发批次的阈值，不是丢弃原始消息的上限。后台继续过滤，只暂停 UI 发布。聊天可见记录与上拉延迟分别限制为 400／100；前台等待发布时保留 first400 与 tail400，以保留发布时用户是否正在阅读旧消息的两种策略，恢复时一次发布快照且不补播动画。

设置变化先处理旧配置输入，再重建过滤实例；换房更新实例，同房刷新保留过滤历史。Rust 按时间桶维护频次，重复过滤与频次限制统一生效；大时间间隔按桶清理，不逐秒遍历。移除无消费者的旧 allow/reset／异步管线入口，绑定由 flutter_rust_bridge_codegen **2.13.0** 正式生成，生成后 override 标注由 `dart fix` 完成，没有手改 ABI。

代码生成先遇到自动审批拒绝的元数据地址访问，随后改在无网络命名空间内使用本地缓存完成生成，没有放宽权限。真实 Rust 动态库经 FRB 参与 Flutter 回归。早期联合测试的双通知失败修正为一次快照发布；最终完整 App 581 项已包含该回归。

Linux x64、Dart JIT、Rust release 的真实 FFI 测量，每组 1,000 批×256 条：

| 输入 | 归一化 | p50 | p95 | p99 | 最大单批 |
| --- | --- | ---: | ---: | ---: | ---: |
| 唯一消息 | 关 | 81µs | 176µs | 387µs | 2,842µs |
| 重复消息 | 关 | 52µs | 135µs | 199µs | 435µs |
| 唯一消息 | 开 | 157µs | 290µs | 576µs | **21,020µs** |
| 重复消息 | 开 | 196µs | 284µs | 476µs | 3,096µs |

保留 21ms 尾部样本；这些宿主机测量不是 Android 帧率、耗电或旧版对比加速数据。可重跑工具为 `simple_live_app/tool/benchmark_danmaku_mask.dart`。

### 5. 账号、登录和 Core 请求归属 R14／R16

手动输入、二维码、WebView 和 WebDAV 的 Cookie 写入统一进入当前账号服务；Core 头部不再允许外部直接修改。资料请求、二维码生成／轮询及 WebView Cookie 回调均校验会话代次，旧 A 响应不能覆盖 B，A→B→A 和同值 Cookie 重设也不能误认旧会话。注销或关页后的旧成功、旧错误和旧确认框不得恢复账号或注销新账号。

同一 Cookie 代次缺 ttwid 时共享一个在途 HEAD；并发四个详情请求只初始化一次，失败可重试，旧 HEAD 不能污染新凭据或清除新任务。没有消费者的独立 DouyinAccountService 已删除。真实登录正向链、资料反序返回、注销、换号、头部初始化和 Hive 持久化均已进入完整回归。

### 6. 隐藏站点排序 R15

页面和 controller 共用 `Sites.supportSites`。先重排可见站点身份，再写回完整设置中原有可见槽位，隐藏 Twitch 留在旧位置。主页排序从副本一次提交；没有再次调整新版 onReorderItem 已经处理过的目标索引。旧实现 17 项中有 9 项真实错序，修复后全部 17 项通过，包含连续移动、原地移动、前中后隐藏项及 Hive 重开；配置格式不变。

### 7. Console 和 Bilibili 空播放 R17／R24

Console 在原 bin 内保留一个 awaitable 分发入口，-i／-d 共用解析、详情和输出；删除 printInfo／printDanmaku／printHelp 和无类型 List 契约。帮助先于参数检查，清晰度先验证 1..N 再索引；EOF、空播放数据和初始异步失败有明确退出码。有效查询输出和弹幕持续监听保留。仓内 **39 项**，额外真实 main 夹具 **5 项**，独立进程退出码 0／64／1 均通过；启动后的 onClose／重连仍是原有文本通知，不改成主动终止连接。

Bilibili 的清晰度与 URL 共用一条播放信息解析。成功但为空的 stream／codec 返回空结果，由已有 UI 错误出口处理；API 错误与传输错误继续保留，正常请求参数、质量顺序、URL 顺序和 headers 有对照。旧实现 24 个用例中 14 个失败，修复后 Bili 55 项通过；最终完整 Core 217 项还重新执行了 9 项公网测试，实际获得 4 个清晰度、4 条 URL 和 8 条聊天消息。

### 8. 刷新、Material、弹窗与原生路由 R18

刷新全平台统一到既有原生链，所有消费者已迁移，删除 EasyRefresh 依赖与旧 PageListView。UI 根改用 `material_ui` 的 MaterialApp，应用与 SmartDialog 共用主题、本地化和 Material 祖先，删除 legacy_material、legacy_cupertino、plugin_material_theme 三个文件；旧空 SyncPage 及其无消费者路由常量同时下线。

命名路由通过 `onGenerateRoute` 捕获各自参数，以原生 MaterialPageRoute 和公开 PageRouteReportMixin 保留 Get 依赖生命周期。Get 继续负责既有服务、响应式状态和命名导航快捷调用。直播间不截图、不委托动画、不带动上下层纹理；绑定只执行一次，pop 后释放，重开重新创建。

迁移的 14 个 dialog／2 个 bottomSheet 显式保留旧 black54 遮罩、原有正反向时长及曲线，DebugLog sheet 保留透明背景；没有另加适配函数。主题测试验证动态颜色角色、自定义字体、中文本地化、真实 SmartDialog 滑块及弹窗打开期间切换主题。路由测试覆盖参数／返回值、真实 Get 导航、绑定／释放、首帧移动、上下层静止、iOS 取消／完成／禁动画返回及 PopScope。

**准确保留的差异：** iOS／macOS 直播页采用公开 Cupertino 的原生位置曲线与 350ms 手势松手收尾，旧 Get 实现是自定义 cubic 与可变收尾；程序触发的进入／退出仍为 180ms，Android／桌面原有 cubic 保留。Get 专用 GOING／CLOSE 路由提示文本不再产生，依赖和业务日志仍保留。因此没有宣称像素、手感或诊断文本完全一致。GPU／Texture 与手势手感尚需实际设备验证。

## 最终多维验收

| 验证 | 实际结果 | 命令／说明 |
| --- | --- | --- |
| App 全量分析 | 0 问题，exit 0 | `dart analyze` |
| App 完整测试 | **581 PASS，0 FAIL** | `flutter test --no-pub --concurrency=1 --reporter expanded` |
| Core 完整测试 | **217 PASS，0 FAIL，0 SKIP** | `RUN_LIVE_INTEGRATION_TESTS=true HUYA_RUN_SLOW_TESTS=1 dart test --reporter expanded` |
| Core 分析 | 0 error、0 warning、16 原有 info，exit 0 | 未用忽略规则隐藏信息；主要为协议模型变量命名／既有风格 |
| Console 分析／完整测试 | 0 问题／**39 PASS** | `dart analyze`、`dart test --reporter expanded` |
| Rust 完整测试 | **10 PASS，0 FAIL，0 ignored** | `cargo test --offline` |
| Android ARM64 Debug | **构建成功，exit 0** | `flutter build apk --debug --target-platform android-arm64 --split-per-abi --no-pub` |
| 包体与签名 | **通过** | 唯一 ARM64、8 个 ELF64/AArch64 .so、debuggable、apksigner 与三追踪器规则扫描 |
| 引用及差异检查 | **通过** | 旧入口仓内消费者为 0；`git diff --check`；提交范围和身份核对 |

真实终端片段：

```text
Analyzing simple_live_app...
No issues found!
02:15 +581: All tests passed!

danmaku ready=true closed=false messages=8 types={LiveMessageType.chat: 8}
01:26 +217: All tests passed!

00:00 +39: All tests passed!
test result: ok. 10 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out

INFO: Building rust_lib_simple_live_app for aarch64-linux-android
Running Gradle task 'assembleDebug'...                            159.3s
✓ Built build/app/outputs/flutter-apk/app-arm64-v8a-debug.apk
```

| 用户要求 | 实际覆盖 | 验证边界 |
| --- | --- | --- |
| 标准主路径 | 完整 App／Core／Console／Rust；真实 Bilibili 推荐→详情→清晰度→URL→弹幕；完整二维码和 Web 登录成功链 | 没有覆盖所有平台、设备的真实解码和在线接口组合 |
| 批量与跨模块 | 24 条混合资料更新→标签→两种资源合并→重开 Hive；两轮同步期间持续计时；四路共享 HEAD；多批去重／分页／后台恢复 | 没有用线上吞吐或所有设备性能作推断 |
| 鲁棒性与幂等 | 反序请求、旧错误、重复迁移／刷新、文件复制／提交／删除故障、五个写点注入、补偿失败、上传等待时迁移／计时、二维码／Web 迟到回调 | 受控异常测试不等同于跨 Box 硬断电事务保证 |
| 历史数据与配置 | 旧八字段 Hive、缺 deleted 的 JSON、nullable 字段、旧时长和时间戳、目录部分迁移、隐藏站点旧排序、关闭重开 | 保留既有 key／格式，不要求清除用户数据；硬件故障和损坏文件不冒充已验证 |

早期真实失败及其修复经过保留在验收证据中：旧迁移 26 失败、旧排序 9 失败、旧 Console 3 失败、Bili 空播放 14 失败，以及联合弹幕测试一次双通知失败。Material 测试还修正了两处测试 API 参数和 ValueKey 泛型夹具错误，没有删除对应断言。最终通过数来自完整重新执行，未把不同轮次的局部结果拼成一次全绿。

## 同口径代码量与复杂度

统计固定 Git blob；手写 Dart 范围为三个自有 package 的 lib／bin，Rust 为 rust/src；排除第三方／Cargokit，生成绑定、测试及 tool 分开。物理行包含空白与注释。Dart 测试主表只统计 test/，另外 1 个 integration_test、1 个 test_driver 共 16 行未变，且不把它们计为已执行设备集成测试。

| 分类 | 基线 931d30f | 第一轮 2da19db | 最终 caa381b | 相比基线 |
| --- | ---: | ---: | ---: | ---: |
| 手写生产 Dart 文件 | 240 | 233 | 226 | -14 |
| 手写生产 Dart 行 | 50,243 | 49,124 | 48,637 | -1,606 |
| 手写生产 Rust 行（4 个文件） | 202 | 202 | 94 | -108 |
| 生成 Dart 行 | 10,771 | 10,774 | 10,662 | -109 |
| 生成 Rust 行 | 605 | 605 | 532 | -73 |
| Dart 测试文件，仅 test/ | 84 | 91 | 100 | +16 |
| Dart 测试行，仅 test/ | 14,737 | 18,400 | 22,357 | +7,620 |
| Rust 测试行 | 0 | 0 | 105 | +105 |
| 独立 tool 行 | 0 | 0 | 73 | +73 |

手写业务源码合计 **50,445→48,731 行，净减少 1,714 行**；其中本轮在第一轮成果之上继续净减少 **595 行**。生成代码合计 11,376→11,194 行，净减少 182 行；包含生成代码的运行时源码合计净减少 **1,896 行**。

测试另净增加 **7,725 行**，独立 benchmark tool 增加 73 行；所以把测试／工具也计入时，全部上述源码实际净增加 **5,902 行**。这部分是有效回归覆盖的补充，不能把整个仓库描述为所有文件都变少。

Dart AST 使用 analyzer 14.7.0，CC 为 1 加 if、循环、catch、非 default 分支、三元表达式和 &&／||／??；闭包单独记录，完整子树包含其后代，去重统计不重复相加。声明与决策点不是覆盖率或性能分数。

| 指标 | 基线 | 最终 | 变化 |
| --- | ---: | ---: | ---: |
| Dart 可调用声明（含闭包） | 3,345 | 3,272 | −73 |
| Dart AST 决策点，去重 | 3,863 | 3,923 | **+60** |
| `_processDanmakuBuffer` 完整子树 CC | 12 | 5 | −7 |
| `MigrationService.migrateData` 完整子树 CC | 9 | 8 | −1 |
| 直播间生命周期回调完整子树 CC | 5 | 4 | −1 |
| 排序 updateSiteSort CC | 1 | 2 | +1；新增身份槽位回写循环 |

**整体决策点没有下降。** 新增了必要的会话归属、错误出口和显式路由分发；只对有实测 AST 证据的方法声称复杂度下降。每个重构链以生产净减行或局部复杂度下降交付，没有通过删除测试、压缩排版或忽略闭包美化指标。

| 本轮独立业务提交 | 覆盖项 | 手写生产净变化 |
| --- | --- | ---: |
| `8b146d0` 文件迁移 | R08 | −5 |
| `b249504` 分页／采样 | R12、R13 | −46 |
| `0bef900` 原生刷新 | R18 刷新部分 | −169 |
| `522aaa3` 弹幕接收与过滤 | R09、R20 | −97（Dart +11、Rust −108） |
| `456055c` 账号会话 | R14、R16 | −3 |
| `2f03ba3` Bili 播放元数据 | R24 | −14 |
| `3e1961c` Console | R17 | −14 |
| `1448a96` 排序 | R15 | −5 |
| `caa381b` Material／路由 | R18 UI 部分 | −242 |

生成绑定调整 `522aaa3` 净 −186、工具生成的 override 标注 `468ac52` +1 单列，不当作手写业务收益。第一轮业务提交为 `d0277bc`、`40ce5b5`、`b6fd23f`、`f640f3f`、`86a4129`；公网夹具提交为 `e3d4494`。完整原始第一轮报告可从 `2da19db` 的同路径读取。

可证明的效率变化包括单次选线 Media 数量 N→1、标签筛选 O(MN)→O(M+N)、同代次并发四个详情请求的初始化 HEAD 4→1、非空末页不再额外续页，以及原始弹幕不再随后台时长无限堆积。这些是算法／请求计数／队列结构证据，没有声称未知的起播、帧率、耗电或整体加速百分比。

## ARM64 Debug 产物

- 文件：`Slive-1.8.20-caa381b-arm64-debug.apk`；**96,707,762 字节**。
- 代码：`caa381b1eebb0e20a17e2f73f048a54102610840`；包名 `com.slotsun.slive`；版本 `1.8.20`，versionCode `12824`。
- 唯一 ABI `arm64-v8a`，8 个原生库均为 ELF64／AArch64；manifest debuggable=true，APK 签名验证通过。
- 8 个库的 LOAD 对齐、RELRO 布局和 `zipalign -c -P 16 4` 均通过 16KB 静态检查；没有将其写成已在 16KB 页面设备上运行。
- 与之前交付的 Debug 包签名一致；原正式版签名不同，不能据此保证直接覆盖正式版安装。
- Measurement、Firebase Analytics、Crashlytics 三组 DEX 特征均为 0；原生追踪器规则命中为 0。这是已使用静态规则的检查结果，不外推为所有网络请求都不存在追踪。
- SHA-256：`7740b37c682fdd681bba7683cc5e950c43ff4ae60a5be710985a8ed258430024`。

## 后续 P2 验证任务与明确边界

原 R01–R26 清单中没有遗留未处理的 P2 功能／结构项。以下是继续维护时的验证任务，不作为此次已通过的测试计数：

1. 在 Android 11／15／17 实机验证冷启动、硬件解码、切线、长时间后台、禁用系统动画、PiP／全屏和返回。此次执行了 Widget 测试与 Android 构建，未操作模拟器或实际手机。
2. 在 iOS／macOS 和桌面构建环境验证原生手势、视频纹理转场、窗口行为及不同系统字体；iOS 动画时序差异已在上文明确记录。
3. 以真实设备测量弹幕过滤的尾部耗时、长期内存与能耗；Linux FFI 单批 21ms 尾部值需要保留观察，不转换成手机性能结论。
4. 持续验证各平台在线响应变化；本次公网完整链路覆盖 Bilibili，抖音推荐另有实际采样，其他平台主要由协议／解析夹具覆盖。
5. 若业务需要承诺跨 Box 硬断电原子性，应单独设计持久事务／恢复日志并测试。目前只声称已经覆盖的进程内失败补偿和逐文件可重入提交，不增加未被需求证明必要的通用事务框架。

仓内零引用扫描可以证明本仓没有悬空调用，不能证明未知外部消费者没有直接导入未公开 src 文件。所有上述验证范围均独立于本次已关闭的明确缺陷。
