import 'package:simple_live_app/app/theme/legacy_material.dart';

/// Android 列表保持正常滚动减速和下拉刷新，但不拉伸整个页面内容。
///
/// 边界装饰与 ScrollPhysics 是两套机制：仅使用 ClampingScrollPhysics
/// 仍会被 Material 3 包装为 StretchingOverscrollIndicator。
/// 其它平台的滚动物理、滚动条和输入设备策略全部继承框架默认值。
class SliveScrollBehavior extends MaterialScrollBehavior {
  const SliveScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    if (getPlatform(context) == TargetPlatform.android) {
      return child;
    }
    return super.buildOverscrollIndicator(context, child, details);
  }
}
