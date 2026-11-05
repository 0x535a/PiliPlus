import 'dart:io';

import 'package:PiliPlus/i18n/i18n.dart';
import 'package:PiliPlus/i18n/strings/en_us.dart';
import 'package:PiliPlus/i18n/strings/ja_jp.dart';
import 'package:PiliPlus/i18n/strings/zh_cn.dart';
import 'package:PiliPlus/models/common/mine_tab_type.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/pages/common/dyn/common_dyn_page.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  final parameter = RegExp(r'@[A-Za-z_][A-Za-z0-9_]*');
  Set<String> params(String value) =>
      parameter.allMatches(value).map((match) => match[0]!).toSet();

  test('all locales cover the same keys and interpolation parameters', () {
    for (final locale in [enUS, jaJP]) {
      expect(locale.keys.toSet(), zhCN.keys.toSet());
      for (final key in zhCN.keys) {
        expect(params(locale[key]!), params(zhCN[key]!), reason: key);
      }
    }
  });

  test('literal translation calls reference an existing key', () {
    final translated = RegExp(
      r"""(['"])([^'"\r\n]+)\1\s*\.\s*tr(?:Params|Plural)?\b""",
    );
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      final path = file.path.replaceAll('\\', '/');
      if (!path.endsWith('.dart') || path.contains('i18n/strings/')) continue;
      for (final match in translated.allMatches(file.readAsStringSync())) {
        final key = match[2]!;
        if (key.contains(r'$')) continue;
        expect(zhCN.containsKey(key), isTrue, reason: '$path: $key');
      }
    }
  });

  test('constant quality and new tab labels follow locale changes', () {
    Get.addTranslations(I18n().keys);
    addTearDown(Get.clearTranslations);
    addTearDown(() => Get.locale = null);
    const quality = VideoQuality.super8k;
    for (final locale in [
      const Locale('en', 'US'),
      const Locale('ja', 'JP'),
      const Locale('zh', 'CN'),
    ]) {
      Get.locale = locale;
      final messages = I18n().keys[locale.toString()]!;
      expect(quality.desc, messages['enum.video_quality.super8k']);
      expect(DynType.repost.label, messages['common.repost']);
      expect(DynType.reply.label, messages['dyn.tab_reply']);
      expect(
        SegmentType.jumpscare.title,
        messages['enum.sb_segment.jumpscare.title'],
      );
      expect(
        SegmentType.jumpscare.shortTitle,
        messages['enum.sb_segment.jumpscare.short'],
      );
      expect(
        SegmentType.jumpscare.description,
        messages['enum.sb_segment.jumpscare.desc'],
      );
      expect(
        'setting.style.column_widths'.trParams({
          'var0': '100',
          'var1': '200',
          'var2': '300',
        }),
        contains('100dp'),
      );

      expect(AudioQuality.hiRes.desc, messages['enum.audio_quality.hi_res']);
      expect(MineTabType.later.label, messages['video_menu.watch_later']);
      for (final source in RcmdSource.values) {
        expect(source.label, messages['enum.rcmd_source.${source.name}']);
        expect(
          'setting.recommend.source_changed'.trParams({'source': source.label}),
          contains(source.label),
        );
      }
      expect(
        VideoQuality.superResolution.shortDesc,
        messages['enum.video_quality.smart_repair'],
      );
    }
    expect(VideoQuality.fromCode(99999).desc, '99999');
    expect(const LiveQuality(12345, 'Server quality').desc, 'Server quality');
  });
}
