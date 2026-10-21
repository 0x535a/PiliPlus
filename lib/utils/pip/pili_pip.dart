import 'dart:io' show Platform;

import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/pip/pili_ios_pip.dart';
import 'package:PiliPlus/utils/platform_utils.dart';

abstract final class PiliPip {
  static Future<bool> isSupported() async {
    if (Platform.isIOS) return PiliIosPip.isSupported();
    if (Platform.isAndroid || PlatformUtils.isDesktop) {
      return true;
    }
    return false;
  }

  static Future<bool> enter({
    required bool autoEnter,
    required int? width,
    required int? height,
    required bool isLive,
    required bool isPlaying,
  }) async {
    if (Platform.isAndroid) {
      PageUtils.enterPip(
        autoEnter: autoEnter,
        width: width,
        height: height,
        isLive: isLive,
        isPlaying: isPlaying,
      );
      return true;
    }

    return false;
  }
}
