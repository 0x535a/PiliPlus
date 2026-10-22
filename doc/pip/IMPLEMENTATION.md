# Integration

1. `AppDelegate` registers `PipPlugin` on the Flutter engine.
2. `main.dart` initializes `IOSPipHelper` before the player UI is built.
3. `PlPlayerController` passes the active video texture ID and playback state.
4. Native texture notifications feed the AVKit display layer.
5. `onStateChanged`, `setPlaying` and `skip` events return to the existing player.
6. Player disposal disables automatic entry and tears down the native session.

Keep Apple remote play/pause commands available when buffering is paused.
The player retains its audio session while main PiP is active, including pauses.

See `test/services/ios_pip_test.dart` for Dart bridge coverage. Native rendering
and lifecycle transitions additionally require real-device validation.
