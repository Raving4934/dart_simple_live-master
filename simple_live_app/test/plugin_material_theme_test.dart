import 'dart:async';

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as material_ui;
import 'package:simple_live_app/app/theme/legacy_material.dart';
import 'package:simple_live_app/app/theme/plugin_material_theme.dart';

void main() {
  testWidgets(
    'dynamic palettes reach both Material libraries and Chinese dialogs',
    (tester) async {
      for (final brightness in Brightness.values) {
        final platformColors =
            material_ui.ColorScheme.fromSeed(
              seedColor: const Color(0xFF386279),
              brightness: brightness,
            ).copyWith(
              primary: const Color(0xFF245B72),
              primaryFixed: const Color(0xFFC2E8F4),
              tertiaryFixed: const Color(0xFFE9CBF3),
              surfaceContainerLowest: const Color(0xFF111D21),
              surfaceContainerHighest: const Color(0xFF39494E),
              inverseSurface: const Color(0xFFDDE8E8),
            );
        final appColors = toAppColorScheme(platformColors);
        final appTheme = ThemeData(
          colorScheme: appColors,
          textTheme: const TextTheme(
            bodyMedium: TextStyle(fontFamily: 'SliveTestFont'),
          ),
        );
        material_ui.ThemeData? pluginTheme;
        String? pluginCancel;
        String? appCancel;

        await tester.pumpWidget(
          _testApp(
            theme: appTheme,
            home: Builder(
              builder: (context) {
                pluginTheme = material_ui.Theme.of(context);
                pluginCancel = material_ui.MaterialLocalizations.of(context)
                    .cancelButtonLabel;
                appCancel = MaterialLocalizations.of(context).cancelButtonLabel;
                return const Scaffold(body: Text('application'));
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(appColors.brightness, brightness);
        expect(appColors.primary, platformColors.primary);
        expect(appColors.primaryFixed, platformColors.primaryFixed);
        expect(appColors.tertiaryFixed, platformColors.tertiaryFixed);
        expect(
          appColors.surfaceContainerLowest,
          platformColors.surfaceContainerLowest,
        );
        expect(
          appColors.surfaceContainerHighest,
          platformColors.surfaceContainerHighest,
        );
        expect(appColors.inverseSurface, platformColors.inverseSurface);
        expect(pluginTheme?.brightness, brightness);
        expect(pluginTheme?.colorScheme.primary, platformColors.primary);
        expect(
          pluginTheme?.colorScheme.surfaceContainerLowest,
          platformColors.surfaceContainerLowest,
        );
        expect(pluginTheme?.textTheme.bodyMedium?.fontFamily, 'SliveTestFont');
        expect(pluginCancel, '取消');
        expect(appCancel, '取消');
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('SmartDialog supports application and plugin Material controls', (
    tester,
  ) async {
    await tester.pumpWidget(
      _testApp(
        theme: ThemeData.dark(),
        home: const Scaffold(body: Text('application')),
      ),
    );
    await tester.pumpAndSettle();
    double? applicationValue;
    double? pluginValue;

    unawaited(
      SmartDialog.show<void>(
        useAnimation: false,
        builder: (context) => SizedBox(
          width: 300,
          height: 140,
          child: Column(
            children: [
              Slider(
                key: const ValueKey('application-slider'),
                value: 0.25,
                onChanged: (value) => applicationValue = value,
              ),
              material_ui.Slider(
                key: const ValueKey('plugin-slider'),
                value: 0.25,
                onChanged: (value) => pluginValue = value,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('application-slider')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('plugin-slider')));
    await tester.pump();

    expect(applicationValue, greaterThan(0.4));
    expect(pluginValue, greaterThan(0.4));
    expect(tester.takeException(), isNull);

    final dismissal = SmartDialog.dismiss(status: SmartStatus.allDialog);
    await tester.pumpAndSettle();
    await dismissal;
  });
}

Widget _testApp({required ThemeData theme, required Widget home}) {
  return MaterialApp(
    theme: theme,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: appMaterialLocalizationsDelegates,
    navigatorObservers: [FlutterSmartDialog.observer],
    builder: FlutterSmartDialog.init(
      styleBuilder: AppSmartDialogTheme.material,
      builder: (context, child) => AppSmartDialogTheme(child: child!),
    ),
    home: home,
  );
}
