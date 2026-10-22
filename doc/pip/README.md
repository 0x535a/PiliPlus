# iOS picture-in-picture

The app uses the main branch implementation in `ios/Runner/PipPlugin.swift`
and `lib/utils/ios/pip_helper.dart` (iOS 15+).

The native plugin tracks media_kit video textures, copies frames into an
AVSampleBufferDisplayLayer and forwards AVKit controls to the existing player.
Its method channel is `com.example.piliplus/pip`. The upstream media_kit_video
Git dependency supplies the normal video renderer; no local plugin fork is used.

Manual entry waits for a frame and system availability, then backgrounds the app
after PiP starts. Automatic entry follows the background PiP setting. Closing
PiP follows the background playback setting. iOS PiP displays video without
Flutter danmaku overlays.

The previous dev plugin and its `com.piliplus/ios_pip` bridge were removed.
Validation of that implementation does not establish validation of this one.

Before release, check on a device: video/live manual and automatic entry,
paused playback and resume, screen locking, returning to the app, closing PiP
with background playback enabled/disabled, switching videos, and disposal.
