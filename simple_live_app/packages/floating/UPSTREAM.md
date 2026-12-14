# Floating Android build compatibility

This directory vendors [floating 6.0.0](https://pub.dev/packages/floating/versions/6.0.0)
from the [published package archive](https://pub.dev/api/archives/floating-6.0.0.tar.gz).
The upstream repository is [wrbl606/floating](https://github.com/wrbl606/floating).
The published archive's SHA-256 is
`e51ce1dbcab3ea83da0ad1b07f2091b99c0e8680184c780a000567f41234d454`.

The Android and Dart implementations, package metadata, upstream documentation,
analysis settings, and upstream `LICENSE` are retained. The application selects
this copy through a local dependency override.

## Local changes

The only implementation change is in `android/build.gradle`.

- The Android build uses the application's Android Gradle plugin. The package's
  separate AGP 8.1.0 and Kotlin Gradle plugin 1.8.22 dependencies are removed.
- The build uses AGP 9's built-in Kotlin support. The separate `kotlin-android`
  plugin application is removed.
- The deprecated `android.kotlinOptions` block is replaced with
  `kotlin.compilerOptions`. The existing Java and Kotlin JVM 1.8 bytecode
  targets are retained.

This copy is configured for the application's Flutter 3.50 and AGP 9 toolchain
with `android.builtInKotlin=true`. The upstream Dart and Kotlin source files
remain unchanged, including picture-in-picture handling.

When updating this dependency, review whether upstream has adopted built-in
Kotlin. Validate Android compilation, picture-in-picture entry and exit, and
player state when returning to the application.
