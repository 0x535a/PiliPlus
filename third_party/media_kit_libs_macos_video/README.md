# PiliPlus macOS libmpv dependency

This is a local copy of `media_kit_libs_macos_video` 1.1.4 (MIT; see
`LICENSE`). The root `pubspec.yaml` overrides only the macOS native library
package; other platforms keep their existing native dependencies.

The original package ships mpv 0.36.0. This copy pins the macOS universal
video XCFrameworks from
[melodink-libmpv-darwin-build v0.39.0](https://github.com/gungun974/melodink-libmpv-darwin-build/releases/tag/v0.39.0),
the same release source used by this project's iOS native dependency.
The archive's SHA-256 is checked in `macos/Makefile`. CocoaPods downloads and
extracts it automatically; generated frameworks and the cache are not committed.
Framework preparation failures abort pod installation.

mpv 0.39.0 includes the upstream scaletempo2 fixes, notably
[`0d64f795c7`](https://github.com/mpv-player/mpv/commit/0d64f795c7940d3a1383b936b5c0346ce74af912),
which fixes silence padding overwriting audio channel pointers. See also
[mpv PR #12052](https://github.com/mpv-player/mpv/pull/12052).
The reported crash is consistent with this defect; playback verification is
still necessary to establish that it resolves the original reproduction.

PiliPlus uses the backend's default speed processing on macOS. The previous
explicit scaletempo2 window size (20 ms) and search interval (30 ms) are removed
for listening comparison; the mpv 0.39.0 upgrade and its crash fixes remain.

The pinned Apple FFmpeg libraries do not include `alimiter`. On iOS and macOS,
volume changes (including amplification above 100% and mute/restore) therefore
continue to use mpv's volume property directly and do not modify `af`. Volume
limiting remains enabled on the other platforms as supplied by main.

To refresh the native frameworks, run `make clean` in this package's `macos`
directory, then run `flutter pub get` and `pod install` in the application's
`macos` directory. When changing the archive, update its version and SHA-256
together, and verify the built application's `mpv-version` rather than relying
on the CocoaPods plugin version.
