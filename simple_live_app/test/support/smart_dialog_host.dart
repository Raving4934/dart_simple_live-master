import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/app/theme/legacy_material.dart';
import 'package:simple_live_app/app/theme/plugin_material_theme.dart';

/// Controller and service tests that exercise real notifications need the same
/// overlay, Material types and localizations as the running application.
Future<void> pumpSmartDialogHost(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: appMaterialLocalizationsDelegates,
      navigatorObservers: [FlutterSmartDialog.observer],
      builder: FlutterSmartDialog.init(
        styleBuilder: AppSmartDialogTheme.material,
        builder: (context, child) => AppSmartDialogTheme(child: child!),
      ),
      home: const Scaffold(body: SizedBox()),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> dismissSmartDialogToasts(WidgetTester tester) async {
  final dismissing = SmartDialog.dismiss<void>(status: SmartStatus.allToast);
  await tester.pump(SmartDialog.config.toast.animationTime);
  await tester.pump(const Duration(milliseconds: 50));
  await dismissing;
  await tester.pumpAndSettle();
}
