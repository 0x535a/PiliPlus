import 'dart:io';

import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/pages/main/ios_navigation_host.dart';
import 'package:PiliPlus/utils/ios/native_navigation.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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

  Future<void> mount(
    WidgetTester tester, {
    required Widget child,
    GlobalKey<NavigatorState>? navigatorKey,
  }) async {
    final drawerOpen = ValueNotifier(false);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        navigatorObservers: [iosNavigationRouteObserver],
        home: Material(
          child: IosNavigationHost(
            destinations: NavigationBarType.values,
            selected: NavigationBarType.home,
            onSelected: (_) {},
            dynamicBadge: null,
            searchHint: null,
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
}
