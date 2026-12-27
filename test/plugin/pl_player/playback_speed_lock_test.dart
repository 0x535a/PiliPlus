import 'dart:io';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/playback_speed_indicator.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PlPlayerController controller;
  final pointer = Object();
  final keyboard = Object();

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus-speed-test-');
    Hive.init(tempDir.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.video = await Hive.openBox('video');
    Request();
    Request.dio.interceptors
      ..clear()
      ..add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.resolve(
              Response(
                requestOptions: options,
                data: {
                  'code': 0,
                  'data': {'b_3': 'test-buvid3', 'b_4': 'test-buvid4'},
                },
              ),
            );
          },
        ),
      );
    controller = PlPlayerController.getInstance();
  });

  setUp(() async {
    controller.playerStatus = PlayerStatus.playing;
    await controller.setPlaybackSpeed(1.0);
  });

  tearDownAll(() async {
    Request.dio.close(force: true);
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  test('temporary speed only starts while playing at normal speed', () async {
    await controller.setPlaybackSpeed(0.5);
    await controller.startLongPressSpeed(pointer);
    controller.updateLongPressSpeedLock(pointer, 80);
    await controller.endLongPressSpeed(pointer);
    expect(controller.playbackSpeed, 0.5);
    expect(controller.speedLockProgress, 0.0);

    controller.playerStatus = PlayerStatus.paused;
    await controller.setPlaybackSpeed(1.0);
    await controller.startLongPressSpeed(pointer);
    expect(controller.playbackSpeed, 1.0);
    expect(controller.playerStatus, PlayerStatus.paused);
  });

  test('holding the video resets manually selected speeds', () async {
    for (final speed in [0.5, 2.0]) {
      await controller.setPlaybackSpeed(speed);
      expect(controller.canHandleSpeedLongPress, isTrue);

      await controller.handleSpeedLongPress(pointer);
      expect(controller.playbackSpeed, 1.0);

      controller.updateLongPressSpeedLock(pointer, 80);
      await controller.endLongPressSpeed(pointer);
      expect(controller.playbackSpeed, 1.0);
      expect(controller.speedLockProgress, 0.0);
    }
  });

  test('holding the video while paused keeps the selected speed', () async {
    controller.playerStatus = PlayerStatus.paused;
    await controller.setPlaybackSpeed(2.0);
    expect(controller.canHandleSpeedLongPress, isFalse);

    await controller.handleSpeedLongPress(pointer);
    expect(controller.playbackSpeed, 2.0);
    expect(controller.playerStatus, PlayerStatus.paused);
  });

  test('partial progress follows the drag and clears on release', () async {
    await controller.startLongPressSpeed(pointer);
    expect(controller.playbackSpeed, 3.0);

    controller.updateLongPressSpeedLock(pointer, 40);
    expect(controller.speedLockProgress, 0.5);
    controller.updateLongPressSpeedLock(pointer, 20);
    expect(controller.speedLockProgress, 0.25);
    controller.updateLongPressSpeedLock(pointer, -12);
    expect(controller.speedLockProgress, 0.0);

    controller.updateLongPressSpeedLock(pointer, 79);
    await controller.endLongPressSpeed(keyboard);
    expect(controller.playbackSpeed, 3.0);

    await controller.endLongPressSpeed(pointer);
    expect(controller.playbackSpeed, 1.0);
    expect(controller.speedLockProgress, 0.0);
  });

  test(
    'reaching the threshold keeps the speed and ring until changed',
    () async {
      await controller.startLongPressSpeed(pointer);
      controller
        ..updateLongPressSpeedLock(pointer, 80)
        ..updateLongPressSpeedLock(pointer, 20);
      await controller.endLongPressSpeed(pointer);
      expect(controller.playbackSpeed, 3.0);
      expect(controller.speedLockProgress, 1.0);
      expect(controller.canStartLongPressSpeed, isFalse);

      controller.playerStatus = PlayerStatus.paused;
      await controller.setPlaybackSpeed(3.0);
      expect(controller.playbackSpeed, 3.0);
      expect(controller.speedLockProgress, 0.0);

      await controller.setPlaybackSpeed(1.0);
      expect(controller.playerStatus, PlayerStatus.paused);
    },
  );

  test('a quick release and manual changes apply in order', () async {
    final start = controller.startLongPressSpeed(pointer);
    final release = controller.endLongPressSpeed(pointer);
    await Future.wait([start, release]);
    expect(controller.playbackSpeed, 1.0);

    final restart = controller.startLongPressSpeed(pointer);
    final change = controller.setPlaybackSpeed(1.5);
    await controller.endLongPressSpeed(pointer);
    await Future.wait([restart, change]);
    expect(controller.playbackSpeed, 1.5);
    expect(controller.speedLockProgress, 0.0);
  });

  testWidgets(
    'the lock indicator fades one second after reaching the threshold',
    (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: Obx(
              () => PlaybackSpeedIndicator(
                speed: controller.playbackSpeed,
                lockProgress: controller.speedLockProgress,
                visible: controller.showPlaybackSpeedIndicator,
                onReset: () => controller.setPlaybackSpeed(1.0),
              ),
            ),
          ),
        ),
      );
      await controller.handleSpeedLongPress(pointer);
      controller.updateLongPressSpeedLock(pointer, 80);
      await tester.pump();

      final label = find.text('3x');
      final ring = find.byType(CircularProgressIndicator);
      await tester.pump(const Duration(milliseconds: 999));
      expect(controller.showPlaybackSpeedIndicator, isTrue);
      expect(label, findsOneWidget);
      expect(tester.widget<CircularProgressIndicator>(ring).value, 1.0);

      await tester.pump(const Duration(milliseconds: 1));
      expect(controller.showPlaybackSpeedIndicator, isFalse);
      await tester.pump();
      expect(label, findsOneWidget);
      expect(ring, findsOneWidget);
      expect(
        tester.widget<AnimatedSwitcher>(find.byType(AnimatedSwitcher)).duration,
        const Duration(milliseconds: 150),
      );

      await tester.pump(const Duration(milliseconds: 149));
      expect(label, findsOneWidget);
      expect(ring, findsOneWidget);

      await tester.pumpAndSettle();
      expect(label, findsNothing);
      expect(ring, findsNothing);
      expect(controller.playbackSpeed, 3.0);

      await controller.endLongPressSpeed(pointer);
      expect(controller.playbackSpeed, 3.0);
      expect(controller.showPlaybackSpeedIndicator, isFalse);

      await controller.handleSpeedLongPress(pointer);
      expect(controller.playbackSpeed, 1.0);
      expect(controller.speedLockProgress, 0.0);
    },
  );

  testWidgets(
    'manually selecting the same speed restores a persistent indicator',
    (
      tester,
    ) async {
      for (final delay in [
        const Duration(milliseconds: 500),
        const Duration(seconds: 1),
      ]) {
        await controller.setPlaybackSpeed(1.0);
        await controller.handleSpeedLongPress(pointer);
        controller.updateLongPressSpeedLock(pointer, 80);
        await tester.pump(delay);

        await controller.setPlaybackSpeed(3.0);
        await tester.pump(const Duration(seconds: 2));
        expect(controller.showPlaybackSpeedIndicator, isTrue);
        expect(controller.speedLockProgress, 0.0);
      }
    },
  );

  test(
    'only entering, locking and holding to reset give light feedback',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final feedback = <Object?>[];
      const lightImpact = 'HapticFeedbackType.lightImpact';
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          feedback.add(call.arguments);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      await controller.setPlaybackSpeed(2.0);
      await controller.setPlaybackSpeed(1.0);
      expect(feedback, isEmpty);

      await controller.handleSpeedLongPress(pointer);
      expect(feedback, [lightImpact]);

      controller.updateLongPressSpeedLock(pointer, 79);
      await controller.endLongPressSpeed(pointer);
      expect(feedback, [lightImpact]);

      await controller.handleSpeedLongPress(pointer);
      expect(feedback, [lightImpact, lightImpact]);

      controller.updateLongPressSpeedLock(pointer, 80);
      expect(feedback, [lightImpact, lightImpact, lightImpact]);

      controller
        ..updateLongPressSpeedLock(pointer, 100)
        ..updateLongPressSpeedLock(pointer, 20);
      await controller.endLongPressSpeed(pointer);
      expect(feedback, hasLength(3));
      expect(controller.playbackSpeed, 3.0);
      expect(controller.speedLockProgress, 1.0);

      await controller.handleSpeedLongPress(pointer);
      expect(feedback, List.filled(4, lightImpact));
      expect(controller.playbackSpeed, 1.0);
      expect(controller.speedLockProgress, 0.0);

      await controller.endLongPressSpeed(pointer);
      expect(feedback, hasLength(4));
    },
  );
}
