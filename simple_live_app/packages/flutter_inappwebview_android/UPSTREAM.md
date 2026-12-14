# Android WebView compatibility patch

This directory contains the Android implementation from
[guide-inc-org/guide-flutter_inappwebview](https://github.com/guide-inc-org/guide-flutter_inappwebview/tree/3e6c4c4a25340cd363af9d38891d88498b90be26/flutter_inappwebview_android),
fixed at commit `3e6c4c4a25340cd363af9d38891d88498b90be26`.
The upstream package version remains `1.2.0-beta.3`, matching the existing
WebView dependency used by this application.

The vendored files include `android/`, `lib/`, `pubspec.yaml`,
`analysis_options.yaml`, `README.md`, `CHANGELOG.md`, and the upstream Apache 2.0
`LICENSE`. Example applications and upstream development tests are omitted.

## Local changes

- The Android build uses the application's Android Gradle plugin, removing the
  package's separate AGP 8.0.1 buildscript dependency.
- Both build types in `android/build.gradle` use
  `proguard-android-optimize.txt`. AGP 9 rejects the older
  `proguard-android.txt` default because it disables optimization. The upstream
  consumer rules remain in use.
- The platform interface dependency in `pubspec.yaml` references the same
  upstream Git commit and its `flutter_inappwebview_platform_interface`
  directory. This replaces the sibling directory reference used inside the
  upstream monorepo.

The Dart and Java implementation files match the pinned upstream source.
The application selects this package through a local dependency override,
while the WebView facade and the remaining platform implementations use the
same upstream revision.

## Maintaining the patch

When updating the upstream revision, review the local changes above and
regenerate the application's lockfile. Validate Android compilation, Bilibili
web login and cookie retrieval, and Douyin search navigation with the selected
Flutter and Android Gradle plugin versions.

The Gradle behavior change is documented in the
[AGP 9.0 release notes](https://developer.android.com/build/releases/agp-9-0-0-release-notes).
