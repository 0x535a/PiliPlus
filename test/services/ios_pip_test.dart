import 'dart:async';

import 'package:PiliPlus/utils/ios/pip_helper.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.example.piliplus/pip');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  var available = true;

  Future<void> nativeEvent(Map<String, Object?> values) async {
    final reply = Completer<void>();
    messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('onStateChanged', values),
      ),
      (bytes) {
        try {
          const StandardMethodCodec().decodeEnvelope(bytes!);
          reply.complete();
        } catch (error, stack) {
          reply.completeError(error, stack);
        }
      },
    );
    await reply.future;
  }

  setUp(() async {
    calls.clear();
    available = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'isAvailable' ? available : null;
    });
    await IOSPipHelper.init();
    await nativeEvent({'active': false});
  });

  tearDown(() async {
    await nativeEvent({'active': false});
    IOSPipHelper.dispose();
    await Future<void>.delayed(Duration.zero);
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('capability comes from the main native plugin', () async {
    expect(IOSPipHelper.isAvailable, isTrue);
    available = false;
    await IOSPipHelper.init();
    expect(IOSPipHelper.isAvailable, isFalse);
  });

  test('manual entry passes the active texture and playback state', () async {
    IOSPipHelper.enter(
      123,
      width: 1920,
      height: 1080,
      autoEnter: false,
      state: {
        'isPlaying': true,
        'position': 1250,
        'duration': 90000,
        'speed': 1.5,
      },
    );
    await Future<void>.delayed(Duration.zero);
    final enter = calls.last;
    expect(enter.method, 'enter');
    expect(enter.arguments, {
      'textureId': 123,
      'width': 1920,
      'height': 1080,
      'autoEnter': false,
      'isPlaying': true,
      'position': 1250,
      'duration': 90000,
      'speed': 1.5,
    });
    // A request does not establish that AVKit successfully entered PiP.
    expect(IOSPipHelper.isActive, isFalse);
  });

  test(
    'automatic entry stays synchronized until explicitly disabled',
    () async {
      IOSPipHelper.enter(
        7,
        width: null,
        height: null,
        autoEnter: true,
        state: {'isLive': true},
      );
      expect(IOSPipHelper.needsUpdate, isTrue);
      IOSPipHelper.update({'isPlaying': false, 'position': 0});
      IOSPipHelper.disableAutoEnter();
      await Future<void>.delayed(Duration.zero);
      expect(IOSPipHelper.needsUpdate, isFalse);
      expect(calls.map((call) => call.method), [
        'isAvailable',
        'enter',
        'update',
        'disableAutoEnter',
      ]);
    },
  );

  test(
    'active PiP keeps receiving updates after automatic entry is disabled',
    () async {
      IOSPipHelper.enter(
        9,
        width: 1280,
        height: 720,
        autoEnter: true,
        state: {},
      );
      await nativeEvent({'active': true});
      IOSPipHelper.disableAutoEnter();
      expect(IOSPipHelper.isActive, isTrue);
      expect(IOSPipHelper.needsUpdate, isTrue);
      await nativeEvent({'active': false, 'closed': true});
      expect(IOSPipHelper.isActive, isFalse);
      expect(IOSPipHelper.needsUpdate, isFalse);
    },
  );

  test(
    'disposal clears automatic entry and releases the main native session',
    () async {
      IOSPipHelper.enter(
        10,
        width: 640,
        height: 360,
        autoEnter: true,
        state: {},
      );
      IOSPipHelper.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(IOSPipHelper.needsUpdate, isFalse);
      expect(calls.last.method, 'dispose');
    },
  );
}
