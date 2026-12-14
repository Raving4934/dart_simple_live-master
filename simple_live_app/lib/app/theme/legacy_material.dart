import 'package:flutter/widgets.dart' show LocalizationsDelegate;
import 'package:flutter_localizations/flutter_localizations.dart';

// Get 4.x and the remaining legacy widgets exchange Flutter's original
// Material types. Keep one compatibility boundary until those dependencies
// migrate together. Other deprecated APIs remain visible to the analyzer.
// ignore: deprecated_member_use
export 'package:flutter/material.dart';

const appMaterialLocalizationsDelegates = <LocalizationsDelegate<dynamic>>[
  // These delegates must match the Material/Cupertino types used by Get.
  // ignore: deprecated_member_use
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  // ignore: deprecated_member_use
  GlobalCupertinoLocalizations.delegate,
];
