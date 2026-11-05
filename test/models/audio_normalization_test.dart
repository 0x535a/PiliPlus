import 'dart:io';

import 'package:PiliPlus/models/common/audio_normalization.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

class _Player implements Player {
  final filters = <String>[];
  final volumes = <double>[];

  @override
  void setProperty(String property, String value) {
    expect(property, 'af');
    filters.add(value);
  }

  @override
  Future<void> setVolume(double volume, {bool synchronized = true}) async {
    volumes.add(volume);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _VolumeController with AudioNormalizationMixin {}

class _LimiterController extends _VolumeController {
  @override
  bool get useVolumeLimiter => true;
}

void main() {
  test(
    'Apple amplification, mute and restore leave backend filters untouched',
    () async {
      final controller = _VolumeController();
      final player = _Player();
      for (final volume in [0.8, 2.0, 0.0, 2.0, 1.0, 3.0]) {
        await controller.setVolumeCapped(player, volume);
      }
      expect(player.filters, isEmpty);
      expect(player.volumes, [80, 200, 0, 200, 100, 300]);
    },
    skip: !Platform.isIOS && !Platform.isMacOS,
  );

  test(
    'Apple replacement players retain direct volume without alimiter',
    () async {
      final controller = _VolumeController();
      final first = _Player();
      final second = _Player();
      await controller.setVolumeCapped(first, 2);
      await controller.setVolumeCapped(second, 2);
      expect(first.filters, isEmpty);
      expect(second.filters, isEmpty);
      expect(first.volumes, [200]);
      expect(second.volumes, [200]);
    },
    skip: !Platform.isIOS && !Platform.isMacOS,
  );

  test('supported platforms cap boost and remove it on mute/restore', () async {
    final controller = _LimiterController();
    final player = _Player();
    await controller.setVolumeCapped(player, 3);
    final boost = player.filters.last;
    expect(boost, startsWith('alimiter='));
    expect(player.volumes.last, 100);
    await controller.setVolumeCapped(player, 0);
    expect(player.filters.last, isEmpty);
    expect(player.volumes.last, 0);
    await controller.setVolumeCapped(player, 3);
    expect(player.filters.last, boost);
    expect(player.volumes.last, 100);
    await controller.setVolumeCapped(player, 0.5);
    expect(player.filters.last, isEmpty);
    expect(player.volumes.last, 50);
  });

  test('replacement players receive the same limiter gain', () async {
    final controller = _LimiterController();
    final first = _Player();
    final second = _Player();
    await controller.setVolumeCapped(first, 2);
    await controller.setVolumeCapped(second, 2);
    expect(second.filters, first.filters);
    expect(second.volumes, [100]);
    await controller.setVolumeCapped(second, 2);
    expect(second.filters, hasLength(1));
  });
}
