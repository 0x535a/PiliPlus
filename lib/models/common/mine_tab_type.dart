import 'package:get/get.dart';
import 'package:PiliPlus/models/common/enum_with_label.dart';

enum MineTabType implements EnumWithLabel {
  favorite('common.my_favorites'),
  history('history.record_title'),
  later('video_menu.watch_later'),
  sub('member.my_subscribe');

  static const Set<MineTabType> kDefault = {.favorite};

  @override
  String get label => _labelKey.tr;
  final String _labelKey;

  const MineTabType(this._labelKey);
}
