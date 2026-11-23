import 'dart:io';

import 'package:PiliPlus/common/widgets/main_layout.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/pages/main/ios_navigation_host.dart';
import 'package:PiliPlus/utils/ios/native_navigation.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory storage;
  final calls = <MethodCall>[];
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  setUpAll(() async {
    storage = await Directory.systemTemp.createTemp('piliplus-navigation-');
    Hive.init(storage.path);
    GStorage.setting = await Hive.openBox('setting');
    GStorage.historyWord = await Hive.openBox('historyWord');
    await GStorage.setting.putAll({
      SettingBoxKey.enableHotKey: false,
      SettingBoxKey.enableSearchRcmd: false,
      SettingBoxKey.searchSuggestion: false,
      SettingBoxKey.recordSearchHistory: false,
    });
  });

  tearDownAll(() async {
    await Hive.close();
    await storage.delete(recursive: true);
  });

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(IosNavigation.channel, (call) async {
      calls.add(call);
      return call.method == 'update' ? true : null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(IosNavigation.channel, null);
  });

  Future<void> sendNativeEvent(String method, Object? arguments) {
    return messenger.handlePlatformMessage(
      IosNavigation.channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(method, arguments),
      ),
      (_) {},
    );
  }

  Future<void> mount(
    WidgetTester tester, {
    required Widget child,
    GlobalKey<NavigatorState>? navigatorKey,
    String? searchHint,
  }) async {
    final drawerOpen = ValueNotifier(false);
    await tester.pumpWidget(
      GetMaterialApp(
        navigatorKey: navigatorKey,
        navigatorObservers: [iosNavigationRouteObserver],
        getPages: [
          GetPage(
            name: '/searchResult',
            page: () => Material(child: Text(Get.parameters['keyword']!)),
          ),
        ],
        home: Material(
          child: IosNavigationHost(
            destinations: NavigationBarType.values,
            selected: NavigationBarType.home,
            onSelected: (_) {},
            dynamicBadge: null,
            searchHint: searchHint,
            drawerOpen: drawerOpen,
            child: child,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    addTearDown(drawerOpen.dispose);
  }

  testWidgets('only user scrolling sends direction to UIKit', (tester) async {
    final scroll = ScrollController();
    await mount(
      tester,
      child: ListView.builder(
        controller: scroll,
        itemCount: 80,
        itemExtent: 48,
        itemBuilder: (_, index) => Text('video $index'),
      ),
    );
    addTearDown(scroll.dispose);

    Iterable<double> deltas() => calls
        .where((call) => call.method == 'scroll')
        .map((call) => call.arguments as double);

    scroll.jumpTo(240);
    await tester.pumpAndSettle();
    expect(deltas(), isEmpty);

    await tester.drag(find.byType(ListView), const Offset(0, -140));
    await tester.pumpAndSettle();
    expect(
      deltas().fold<double>(0, (sum, delta) => sum + delta),
      greaterThan(24),
    );

    calls.clear();
    await tester.drag(find.byType(ListView), const Offset(0, 140));
    await tester.pumpAndSettle();
    expect(
      deltas().fold<double>(0, (sum, delta) => sum + delta),
      lessThan(-16),
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('only the feed header avoids the iPad window controls', (
    tester,
  ) async {
    var headerLeft = 0.0;
    const content = ValueKey('feed');
    await mount(
      tester,
      child: Builder(
        builder: (context) {
          headerLeft = MainNavigationClearance.headerLeftOf(context);
          return const SizedBox(key: content);
        },
      ),
    );
    final nativeInsets = {'top': 30, 'left': 12, 'right': 0, 'bottom': 72};

    await sendNativeEvent('insets', {
      ...nativeInsets,
      'windowControlsLeft': 48,
    });
    await tester.pump();
    expect(tester.getTopLeft(find.byKey(content)).dx, 12);
    expect(headerLeft, 36);

    await sendNativeEvent('insets', {...nativeInsets, 'windowControlsLeft': 0});
    await tester.pump();
    expect(tester.getTopLeft(find.byKey(content)).dx, 12);
    expect(headerLeft, 0);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a Flutter modal temporarily hides the native overlay', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await mount(tester, child: const SizedBox(), navigatorKey: navigator);

    Iterable<bool> visibility() => calls
        .where((call) => call.method == 'update')
        .map((call) => (call.arguments as Map)['visible'] as bool);

    expect(visibility(), [true]);
    showDialog<void>(
      context: navigator.currentContext!,
      builder: (_) => const AlertDialog(content: Text('Modal')),
    );
    await tester.pumpAndSettle();
    expect(visibility(), [true, false]);

    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(visibility(), [true, false, true]);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('search reserves bottom bar clearance in its scroll content', (
    tester,
  ) async {
    await mount(tester, child: const SizedBox());
    final searchState = calls.firstWhere((call) => call.method == 'update');
    expect((searchState.arguments as Map)['searchHint'], isNull);
    expect((searchState.arguments as Map)['searchPlaceholder'], isNotEmpty);
    await sendNativeEvent('searchStarted', null);
    await sendNativeEvent('insets', {
      'top': 24,
      'left': 0,
      'right': 0,
      'bottom': 80,
      'searching': true,
    });
    await tester.pump();

    final search = find.byType(CustomScrollView);
    expect(tester.getTopLeft(search).dy, 24);
    expect(tester.getBottomLeft(search).dy, 600);
    final clearance = tester.widget<SliverPadding>(
      find.byType(SliverPadding).last,
    );
    expect(clearance.padding, const EdgeInsets.only(bottom: 90));

    tester.view.viewInsets = FakeViewPadding(
      bottom: 220 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.resetViewInsets);
    await sendNativeEvent('insets', {
      'top': 24,
      'left': 0,
      'right': 0,
      'bottom': 280,
      'searching': true,
    });
    await tester.pump();

    expect(tester.getBottomLeft(search).dy, 380);
    expect(
      tester.widget<SliverPadding>(find.byType(SliverPadding).last).padding,
      const EdgeInsets.only(bottom: 70),
    );

    await sendNativeEvent('searchEnded', null);
    await tester.pump();
    expect(search, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'an empty native submission searches the displayed recommendation',
    (tester) async {
      await mount(
        tester,
        child: const SizedBox(),
        searchHint: 'Refreshed recommendation',
      );
      final searchState = calls.firstWhere((call) => call.method == 'update');
      expect(
        (searchState.arguments as Map)['searchHint'],
        'Refreshed recommendation',
      );
      expect(
        (searchState.arguments as Map)['searchPlaceholder'],
        'Refreshed recommendation',
      );

      // UIKit may have opened Search just before it received the refreshed word.
      await sendNativeEvent('searchStarted', 'Displayed recommendation');
      await tester.pump();
      await sendNativeEvent('searchSubmitted', '');
      await tester.pumpAndSettle();

      expect(
        calls.lastWhere((call) => call.method == 'searchText').arguments,
        'Displayed recommendation',
      );
      expect(Get.parameters['keyword'], 'Displayed recommendation');

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
