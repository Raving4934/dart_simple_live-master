import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:simple_live_app/app/theme/legacy_material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/theme/slive_theme.dart';
import 'package:simple_live_app/widgets/glass/slive_glass_surface.dart';
import 'package:simple_live_app/widgets/live_room_card.dart';
import 'package:simple_live_core/simple_live_core.dart';

const _boundaryKey = ValueKey<String>('live-room-card-paint-boundary');
const _capturePixelRatio = 3.0;

void main() {
  final site = Site(
    id: 'paint-test',
    name: '测试平台',
    logo: '',
    iconData: Icons.live_tv_rounded,
    liveSite: LiveSite(),
  );
  final item = LiveRoomItem(
    roomId: 'paint-room',
    title: '像素回归用的较长直播间标题，确保文字布局也参与比较',
    // 空 URL 走包内 assets/images/logo.png，不访问网络或启动业务服务。
    cover: '',
    userName: '像素回归主播',
    online: 123456,
  );

  testWidgets('卡片内区像素一致，差异仅在 1px 外圆角抗锯齿边缘', (tester) async {
    var cases = 0;
    for (final brightness in Brightness.values) {
      for (final width in <double>[176, 203]) {
        for (final textScale in <double>[1, 1.5]) {
          for (final hasFollowRemove in <bool>[false, true]) {
            final theme = _themeFor(brightness);
            final textScaler = TextScaler.linear(textScale);
            final actual = await _pumpActualCard(
              tester,
              site: site,
              item: item,
              theme: theme,
              width: width,
              textScaler: textScaler,
              onFollowRemove: hasFollowRemove ? () {} : null,
            );

            expect(actual.clipBehavior, Clip.none);
            _expectCoverClipIsHardEdge(tester);
            final actualRaster = await _captureBoundary(tester);
            _expectCoverCornerIsRounded(actualRaster, cardWidth: width);

            // 每次主题/布局替换后都 pumpAndSettle，再对比稳定栅格结果。
            await _pumpReferenceCard(
              tester,
              surface: actual,
              theme: theme,
              width: width,
              textScaler: textScaler,
            );
            final referenceRaster = await _captureBoundary(tester);
            _expectSameInteriorPixelsAndEdgeOnlyDiff(
              actualRaster,
              referenceRaster,
              label: '${brightness.name}, width=$width, textScale=$textScale, '
                  'followRemove=$hasFollowRemove',
            );
            cases++;
          }
        }
      }
    }

    // 2 主题 × 2 宽度 × 2 字体缩放 × 2 关注按钮状态。
    expect(cases, 16);
    expect(tester.takeException(), isNull);
  });

  testWidgets('长按、取消关注与 hover 保持可交互且不触发直播路由', (tester) async {
    var longPressCount = 0;
    var removeCount = 0;
    const width = 203.0;
    final textScaler = TextScaler.linear(1.5);

    await _pumpActualCard(
      tester,
      site: site,
      item: item,
      theme: _themeFor(Brightness.dark),
      width: width,
      textScaler: textScaler,
      onLongPress: () => longPressCount++,
      onFollowRemove: () => removeCount++,
    );

    await tester.longPress(find.byType(LiveRoomCard));
    await tester.pumpAndSettle();
    expect(longPressCount, 1);
    expect(removeCount, 0);

    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byType(LiveRoomCard)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await mouse.removePointer();

    await tester.tap(find.byTooltip('取消关注'));
    await tester.pumpAndSettle();
    expect(removeCount, 1);
    expect(longPressCount, 1);
    expect(find.byType(LiveRoomCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('透明外圆角的 hit-test 与旧 Clip.hardEdge 一致', (tester) async {
    var longPressCount = 0;
    const width = 203.0;
    final textScaler = TextScaler.linear(1.5);
    final theme = _themeFor(Brightness.light);

    final actual = await _pumpActualCard(
      tester,
      site: site,
      item: item,
      theme: theme,
      width: width,
      textScaler: textScaler,
      onLongPress: () => longPressCount++,
    );
    final origin = tester.getTopLeft(find.byKey(_boundaryKey));
    final corner = origin + const Offset(1, 1);
    final center = origin + Offset(width / 2, 40);
    final actualCornerPath = _hitPathSignature(tester, corner);
    final actualCenterPath = _hitPathSignature(tester, center);

    await _pumpReferenceCard(
      tester,
      surface: actual,
      theme: theme,
      width: width,
      textScaler: textScaler,
    );
    final referenceOrigin = tester.getTopLeft(find.byKey(_boundaryKey));
    final referenceCornerPath =
        _hitPathSignature(tester, referenceOrigin + const Offset(1, 1));
    final referenceCenterPath =
        _hitPathSignature(tester, referenceOrigin + Offset(width / 2, 40));

    expect(
      actualCornerPath,
      referenceCornerPath,
      reason: '外圆角透明区域的 hit-test path 发生变化；请检查 Clip.none 的行为。',
    );
    expect(
      actualCenterPath,
      referenceCenterPath,
      reason: '卡片内容区域的 hit-test path 发生变化。',
    );
    expect(longPressCount, 0);
    expect(tester.takeException(), isNull);
  });
}

ThemeData _themeFor(Brightness brightness) {
  return brightness == Brightness.dark
      ? AppStyle.darkTheme()
      : AppStyle.light();
}

LiveRoomCard _liveRoomCard({
  required Site site,
  required LiveRoomItem item,
  Function()? onLongPress,
  Function()? onFollowRemove,
}) {
  return LiveRoomCard(
    site,
    item,
    onLongPress: onLongPress,
    onFollowRemove: onFollowRemove,
  );
}

Future<SliveGlassSurface> _pumpActualCard(
  WidgetTester tester, {
  required Site site,
  required LiveRoomItem item,
  required ThemeData theme,
  required double width,
  required TextScaler textScaler,
  Function()? onLongPress,
  Function()? onFollowRemove,
}) async {
  final card = _liveRoomCard(
    site: site,
    item: item,
    onLongPress: onLongPress,
    onFollowRemove: onFollowRemove,
  );
  await tester.pumpWidget(
    _cardApp(
      theme: theme,
      width: width,
      textScaler: textScaler,
      card: card,
    ),
  );
  await tester.pumpAndSettle();
  await _settleLocalCoverAsset(tester);

  final surface = tester.widget<SliveGlassSurface>(
    find.byType(SliveGlassSurface),
  );
  expect(surface.clipBehavior, Clip.none);
  return surface;
}

Future<void> _pumpReferenceCard(
  WidgetTester tester, {
  required SliveGlassSurface surface,
  required ThemeData theme,
  required double width,
  required TextScaler textScaler,
}) async {
  final reference = SliveGlassSurface(
    // 只改变外层 clipBehavior；child 与其余公开 props 均取自真实卡片。
    variant: surface.variant,
    enableBackdropBlur: surface.enableBackdropBlur,
    radius: surface.radius,
    padding: surface.padding,
    margin: surface.margin,
    constraints: surface.constraints,
    onTap: surface.onTap,
    onLongPress: surface.onLongPress,
    color: surface.color,
    borderColor: surface.borderColor,
    shadowColor: surface.shadowColor,
    showShadow: surface.showShadow,
    clipBehavior: Clip.hardEdge,
    child: surface.child,
  );
  await tester.pumpWidget(
    _cardApp(
      theme: theme,
      width: width,
      textScaler: textScaler,
      card: reference,
    ),
  );
  await tester.pumpAndSettle();
  await _settleLocalCoverAsset(tester);
}

Future<void> _settleLocalCoverAsset(WidgetTester tester) async {
  final context = tester.element(find.byKey(_boundaryKey));
  await tester.runAsync(() async {
    await precacheImage(const AssetImage('assets/images/logo.png'), context);
  });
  await tester.pumpAndSettle();
}

Widget _cardApp({
  required ThemeData theme,
  required double width,
  required TextScaler textScaler,
  required Widget card,
}) {
  final height = LiveRoomCard.resolveMainAxisExtent(
    cardWidth: width,
    textScaler: textScaler,
  );
  return MaterialApp(
    theme: theme,
    home: Scaffold(
      body: MediaQuery(
        data: MediaQueryData(
          size: const Size(430, 900),
          devicePixelRatio: 3,
          textScaler: textScaler,
        ),
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: _boundaryKey,
            child: SizedBox(
              width: width,
              height: height,
              child: card,
            ),
          ),
        ),
      ),
    ),
  );
}

Future<_Raster> _captureBoundary(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_boundaryKey),
  );
  final raster = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _capturePixelRatio);
    try {
      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (byteData == null) {
        throw StateError('RenderRepaintBoundary.toImage returned no raw RGBA');
      }
      return _Raster(
        width: image.width,
        height: image.height,
        bytes: Uint8List.fromList(
          byteData.buffer.asUint8List(
            byteData.offsetInBytes,
            byteData.lengthInBytes,
          ),
        ),
      );
    } finally {
      image.dispose();
    }
  });
  if (raster == null) {
    throw StateError('tester.runAsync returned no raster');
  }
  return raster;
}

