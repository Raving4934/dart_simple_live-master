import 'dart:async';

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'dynamic palettes, fonts and Chinese labels reach native dialogs',
    (
      tester,
    ) async {
      for (final brightness in Brightness.values) {
        final theme = _theme(brightness);
        ThemeData? pageTheme;
        ThemeData? dialogTheme;
        String? cancelLabel;
        String? result;
        await tester.pumpWidget(
          _testApp(
            theme: theme,
            home: Builder(
              builder: (context) {
                pageTheme = Theme.of(context);
                return Scaffold(
                  body: TextButton(
                    onPressed: () async {
                      result = await showDialog<String>(
                        context: context,
                        builder: (context) {
                          dialogTheme = Theme.of(context);
                          cancelLabel = MaterialLocalizations.of(
                            context,
                          ).cancelButtonLabel;
                          return AlertDialog(
                            content: const Text('主题检查'),
                            actions: [
                              TextButton(
                                onPressed: () =>
                                    Navigator.pop(context, 'accepted'),
                                child: const Text('完成'),
                              ),
                            ],
                          );
                        },
                      );
                    },
                    child: const Text('打开'),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();

        _expectTheme(pageTheme!, theme);
        _expectTheme(dialogTheme!, theme);
        expect(cancelLabel, '取消');
        await tester.tap(find.text('完成'));
        await tester.pumpAndSettle();
        expect(result, 'accepted');
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('SmartDialog uses one Material tree and follows theme changes', (
    tester,
  ) async {
    final theme = ValueNotifier(_theme(Brightness.light));
    addTearDown(theme.dispose);
    await tester.pumpWidget(
      ValueListenableBuilder<ThemeData>(
        valueListenable: theme,
        builder: (context, value, child) => _testApp(
          theme: value,
          home: const Scaffold(body: Text('application')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    double? sliderValue;
    ThemeData? overlayTheme;
    String? cancelLabel;
    unawaited(
      SmartDialog.show<void>(
        useAnimation: false,
        builder: (context) {
          overlayTheme = Theme.of(context);
          cancelLabel = MaterialLocalizations.of(context).cancelButtonLabel;
          return SizedBox(
            width: 300,
            height: 80,
            child: Slider(
              key: const ValueKey('overlay-slider'),
              value: 0.25,
              onChanged: (value) => sliderValue = value,
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    _expectTheme(overlayTheme!, theme.value);
    expect(cancelLabel, '取消');
    await tester.tap(find.byKey(const ValueKey('overlay-slider')));
    await tester.pump();
    expect(sliderValue, greaterThan(0.4));

    theme.value = _theme(Brightness.dark);
    await tester.pumpAndSettle();
    _expectTheme(overlayTheme!, theme.value);
    expect(find.byKey(const ValueKey('overlay-slider')), findsOneWidget);
    expect(tester.takeException(), isNull);

    final dismissal = SmartDialog.dismiss(status: SmartStatus.allDialog);
    await tester.pumpAndSettle();
    await dismissal;
  });
}

ThemeData _theme(Brightness brightness) => ThemeData(
  colorScheme:
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF386279),
        brightness: brightness,
      ).copyWith(
        primary: const Color(0xFF245B72),
        primaryFixed: const Color(0xFFC2E8F4),
        tertiaryFixed: const Color(0xFFE9CBF3),
        surfaceContainerLowest: const Color(0xFF111D21),
        surfaceContainerHighest: const Color(0xFF39494E),
        inverseSurface: const Color(0xFFDDE8E8),
      ),
  textTheme: const TextTheme(
    bodyMedium: TextStyle(fontFamily: 'SliveTestFont'),
  ),
);

void _expectTheme(ThemeData actual, ThemeData expected) {
  expect(actual.brightness, expected.brightness);
  expect(actual.colorScheme.primary, expected.colorScheme.primary);
  expect(actual.colorScheme.primaryFixed, expected.colorScheme.primaryFixed);
  expect(actual.colorScheme.tertiaryFixed, expected.colorScheme.tertiaryFixed);
  expect(
    actual.colorScheme.surfaceContainerLowest,
    expected.colorScheme.surfaceContainerLowest,
  );
  expect(
    actual.colorScheme.surfaceContainerHighest,
    expected.colorScheme.surfaceContainerHighest,
  );
  expect(
    actual.colorScheme.inverseSurface,
    expected.colorScheme.inverseSurface,
  );
  expect(actual.textTheme.bodyMedium?.fontFamily, 'SliveTestFont');
}

Widget _testApp({required ThemeData theme, required Widget home}) =>
    MaterialApp(
      theme: theme,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      navigatorObservers: [FlutterSmartDialog.observer],
      builder: FlutterSmartDialog.init(),
      home: home,
    );
