  fork 自 [https://github.com/SlotSun/dart_simple_live/tree/aa514dd10cf148fa275a137f05addfbab99388f4](https://github.com/SlotSun/dart_simple_live/tree/aa514dd10cf148fa275a137f05addfbab99388f4)

<p align="center">
    <img width="128" src="/assets/logo.png" alt="Simple Live logo">
</p>
<h2 align="center">Slive</h2>

<p align="center">
我就默默看你表演
</p>

![浅色模式](/assets/screenshot_light.jpg)

![深色模式](/assets/screenshot_dark.jpg)

## 支持直播平台：

- 虎牙直播

- 斗鱼直播

- 哔哩哔哩直播

- 抖音直播

## APP支持平台

- [x] Android
- [x] Windows
- [x] Linux
- [x] iOS `自测`
- [x] MacOS `自测`

#### Arch Linux: 
```bash 
  yay -S slive
  yay -S slive-bin
```

只保证Android, Linux和Windows可用性

请到[Releases](https://github.com/Raving4934/dart_simple_live-master/releases)下载安装包，iOS请参考上游或自行构建

如果想体验最新功能，可前往[Actions](https://github.com/Raving4934/dart_simple_live-master/actions)下载自动打包的开发版本

Windows建议下载UWP版[聚合直播](https://www.microsoft.com/store/apps/9N1TWG2G84VD)，体验会更好


## v1.8.20（2026-09-16）

本版主要整理已验证的 Android 滚动、刷新和直播卡片绘制改进：

- 关闭 Android 列表的页面拉伸效果，保留下拉刷新和正常滚动行为。
- 完善首页、分类列表的刷新与分页：保留旧数据、避免重复请求，失败后保留可重试的页码。
- 减少直播卡片重复的外层裁剪，保留封面圆角、点击、长按及取消关注交互。
- 补充滚动、刷新、绘制和无障碍回归测试；开发用性能追踪默认关闭，仅在 Profile 模式显式开启。

已对四个平台首页和分类二级页进行真机快速上下滚动验证。**部分首次进入场景仍可能有短时卡顿，本版不承诺完全无卡顿，也未纳入收益不稳定的实验性修改。**

[查看 v1.8.19 → v1.8.20 的代码变更](https://github.com/Raving4934/dart_simple_live-master/compare/v1.8.19...v1.8.20)

### Android 安装包怎么选

请根据设备 CPU 架构选择同一来源的安装包：

| 文件名 | 适用设备 |
| --- | --- |
| `app-arm64-v8a-release.apk` | 64 位 ARM 安卓手机、平板 |
| `app-armeabi-v7a-release.apk` | 32 位 ARM 安卓设备 |
| `app-x86_64-release.apk` | x86_64 安卓设备或对应架构的模拟器，不适用于 ARM 手机 |

安装失败时先检查是否下载了正确架构的 APK；不要仅为尝试更新而直接卸载旧版，以免丢失本地设置。当前仓库的发布工作流打包 Android、Windows 和 Linux，iOS/macOS 请参考上游或自行构建。

## 项目结构

- `simple_live_core` 项目核心库，实现获取各个网站的信息及弹幕。
- `simple_live_console` 基于simple_live_core的控制台程序。
- `simple_live_app` 基于核心库实现的Flutter APP客户端。

## 环境

- Flutter **3.50.3**（与 `simple_live_app/pubspec.yaml` 及 GitHub Actions 保持一致）
- Dart **3.14** 或更新的 3.x 版本（使用上述 Flutter SDK 自带版本）
- Android 构建使用 Java **17**、AGP **9.5.3**、Gradle **9.9.4**，Kotlin 由 AGP 提供
- Rust 桥接运行库和代码生成器均固定为 **2.13.0**
- Apple 平台最低部署目标为 iOS **15.0**、macOS **13.0**；Windows 项目要求 CMake **3.15** 或更新版本
- Linux 构建和原生插件测试需要 `clang`、`g++`、`pkg-config`、`libgtk-3-dev`、`libx11-dev`、`libxi-dev`

```bash
cd simple_live_app
flutter pub get
flutter analyze --no-pub
flutter test --no-pub --concurrency=1
```

正式发布由 `v*` 标签触发 `.github/workflows/publish_app_release.yml`，先通过质量门禁，再构建并上传安装包。Android 正式包需要配置发布签名；不要将签名文件或凭据提交到仓库。

本次依赖迁移、保留约束与验证范围见 [依赖升级记录](docs/dependency-upgrade-2026-12-14.md)。

## 参考及引用

[AllLive](https://github.com/xiaoyaocz/AllLive) `本项目的C#版，有兴趣可以看看`

[dart_tars_protocol](https://github.com/xiaoyaocz/dart_tars_protocol.git)

[lovelyyoshino/Bilibili-Live-API](https://github.com/lovelyyoshino/Bilibili-Live-API/blob/master/API.WebSocket.md)

[IsoaSFlus/danmaku](https://github.com/IsoaSFlus/danmaku)

[BacooTang/huya-danmu](https://github.com/BacooTang/huya-danmu)

[TarsCloud/Tars](https://github.com/TarsCloud/Tars)

[5ime/Tiktok_Signature](https://github.com/5ime/Tiktok_Signature)

[biliup](https://github.com/biliup/biliup)

## 声明

本项目的所有功能都是基于互联网上公开的资料开发，无任何破解、逆向工程等行为。

本项目仅用于学习交流编程技术，严禁将本项目用于商业目的。如有任何商业行为，均与本项目无关。

如果本项目存在侵犯您的合法权益的情况，请及时与开发者联系，开发者将会及时删除有关内容。
