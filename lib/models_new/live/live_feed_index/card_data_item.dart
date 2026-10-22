import 'package:get/get.dart';
import 'package:PiliPlus/models_new/live/live_feed_index/card_data_list_item.dart';

class CardDataItem {
  final List<CardLiveItem>? list;
  final ExtraInfo? extraInfo;

  const CardDataItem({
    this.list,
    this.extraInfo,
  });

  factory CardDataItem.fromJson(Map<String, dynamic> json) => CardDataItem(
    list: (json['list'] as List<dynamic>?)
        ?.map((e) => CardLiveItem.fromJson(e as Map<String, dynamic>))
        .toList(),
    extraInfo: json['extra_info'] == null
        ? null
        : ExtraInfo.fromJson(json['extra_info'] as Map<String, dynamic>),
  );

  static CardDataItem get kAreaEntrance => CardDataItem(
    list: [
      CardLiveItem(
        areaV2Id: 0,
        areaV2ParentId: 0,
        title: 'live.area.popular'.tr,
      ),
      CardLiveItem(
        areaV2Id: 0,
        areaV2ParentId: 9,
        title: 'live.area.virtual'.tr,
      ),
      CardLiveItem(
        areaV2Id: 0,
        areaV2ParentId: 14,
        title: 'live.area.chat'.tr,
      ),
      CardLiveItem(
        areaV2Id: 145,
        areaV2ParentId: 1,
        title: 'live.area.beauty'.tr,
      ),
      CardLiveItem(
        areaV2Id: 0,
        areaV2ParentId: 1,
        title: 'enum.rank.ent'.tr,
      ),
      CardLiveItem(
        areaV2Id: 86,
        areaV2ParentId: 2,
        title: 'live.area.lol'.tr,
      ),
      CardLiveItem(
        areaV2Id: 35,
        areaV2ParentId: 3,
        title: 'live.area.hok'.tr,
      ),
      CardLiveItem(
        areaV2Id: 0,
        areaV2ParentId: 5,
        title: 'live.area.radio'.tr,
      ),
      const CardLiveItem(
        areaV2Id: 89,
        areaV2ParentId: 2,
        title: 'CS2',
      ),
      CardLiveItem(
        areaV2Id: 0,
        areaV2ParentId: 15,
        title: 'live.area.interactive'.tr,
      ),
      CardLiveItem(
        areaV2Id: 0,
        areaV2ParentId: 6,
        title: 'live.area.single_player'.tr,
      ),
      CardLiveItem(
        areaV2Id: 21,
        areaV2ParentId: 1,
        title: 'live.area.singing'.tr,
      ),
      CardLiveItem(
        areaV2Id: 301000,
        areaV2ParentId: 301,
        title: 'live.area.play_for_me'.tr,
      ),
      CardLiveItem(
        areaV2Id: 1013,
        areaV2ParentId: 1,
        title: 'live.area.group'.tr,
      ),
    ],
  );
}

class ExtraInfo {
  int? totalCount;

  ExtraInfo.fromJson(Map<String, dynamic> json) {
    totalCount = json['total_count'];
  }
}