void _expectSameInteriorPixelsAndEdgeOnlyDiff(
  _Raster actual,
  _Raster reference, {
  required String label,
}) {
  expect(actual.width, reference.width, reason: '$label: raster 宽度不同');
  expect(actual.height, reference.height, reason: '$label: raster 高度不同');
  expect(
    actual.bytes.length,
    reference.bytes.length,
    reason: '$label: raw RGBA 字节数不同',
  );

  // 不使用全图颜色阈值：内区必须逐通道、逐像素完全相同；只允许外层
  // 圆角边界的 1 个栅格像素内出现 Clip.none/hardEdge 的抗锯齿差异。
  var differentPixels = 0;
  var nonEdgeDifferentPixels = 0;
  var maxRgbDelta = 0;
  var maxAlphaDelta = 0;
  var maxChannelDelta = 0;
  var maxBoundaryDistance = 0.0;
  var firstX = -1;
  var firstY = -1;
  var minX = actual.width;
  var minY = actual.height;
  var maxX = -1;
  var maxY = -1;
  List<int>? firstActual;
  List<int>? firstReference;
  final differentCoordinates = <String>[];
  final rasterSize = Size(
    actual.width.toDouble(),
    actual.height.toDouble(),
  );
  for (var offset = 0; offset < actual.bytes.length; offset += 4) {
    var pixelDifferent = false;
    for (var channel = 0; channel < 4; channel++) {
      final delta =
          (actual.bytes[offset + channel] - reference.bytes[offset + channel])
              .abs();
      if (delta != 0) pixelDifferent = true;
      if (delta > maxChannelDelta) maxChannelDelta = delta;
      if (channel < 3) {
        if (delta > maxRgbDelta) maxRgbDelta = delta;
      } else if (delta > maxAlphaDelta) {
        maxAlphaDelta = delta;
      }
    }
    if (!pixelDifferent) continue;

    differentPixels++;
    final pixelIndex = offset ~/ 4;
    final x = pixelIndex % actual.width;
    final y = pixelIndex ~/ actual.width;
    final boundaryDistance = _roundedRectBoundaryDistance(
      point: Offset(x + 0.5, y + 0.5),
      size: rasterSize,
      radius: SliveRadii.card * _capturePixelRatio,
    );
    if (boundaryDistance > maxBoundaryDistance) {
      maxBoundaryDistance = boundaryDistance;
    }
    if (boundaryDistance > 1) nonEdgeDifferentPixels++;
    if (differentCoordinates.length < 100) {
      differentCoordinates.add(
        '($x,$y,d=${boundaryDistance.toStringAsFixed(2)})',
      );
    }
    if (x < minX) minX = x;
    if (x > maxX) maxX = x;
    if (y < minY) minY = y;
    if (y > maxY) maxY = y;
    if (firstX >= 0) continue;
    firstX = x;
    firstY = y;
    firstActual = actual.bytes.sublist(offset, offset + 4);
    firstReference = reference.bytes.sublist(offset, offset + 4);
  }

  if (differentPixels > 0) {
    // 记录真实差异，而不是把它隐藏在全图容差里，便于与设备 ABBA 对照。
    debugPrint(
      'live_room_card_paint $label: differentPixels=$differentPixels, '
      'maxRgbDelta=$maxRgbDelta, maxAlphaDelta=$maxAlphaDelta, '
      'maxBoundaryDistance=${maxBoundaryDistance.toStringAsFixed(2)}, '
      'bounds=($minX,$minY)-($maxX,$maxY)',
    );
  }
  expect(
    nonEdgeDifferentPixels,
    0,
    reason: '$label: 内区存在像素差异，differentPixels=$differentPixels, '
        'nonEdgeDifferentPixels=$nonEdgeDifferentPixels, '
        'maxRgbDelta=$maxRgbDelta, maxAlphaDelta=$maxAlphaDelta, '
        'maxBoundaryDistance=${maxBoundaryDistance.toStringAsFixed(2)}, '
        'bounds=($minX,$minY)-($maxX,$maxY), first=($firstX,$firstY), '
        'actualRGBA=$firstActual, referenceRGBA=$firstReference, samples='
        '${_samplePixels(actual, reference)}, '
        'coordinates=${differentCoordinates.join(',')}',
  );
}

