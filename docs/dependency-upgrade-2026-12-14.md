# 依赖与追踪器兼容升级记录

核对日期为 2026-12-14。基线为 `main` 的 `2a70e2d29e5a32ca90d3813e45e3b119aa788f97`（v1.8.20）；完成前再次 fetch，远端仍为此提交。本次未修改应用版本号，未推送或触发远端构建。

## 结果

升级了 39 项已有的 hosted 直接依赖（含开发依赖），新增 `material_ui` 作为新插件主题适配依赖。同步更新核心库、命令行工具、Tars 包的依赖锁文件与 FVM 配置。三个 Firebase 直接依赖以及对应初始化、统计、崩溃上报和 CI 注入配置均已删除。

应用完整静态分析无诊断，381 项 Flutter 测试全部通过。核心库 167 项测试和命令行 1 项测试通过；核心库另外 10 项公网集成测试按原配置跳过。Android ARM64 Profile 分包完成构建，固定追踪器规则命中从 3 个签名降为 0。

## 工具链

| 项目 | 原配置 | 更新配置 |
|---|---|---|
| Flutter | 3.41.9 | 3.50.3 stable |
| Dart | 原 Flutter SDK 随附版本 | 3.14.3；项目约束 >=3.14.0 <4.0.0 |
| Android Gradle Plugin | 8.11.1 | 9.5.3 |
| Gradle | 8.14 | 9.9.4，锁定分发包 SHA-256 |
| Kotlin | 独立 KGP 2.2.20 | AGP 内置 Kotlin |
| Android compileSdk | Flutter 默认 36 | 37，满足新版权限插件要求 |
| Android minSdk / targetSdk | 24 / 36 | 24 / 36 |
| JDK / NDK | 17 / 28.2.13676358 | 17 / 28.2.13676358 |
| macOS 部署目标 | 10.15 | 13.0 |
| iOS 部署声明 | Xcode/Framework 13.0，Podfile 15.0 | 统一 15.0 |
| Windows CMake 最低声明 | 3.14 | 3.15 |
| Flutter Rust Bridge | 2.11.1 | Dart、Rust、代码生成器统一 2.13.0 |

继续使用 `android.newDsl=false`，与 Flutter 3.50 的默认兼容路径一致；开启 `android.builtInKotlin=true` 供新版插件使用。原生库解压配置从清单迁到 `packaging.jniLibs.useLegacyPackaging`，满足 AGP 9 的打包要求。原有正式发布签名校验保留。

## 应用直接依赖的实际锁定版本

下表读取基线与新 `pubspec.lock`，因此与原 `pubspec.yaml` 下限可能不同。

| 组件 | 原锁定版本 | 新锁定版本 |
|---|---|---|
| `cupertino_icons` | 1.0.8 | 2.0.0 |
| `remixicon` | 4.9.1 | 4.9.3 |
| `archive` | 4.0.9 | 4.7.1 |
| `dio` | 5.9.0 | 5.11.1 |
| `hive_ce` | 2.19.3 | 2.25.0 |
| `hive_ce_flutter` | 2.3.4 | 2.6.2 |
| `logger` | 2.7.0 | 2.8.0 |
| `intl` | 0.20.2 | 0.20.3 |
| `dynamic_color` | 1.8.1 | 2.1.0 |
| `material_ui` | 新增 | 1.13.0 |
| `synchronized` | 3.4.0 | 3.6.1+3 |
| `pool` | 1.5.2 | 1.5.3 |
| `flutter_rust_bridge` | 2.11.1 | 2.13.0 |
| `extended_image` | 10.0.1 | 10.1.0 |
| `flutter_smart_dialog` | 5.1.0 | 5.3.2 |
| `lottie` | 3.3.2 | 3.8.2 |
| `canvas_danmaku` | 0.3.1 | 0.3.4 |
| `package_info_plus` | 8.3.1 | 10.2.2 |
| `device_info_plus` | 12.3.0 | 13.3.0 |
| `url_launcher` | 6.3.2 | 6.3.3 |
| `share_plus` | 12.0.1 | 13.3.1 |
| `path_provider` | 2.1.5 | 2.1.6 |
| `cross_file` | 0.3.5+2 | 0.3.5+5 |
| `permission_handler_apple` | 9.4.7 | 9.7.0 |
| `permission_handler_android` | 13.0.1 | 14.2.1 |
| `permission_handler_platform_interface` | 4.3.0 | 4.5.0 |
| `flutter_image_gallery_saver` | 1.1.3 | 2.1.0 |
| `screen_brightness` | 2.1.7 | 2.1.12 |
| `auto_orientation_v2` | 2.3.7 | 2.4.7 |
| `wakelock_plus` | 1.3.3 | 1.8.2 |
| `file_picker` | 10.3.8 | 13.6.3 |
| `window_manager` | 0.5.1 | 0.7.2 |
| `connectivity_plus` | 7.0.0 | 7.3.2 |
| `qr_code_scanner_plus` | 2.0.14 | 2.5.0 |
| `shelf` | 1.4.2 | 1.4.3 |
| `shelf_router` | 1.1.4 | 1.1.5 |
| `network_info_plus` | 7.0.0 | 8.2.2 |
| `volume_controller` | 3.4.0 | 3.7.1 |
| `build_runner` | 2.11.1 | 2.17.1 |
| `hive_ce_generator` | 1.11.1 | 1.12.2 |

