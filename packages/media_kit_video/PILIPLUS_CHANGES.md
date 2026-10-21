# PiliPlus iOS PiP experiment

Vendored from `My-Responsitories/media-kit`, commit
`73771ec38176be2d984a3049c28177bce23b54a0`, package `media_kit_video` 1.2.5.
Upstream license is preserved in LICENSE. Examples and workspace-only overrides
are omitted. Other platform implementations remain upstream's implementations.

On iOS, `SimpleVideo` displays a native `AVSampleBufferDisplayLayer`. The same
layer is the source of `AVPictureInPictureController`; the existing mpv handles
demuxing, decoding, audio, seek and playback rate. No second stream/player or
Now Playing writer is created. PiP play/pause/skip commands return through
`com.piliplus/ios_pip` to PiliPlus's existing player controller.

The iOS VideoOutput uses mpv's software render API with `auto-copy` decoding
(or `no` when explicitly disabled). It avoids background OpenGLES work and
Flutter raster callbacks. A bounded CVPixelBuffer pool provides retained,
non-overwritten frames to AVKit and Flutter. VideoToolbox can still perform
decoding; scaling/color conversion/output are CPU work. This is an initial
implementation: high-resolution/high-frame-rate performance, HDR and shaders
need separate device evaluation. It is not equivalent in cost or features to
the original GPU renderer, and does not capture Flutter danmaku/overlays.

The normal background-pause policy is applied on the native side after the
automatic PiP transition has had a chance to start. Source creation/disposal
and AVKit callbacks run on the main thread; mpv rendering/freeing use a serial
queue. `VideoOutputManager.Dispose` waits for the render context to be freed
before Dart destroys the mpv handle.

Automatic entry uses AVKit's `canStartPictureInPictureAutomaticallyFromInline`,
armed only for video playback on the video/live page with the shared `autoPiP`
preference enabled. Manual entry calls `startPictureInPicture()` only when
`isPictureInPicturePossible` is true. iOS decides actual eligibility. The
system return button restores the player page; closing PiP pauses playback.

Validation: simulator inline frame playback, iOS Release build/signing, and
eight bridge/media-control tests passed. On 2026-10-21 the user confirmed
system PiP, Dynamic Island transitions and the discussed playback/return
controls on the installed iPhone 16 Pro Release build.
