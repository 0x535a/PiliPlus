import 'package:get/get.dart';
import 'package:PiliPlus/models/video/play/url.dart';

part 'audio_quality.dart';
part 'live_quality.dart';
part 'video_quality.dart';

sealed class BaseQuality {
  final int code;
  final String _description;

  const BaseQuality(this.code, this._description);

  BaseQuality.fromId(this.code) : _description = code.toString();

  String get desc => _descriptionKeys[_description]?.tr ?? _description;

  static const _descriptionKeys = {
    '杜比': 'enum.live_quality.dolby',
    '4K 原画': 'enum.live_quality.origin4k',
    '4K': 'enum.live_quality.super4k',
    '2K': 'enum.live_quality.super2k',
    '原画': 'enum.live_quality.origin',
    '蓝光': 'enum.live_quality.blu_ray',
    '超清': 'enum.live_quality.super_hd',
    '高清': 'enum.live_quality.smooth',
    '流畅': 'enum.live_quality.fluent',
    'Hi-Res无损': 'enum.audio_quality.hi_res',
    '杜比全景声': 'enum.audio_quality.dolby',
    '8K 超高清': 'enum.video_quality.super8k',
    '杜比视界': 'enum.video_quality.dolby_vision',
    'HDR 真彩': 'enum.video_quality.hdr',
    '4K 超高清': 'enum.video_quality.super4k',
    '1080P 60帧': 'enum.video_quality.high1080_60',
    '1080P 高码率': 'enum.video_quality.high1080_plus',
    '1080P 高清': 'enum.video_quality.high1080',
    '720P 60帧': 'enum.video_quality.high720_60',
    '720P 准高清': 'enum.video_quality.high720',
    '480P 标清': 'enum.video_quality.clear480',
    '360P 流畅': 'enum.video_quality.fluent360',
    '240P 极速': 'enum.video_quality.speed240',
    '智能修复': 'enum.video_quality.smart_repair',
  };

  @override
  String toString() => 'code: $code, desc: $desc';

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is BaseQuality && other.runtimeType == runtimeType) {
      return code == other.code;
    }
    return false;
  }

  @override
  int get hashCode => code.hashCode;
}