## 需要保留约束的组件

### cross_file

采用 `0.3.5+5`，这是当前选择器、分享器依赖图可用的最新 0.3 系列。`0.4.0` 已重构 XFile，删除旧路径构造器、`mimeType`、`saveTo` 和基类 `path`，`name` 也改为异步方法。最新 `share_plus_platform_interface 7.2.0` 和 `android_file_picker 2.4.1` 仍直接调用旧 API，因此不能靠全局 override 升级。当前 SDK 已满足 0.4.0 要求，保留原因是上游接口尚未迁移。

### MediaKit

保留项目需要的 Predidit 分支，提交从 `a7d4a070fb4b66cf794893a88a1686156daf20be` 升至 `f8f6cd518b8ae96d1f322dc7a17b2b321b0c2779`，固定完整 SHA。这个分支保留直播流和桌面播放相关补丁，因此没有改用官方 Pub 发行版。

新版通过 Dart 原生构建钩子打包 mpv，移除原有 `media_kit_libs_*` 依赖与 overrides；Windows 补上 native assets 安装段，Linux 使用已有安装段。播放器分支仍把 wakelock_plus 精确锁在 1.3.3，因此应用明确覆盖到 1.8.2，已核对其仅使用的 `enable/disable` API 保持兼容。此 Git 提交不能表述为官方 MediaKit 最新稳定发行版。

### WebView 与画中画

WebView 保留现有 6.2.0-beta.3 定制分支，并把原分支名固定到 `3e6c4c4a25340cd363af9d38891d88498b90be26`。该分支包含 Windows 触摸板和纹理修复。其 Android 子包纳入本地源码，移除旧 AGP buildscript，使用 AGP 9 支持的 ProGuard 默认规则。官方稳定版 6.1.5 版本更早，本次没有把回退到它称作升级。

画中画 `floating 6.0.0` 是当前正式发行版。其本地副本去除独立旧 KGP/AGP，采用宿主的内置 Kotlin。两个副本均保留上游许可证和 `UPSTREAM.md`，说明来源及局部补丁；Dart/Java/Kotlin 功能实现保留上游代码。

### 其他约束

`flutter_easyrefresh 2.2.2` 是该包最后发布的版本，已被上游标记停止维护，本次保留既有刷新组件。Flutter SDK 固定的 `test_api`、`material_color_utilities`，以及父组件和官方 Cargokit 工具固定的依赖继续遵循各自约束；没有全局强制替换整棵依赖树。

## 兼容代码

- 为 Get 4.x 的旧 Material/Cupertino 类型集中设置兼容导出入口，仅在入口忽略对应弃用，其他弃用仍由静态分析检查。
- 对 dynamic_color 2.x 的完整 Material 3 色板进行类型转换；SmartDialog 5.x 提供新旧主题、Material 祖先和中文本地化，验证混合控件的弹窗行为。
- 适配 file_picker 13.x 的静态 API、Uri 和字节/流式保存，配置导入继续按实际流字节数执行 2 MiB 限额，覆盖 content URI 与错误文件长度。
- 迁移到 window_manager 0.7.x 原生 Window API，保留窗口状态、关闭前写入数据等行为；采用新的排序回调与滚动缓存接口。
- FRB 2.13.0 重新生成 Dart/Rust 绑定，Rust 业务 API 未改动。Cargokit 更新到该版本官方模板所用提交，并使用 ExecOperations、公开 Variant API 连接 Rust 构建与 JNI 打包。
- Linux 测试及打包 CI 补齐新原生构建钩子所需的 Clang、G++、GTK/X11/Xi 开发依赖。
- Apple 部署目标显式对齐新 SDK：iOS 统一为 15.0；Flutter 的 macOS 引擎最低为 12，但原生构建钩子的目标为 13，因此 macOS 应用声明统一为 13.0。Windows 三处 CMake 最低声明统一为当前插件所需的 3.15。

## 追踪器与最终 APK

旧 APK 为仓库 v1.8.20 的 ARM64 Release 包。新验证产物为 `app-arm64-v8a-profile.apk`，大小 37,107,723 字节，SHA-256 为 `79d7df5e1d4633baacdf555a093496074b96812ce84725a501de9bbabb7ab3e6`。

使用 AppManager 固定提交 `dc4154f4c04399602895f31f9390bb66b25ea8a0` 的 989 条 DEX 类名规则与 60 条原生追踪器规则，检查实际 DEX class_def，而不是对字符串作简单搜索。基线解析结果与 Android SDK dexdump 的 4,251 个定义类交叉核对一致。新版 Profile 包有 13,046 个定义类；两包的构建模式不同，不据此比较体积或代码增长。

