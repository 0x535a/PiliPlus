import 'dart:io';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/pages/rcmd/controller.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _RcmdController extends RcmdController {
  @override
  Future<LoadingState> customGetData() async => Success([rcmdSource.name]);
}

void main() {
  late Directory temp;

  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('piliplus-rcmd-migration-');
    Hive.init(temp.path);
    GStorage.setting = await Hive.openBox('setting');
  });
  setUp(() => GStorage.setting.clear());
  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });

  test('fresh installs and legacy App settings keep the App source', () async {
    expect(Pref.rcmdSource, RcmdSource.app);
    await GStorage.setting.put(SettingBoxKey.appRcmd, true);
    expect(Pref.rcmdSource, RcmdSource.app);
  });

  test('legacy Web settings keep the Web source', () async {
    await GStorage.setting.put(SettingBoxKey.appRcmd, false);
    expect(Pref.rcmdSource, RcmdSource.web);
  });

  test('saved source takes precedence over the legacy setting', () async {
    await GStorage.setting.put(SettingBoxKey.appRcmd, true);
    await GStorage.setting.put(
      SettingBoxKey.rcmdSource,
      RcmdSource.desktop.index,
    );
    expect(Pref.rcmdSource, RcmdSource.desktop);
  });

  test('unknown source indexes fall back to the legacy preference', () async {
    await GStorage.setting.put(SettingBoxKey.appRcmd, false);
    for (final index in [-1, RcmdSource.values.length, 999]) {
      await GStorage.setting.put(SettingBoxKey.rcmdSource, index);
      expect(Pref.rcmdSource, RcmdSource.web);
    }
  });

  test(
    'switching sources clears old cards even with refresh history enabled',
    () async {
      final controller = _RcmdController()..enableSaveLastData = true;
      addTearDown(controller.onClose);
      await controller.onRefresh();
      expect(controller.loadingState.value.data, ['app']);

      controller.rcmdSource = RcmdSource.desktop;
      await controller.onReload();
      expect(controller.loadingState.value.data, ['desktop']);
    },
  );
}
