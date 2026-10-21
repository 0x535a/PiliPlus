import 'package:flutter/services.dart';

/// AVKit controls the native video source; all playback commands return to mpv.
class PiliIosPip {
  PiliIosPip({
    required this.handle,
    required this.onAction,
    required this.onError,
  }) {
    _players[handle.toString()] = this;
    _channel.setMethodCallHandler(_onMethodCall);
  }

  static const _channel = MethodChannel('com.piliplus/ios_pip');
  static final _players = <String, PiliIosPip>{};
  final int handle;
  final Future<void> Function(String action, Map<Object?, Object?> values)
  onAction;
  final void Function(String message) onError;
  bool active = false;
  bool starting = false;
  bool possible = false;
  bool _disposed = false;

  static Future<Object?> _onMethodCall(MethodCall call) async {
    final values = call.arguments as Map<Object?, Object?>;
    final player = _players[values['handle']];
    if (player == null || player._disposed) return null;
    if (call.method == 'event') {
      if (values['event'] == 'state') {
        player
          ..active = values['active'] == true
          ..starting = values['starting'] == true
          ..possible = values['possible'] == true;
      } else if (values['event'] == 'error') {
        player.onError(values['message'] as String? ?? 'PiP failed');
      }
    } else if (call.method == 'action') {
      await player.onAction(values['action'] as String, values);
    }
    return null;
  }

  static Future<bool> isSupported() async =>
      await _channel.invokeMethod<bool>('isSupported') ?? false;

  Future<bool> _invoke(String method, [Map<String, Object?>? values]) async {
    if (_disposed) return false;
    try {
      return await _channel.invokeMethod<bool>(method, {
            'handle': handle.toString(),
            ...?values,
          }) ??
          false;
    } on PlatformException catch (error) {
      onError(error.message ?? error.code);
      return false;
    }
  }

  Future<bool> configure({
    required bool automatic,
    required bool eligible,
    required bool playing,
    required bool live,
    required bool continueInBackground,
    required Duration position,
    required Duration duration,
    required double speed,
  }) => _invoke('configure', {
    'automatic': automatic,
    'eligible': eligible,
    'playing': playing,
    'live': live,
    'continueInBackground': continueInBackground,
    'position': position.inMicroseconds / Duration.microsecondsPerSecond,
    'duration': duration.inMicroseconds / Duration.microsecondsPerSecond,
    'speed': speed,
  });

  Future<bool> start() => _invoke('start');
  Future<bool> reset() => _invoke('reset');

  // The media_kit VideoOutput.Dispose call frees the native PiP and render
  // context before destroying mpv. Only remove Dart callbacks here.
  void dispose() {
    _disposed = true;
    _players.remove(handle.toString());
  }
}