| 原签名 | 旧 APK 命中类数 | 新分包命中类数 |
|---|---:|---:|
| `com.google.firebase.crashlytics` | 2 | 0 |
| `com.google.firebase.analytics.` | 2 | 0 |
| `com.google.android.gms.measurement.` | 7 | 0 |
| 原生追踪器签名 | 0 | 0 |

三个签名对应 Crashlytics 和 Firebase Analytics 两个产品分类；Measurement 随 Analytics 引入。Firebase Core 基础依赖也已移除。

新版不再声明 `AD_ID`、`ACCESS_ADSERVICES_AD_ID`、`ACCESS_ADSERVICES_ATTRIBUTION`、`BIND_GET_INSTALL_REFERRER_SERVICE`，另移除 `WAKE_LOCK`，没有新增权限。Android profileRuntimeClasspath 解析成功，没有 FAILED 条目，也没有 Firebase、Measurement 或广告标识依赖。

最终分包仅包含 `arm64-v8a`，9 个原生库均为 ELF64/AArch64。全部 LOAD 段至少 16 KB 对齐，偏移同余、RELRO 页边界和 `zipalign -c -P 16 4` 检查通过。实际 minSdk/targetSdk/compileSdk 为 24/36/37，versionName/versionCode 为 1.8.20/12824。

## 验证范围

| 验证 | 结果 |
|---|---|
| 应用 `flutter analyze --no-pub` | 无诊断，退出码 0 |
| 应用 `flutter test --no-pub --concurrency=1` | 381 通过，0 失败 |
| 核心库 `dart analyze` | 0 错误/警告，21 条风格提示，退出码 0 |
| 核心库 `dart test --concurrency=1` | 167 通过，10 个公网集成测试跳过 |
| 命令行分析与测试 | 无诊断，1 个测试通过 |
| Cargokit 自身分析与测试 | 无诊断，8 项测试通过 |
| Rust Linux 编译与真实 Dart↔Rust FFI | 编译通过；初始化、过滤、去重、过期、reset、dispose 烟测通过 |
| Android ARM64 Profile | 普通包和与发布 CI 相同的 ABI 分包方式均构建通过 |
| APK 追踪器规则、权限、ELF/ZIP 对齐 | 上述固定检查均通过 |
| Apple 部署声明与 Windows CMake 门槛 | 替换次数及 plist/XML 检查通过，未运行对应平台构建 |

最终分包命令为：

```sh
cd simple_live_app
flutter build apk --profile --target-platform android-arm64 --split-per-abi --no-pub
```

Release R8 任务图包含仓库既有 `validateReleaseSigning` 校验。本地没有正式签名配置，因此在 dry-run 检查后停止，没有绕过签名校验。尚未验证完整正式签名 Release 构建，也没有完成 Android 11/15/17、16 KB 设备的运行测试或 Windows/Linux/macOS/iOS 实机回归。静态零命中仅表示上述固定规则未匹配，不等同于动态网络审计。

## 官方与上游依据

- [Flutter 3.50 Android Variant API 与构建链要求](https://docs.flutter.dev/release/breaking-changes/flutter-gradle-plugin-variant-api)
- [AGP 9.5 兼容信息及 9.5.3 修复记录](https://developer.android.com/build/releases/agp-9-5-0-release-notes)
- [Flutter Material/Cupertino 设计库迁移](https://docs.flutter.dev/release/breaking-changes/material-ui-and-cupertino-ui)
- [cross_file 0.4.0 breaking changes](https://pub.dev/packages/cross_file/changelog)
- [Flutter 3.50.3 macOS 原生资产目标](https://github.com/flutter/flutter/blob/3.50.3/packages/flutter_tools/lib/src/isolated/native_assets/macos/native_assets.dart)
- [Flutter 3.50.3 iOS 原生资产目标](https://github.com/flutter/flutter/blob/3.50.3/packages/flutter_tools/lib/src/isolated/native_assets/ios/native_assets.dart)
- [FRB 2.13.0](https://github.com/fzyzcjy/flutter_rust_bridge/tree/v2.13.0)
- [固定的 MediaKit 分支提交](https://github.com/Predidit/media-kit/tree/f8f6cd518b8ae96d1f322dc7a17b2b321b0c2779)
- [固定的 WebView 分支提交](https://github.com/guide-inc-org/guide-flutter_inappwebview/tree/3e6c4c4a25340cd363af9d38891d88498b90be26)
- [固定的 AppManager DEX 规则](https://github.com/MuntashirAkon/AppManager/blob/dc4154f4c04399602895f31f9390bb66b25ea8a0/app/src/main/res/values/trackers.xml)
- [固定的 AppManager 原生规则](https://github.com/MuntashirAkon/AppManager/blob/dc4154f4c04399602895f31f9390bb66b25ea8a0/app/src/main/res/values/native_libs.xml)
