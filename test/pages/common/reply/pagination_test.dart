import 'dart:io';

import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart';
import 'package:PiliPlus/grpc/bilibili/pagination.pb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/common/reply/reply_controller.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _Replies extends ReplyController<MainListReply> {
  final responses = <MainListReply>[];
  final requestedOffsets = <String?>[];

  @override
  int get oid => 1;
  @override
  int get replyType => 1;
  @override
  dynamic get sourceId => null;

  @override
  Future<LoadingState<MainListReply>> customGetData() async {
    requestedOffsets.add(nextOffset);
    return Success(responses.removeAt(0));
  }

  @override
  List<ReplyInfo> getDataList(MainListReply response) => response.replies;
}

MainListReply _page(
  String offset, {
  bool end = false,
  List<int> ids = const [],
}) => MainListReply(
  cursor: CursorReply(isEnd: end),
  paginationReply: FeedPaginationReply(nextOffset: offset),
  subjectControl: SubjectControl(count: Int64(20), upMid: Int64(7)),
  replies: ids.map((id) => ReplyInfo(id: Int64(id))),
);

void main() {
  late Directory temp;
  late _Replies controller;

  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('piliplus-reply-pagination-');
    Hive.init(temp.path);
    GStorage.setting = await Hive.openBox('setting');
  });
  setUp(() {
    controller = _Replies()..onInit();
  });
  tearDown(() => controller.onClose());
  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });

  test('an empty page with a next offset still allows loading more', () async {
    controller.responses.addAll([
      _page('next'),
      _page('last', ids: [42]),
    ]);
    await controller.queryData();
    expect(controller.isEnd, isFalse);
    await controller.onLoadMore();
    expect(controller.requestedOffsets, [null, 'next']);
    expect(controller.loadingState.value.data!.single.id, Int64(42));
  });

  test('cursor end or empty offset stops subsequent requests', () async {
    for (final response in [
      _page('unused', end: true),
      _page(''),
    ]) {
      controller.responses.add(response);
      await controller.onRefresh();
      expect(controller.isEnd, isTrue);
      final requests = controller.requestedOffsets.length;
      await controller.onLoadMore();
      expect(controller.requestedOffsets, hasLength(requests));
    }
  });

  test(
    'refresh after reaching the end starts without the old offset',
    () async {
      controller.responses.addAll([
        _page('old', end: true),
        _page('fresh', ids: [43]),
      ]);
      await controller.queryData();
      await controller.onRefresh();
      expect(controller.requestedOffsets, [null, null]);
      expect(controller.isEnd, isFalse);
      expect(controller.nextOffset, 'fresh');
      expect(controller.loadingState.value.data!.single.id, Int64(43));
    },
  );
}
