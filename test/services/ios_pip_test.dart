import 'dart:async';

import 'package:PiliPlus/utils/pip/pili_ios_pip.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.piliplus/ios_pip');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  Future<void> nativeCall(String method, Map<String, Object?> values) {
    final done = Completer<void>();
    messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall(method, values)),
      (reply) {
        try {
          const StandardMethodCodec().decodeEnvelope(reply!);
          done.complete();
        } catch (error, stack) {
          done.completeError(error, stack);
        }
      },
    );
    return done.future;
  }

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'arms native automatic entry without requesting an immediate start',
    () async {
      final pip = PiliIosPip(
        handle: 42,
        onAction: (_, _) async {},
        onError: fail,
      );
      addTearDown(pip.dispose);
      await pip.configure(
        automatic: true,
        eligible: true,
        playing: true,
        live: false,
        continueInBackground: false,
        position: const Duration(milliseconds: 1250),
        duration: const Duration(seconds: 90),
        speed: 1.5,
      );
      expect(calls.map((call) => call.method), ['configure']);
      expect(calls.single.arguments, {
        'handle': '42',
        'automatic': true,
        'eligible': true,
        'playing': true,
        'live': false,
        'continueInBackground': false,
        'position': 1.25,
        'duration': 90.0,
        'speed': 1.5,
      });
      expect(await pip.start(), isTrue);
      expect(calls.last.method, 'start');
    },
  );

  test(
    'native commands reach the matching player and await completion',
    () async {
      final completed = Completer<void>();
      final actions = <String>[];
      final pip = PiliIosPip(
        handle: 43,
        onAction: (action, values) async {
          actions.add(action);
          expect(values['seconds'], 10.0);
          await completed.future;
        },
        onError: fail,
      );
      addTearDown(pip.dispose);
      var replied = false;
      final pending = nativeCall('action', {
        'handle': '43',
        'action': 'skip',
        'seconds': 10.0,
      }).then((_) => replied = true);
      await Future<void>.delayed(Duration.zero);
      expect(actions, ['skip']);
      expect(replied, isFalse);
      completed.complete();
      await pending;
      expect(replied, isTrue);
    },
  );

  test(
    'active state comes from native callbacks, not a start request',
    () async {
      final pip = PiliIosPip(
        handle: 44,
        onAction: (_, _) async {},
        onError: fail,
      );
      addTearDown(pip.dispose);
      await pip.start();
      expect(pip.active, isFalse);
      await nativeCall('event', {
        'handle': '44',
        'event': 'state',
        'active': true,
        'starting': false,
        'possible': true,
      });
      expect(pip.active, isTrue);
      expect(pip.possible, isTrue);
    },
  );

  test(
    'disposed player ignores delayed AVKit commands and stops native writes',
    () async {
      final pip = PiliIosPip(
        handle: 45,
        onAction: (_, _) async => fail('stale command'),
        onError: fail,
      )..dispose();
      await nativeCall('action', {'handle': '45', 'action': 'play'});
      expect(await pip.start(), isFalse);
      expect(calls, isEmpty);
    },
  );
}
