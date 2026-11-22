import 'dart:io';

import 'package:PiliPlus/i18n/i18n.dart';
import 'package:PiliPlus/i18n/strings/zh_cn.dart';
import 'package:PiliPlus/models/common/language_type.dart';
import 'package:PiliPlus/models/common/mine_tab_type.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/pages/common/dyn/common_dyn_page.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;

void main() {
  final parameter = RegExp(r'@[A-Za-z_][A-Za-z0-9_]*');
  Set<String> params(String value) =>
      parameter.allMatches(value).map((match) => match[0]!).toSet();

  test('all locales cover the same keys and interpolation parameters', () {
    final locales = I18n().keys;
    expect(
      locales.keys.toSet(),
      LanguageType.values
          .map((language) => language.locale)
          .nonNulls
          .map((locale) => locale.toString())
          .toSet(),
    );
    for (final MapEntry(key: name, value: messages) in locales.entries) {
      expect(messages.keys.toSet(), zhCN.keys.toSet(), reason: name);
      for (final key in zhCN.keys) {
        final message = messages[key]!;
        expect(message.trim(), isNotEmpty, reason: '$name: $key');
        expect(params(message), params(zhCN[key]!), reason: '$name: $key');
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

  test('weekdays and compact counts use the current app locale', () {
    Get.addTranslations(I18n().keys);
    addTearDown(Get.clearTranslations);
    addTearDown(() => Get.locale = null);

    final examples = {
      const Locale('zh', 'CN'): ('周一', '1.2亿'),
      const Locale('en', 'US'): ('Mon', '123M'),
      const Locale('ja', 'JP'): ('月曜', '1.2億'),
    };
    for (final MapEntry(key: locale, value: (monday, count))
        in examples.entries) {
      Get.locale = locale;
      expect('pgc.weekday_1'.tr, monday);
      for (var day = 2; day <= 7; day++) {
        final key = 'pgc.weekday_$day';
        expect(key.tr, isNot(key), reason: '$locale: $key');
      }
      expect(NumUtils.numFormat(123456789), count);
    }
  });

  testWidgets('startup and system locale updates show translated labels', (
    tester,
  ) async {
    final platform = tester.binding.platformDispatcher;
    addTearDown(platform.clearLocalesTestValue);
    addTearDown(Get.clearTranslations);
    addTearDown(() => Get.locale = null);

    platform.localesTestValue = const [Locale('fr', 'FR'), Locale('en', 'GB')];
    Locale? preference;
    const key = 'home.login_tooltip';
    await tester.pumpWidget(
      GetMaterialApp(
        translations: I18n(),
        locale: I18n.resolveLocale(preference),
        localeListResolutionCallback: (_, _) =>
            Get.locale = I18n.resolveLocale(preference),
        supportedLocales: I18n.supportedLocales,
        fallbackLocale: I18n.fallbackLocale,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(builder: (_) => Text(key.tr)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(I18n().keys['en_US']![key]!), findsOneWidget);

    platform.localesTestValue = const [Locale('ja', 'JP')];
    await tester.pumpAndSettle();
    expect(find.text(I18n().keys['ja_JP']![key]!), findsOneWidget);

    preference = const Locale('en', 'US');
    final update = Get.updateLocale(I18n.resolveLocale(preference));
    await tester.pumpAndSettle();
    await update;
    platform.localesTestValue = const [Locale('zh', 'TW')];
    await tester.pumpAndSettle();
    expect(find.text(I18n().keys['en_US']![key]!), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