double _roundedRectBoundaryDistance({
  required Offset point,
  required Size size,
  required double radius,
}) {
  final halfSize = Offset(size.width / 2, size.height / 2);
  final center = halfSize;
  final q = Offset(
    (point.dx - center.dx).abs() - math.max(halfSize.dx - radius, 0),
    (point.dy - center.dy).abs() - math.max(halfSize.dy - radius, 0),
  );
  final outside = Offset(math.max(q.dx, 0), math.max(q.dy, 0));
  final inside = math.min(math.max(q.dx, q.dy), 0);
  return (outside.distance + inside - radius).abs();
}

String _samplePixels(_Raster actual, _Raster reference) {
  final points = <(int, int)>[
    (0, 0),
    (16, 0),
    (50, 50),
    (actual.width ~/ 2, actual.height ~/ 2),
    (actual.width - 1, actual.height - 1),
  ];
  return points
      .map(
        (point) =>
            '$point:a=${_rgbaAt(actual, point.$1, point.$2)}/r=${_rgbaAt(reference, point.$1, point.$2)}',
      )
      .join('; ');
}

void _expectCoverClipIsHardEdge(WidgetTester tester) {
  final coverClips = tester
      .widgetList<ClipRRect>(find.byType(ClipRRect))
      .where(
        (clip) =>
            clip.clipBehavior == Clip.hardEdge &&
            clip.borderRadius == BorderRadius.circular(SliveRadii.cover),
      )
      .toList();
  expect(
    coverClips,
    hasLength(1),
    reason: '封面必须保留独立的 Clip.hardEdge 圆角裁剪',
  );
}

void _expectCoverCornerIsRounded(_Raster raster, {required double cardWidth}) {
  final coverWidth = (cardWidth - 10) * _capturePixelRatio;
  final coverHeight = coverWidth * 2 / 3;
  final coverLeft = 5 * _capturePixelRatio;
  final corner = _rgbaAt(raster, coverLeft.floor(), coverLeft.floor());
  final coverCenter = _rgbaAt(
    raster,
    (coverLeft + coverWidth / 2).floor(),
    (coverLeft + coverHeight / 2).floor(),
  );
  expect(
    corner,
    isNot(equals(coverCenter)),
    reason: '封面左上角应保留圆角透明/底色，不能与封面中心像素相同',
  );
}

List<int> _rgbaAt(_Raster raster, int x, int y) {
  final offset = (y * raster.width + x) * 4;
  return raster.bytes.sublist(offset, offset + 4);
}

List<String> _hitPathSignature(WidgetTester tester, Offset location) {
  return tester
      .hitTestOnBinding(location)
      .path
      .map((entry) => entry.target.runtimeType.toString())
      .toList(growable: false);
}

class _Raster {
  const _Raster({
    required this.width,
    required this.height,
    required this.bytes,
  });

  final int width;
  final int height;
  final Uint8List bytes;
}
