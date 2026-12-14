# Cargokit source

This directory is copied from [fzyzcjy/cargokit](https://github.com/fzyzcjy/cargokit/tree/6f7144d192b04075acd73af2656cdebb1d3e4055),
commit `6f7144d192b04075acd73af2656cdebb1d3e4055`. This is the revision
vendored by [flutter_rust_bridge 2.13.0](https://github.com/fzyzcjy/flutter_rust_bridge/tree/v2.13.0/frb_codegen/assets/integration_template/cargokit/app/rust_builder).

The upstream build tool provides 16 KB page alignment for Android arm64 and
x86_64 libraries. Its pinned build-tool dependencies are retained, and the
lockfile is resolved with the project's Dart SDK.

## Local Android integration

`gradle/plugin.gradle` uses Gradle `ExecOperations` and the public Android
`androidComponents.onVariants` API. Each library variant contributes its Rust
output with `variant.sources.jniLibs.addGeneratedSourceDirectory`, which connects
the Cargo task to native-library packaging. Flutter's `target-platform`
property selects the architectures. The supported targets match Flutter 3.50.

The Cargo task runs on each requested build so that Cargo can track changes to
Rust sources, build scripts, and path dependencies. Cargo's incremental cache is
kept separately for each Android variant.
The generated library directory is refreshed on each invocation so a change
to the requested architectures cannot package libraries from an earlier build.

The plugin build file uses the application's Android Gradle Plugin and the SDK
and NDK versions supplied by Flutter.

## Regenerating the Rust bridge

Use `flutter_rust_bridge_codegen 2.13.0` when regenerating this project's
Dart and Rust bindings. Both runtime dependencies are pinned to that version.

Run the generator from `simple_live_app`.

```sh
flutter_rust_bridge_codegen generate
```

The Dart configuration is in `flutter_rust_bridge.yaml`.
