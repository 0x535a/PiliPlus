import 'dart:io';
import 'dart:math' as math;

import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/floating_navigation_bar.dart';
import 'package:PiliPlus/common/widgets/flutter/pop_scope.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/main_layout.dart';
import 'package:PiliPlus/common/widgets/route_aware_mixin.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/pages/dynamics/view.dart';
import 'package:PiliPlus/pages/home/view.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/main/ios_navigation_host.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/desktop/tray_controller.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/ios/native_navigation.dart';
import 'package:PiliPlus/utils/mobile_observer.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi;

class MainApp extends StatefulWidget {
  const MainApp({super.key});

  @override
  State<MainApp> createState() => _MainAppState();
}

class _MainAppState extends PopScopeState<MainApp>
    with RouteAware, RouteAwareMixin, WidgetsBindingObserver {
  final _mainController = Get.put(MainController());
  final _drawerOpen = ValueNotifier(false);
  late EdgeInsets _padding;
  late ColorScheme _colorScheme;
  Brightness? _brightness;

  @override
  bool get initCanPop => false;

  @override
  void initState() {
    super.initState();
    addObserverMobile(this);
    if (Platform.isMacOS) {
      HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    }
    if (PlatformUtils.isDesktop) {
      WindowController.instance.init();
      TrayController.instance.init();
    }
    if (!Platform.isMacOS) {
      PiliScheme.init();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _padding = MediaQuery.viewPaddingOf(context);
    _colorScheme = ColorScheme.of(context);
    final brightness = _colorScheme.brightness;
    NetworkImgLayer.reduce =
        NetworkImgLayer.reduceLuxColor != null && brightness.isDark;
    if (PlatformUtils.isDesktop) {
      if (_brightness != brightness) {
        _brightness = brightness;
        nativeapi.Application.instance.setBrightness(
          brightness == .dark ? .dark : .light,
        );
      }
    }
    if (IosNavigation.isAvailable) {
      _mainController.useBottomNav = false;
    } else if (!_mainController.useSideBar) {
      _mainController.useBottomNav = MediaQuery.isPortraitOf(context);
    }
  }

  @override
  void didPopNext() {
    addObserverMobile(this);
    _mainController
      ..checkUnreadDynamic()
      ..checkDefaultSearch(true)
      ..checkUnread(_mainController.useBottomNav);
    super.didPopNext();
  }

  @override
  void didPushNext() {
    removeObserverMobile(this);
    super.didPushNext();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _mainController
        ..checkUnreadDynamic()
        ..checkDefaultSearch(true)
        ..checkUnread(_mainController.useBottomNav);
    }
  }

  @override
  void dispose() {
    if (Platform.isMacOS) {
      HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    }
    if (PlatformUtils.isDesktop) {
      WindowController.instance.dispose();
      TrayController.instance.dispose();
    }
    removeObserverMobile(this);
    PiliScheme.listener?.cancel();
    _drawerOpen.dispose();
    GStorage.close();
    super.dispose();
  }

  bool _handleKeyEvent(KeyEvent event) {
    return event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.keyR &&
        HardwareKeyboard.instance.isMetaPressed &&
        _mainController.refreshRecommendations();
  }

  @pragma('vm:prefer-inline')
  static void _onBack() {
    if (Platform.isAndroid) {
      AndroidHelper.back();
    }
  }

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (_mainController.directExitOnBack) {
      _onBack();
    } else {
      if (_mainController.selectedIndex.value != 0) {
        _mainController
          ..setIndex(0)
          ..barOffset?.value = 0.0
          ..showBottomBar?.value = true
          ..setSearchBar();
      } else {
        _onBack();
      }
    }
  }

  Widget? get _bottomNav {
    Widget? bottomNav;
    if (_mainController.navigationBars.length > 1) {
      if (_mainController.floatingNavBar) {
        bottomNav = Obx(
          () => FloatingNavigationBar(
            onDestinationSelected: _mainController.setIndex,
            selectedIndex: _mainController.selectedIndex.value,
            destinations: _mainController.navigationBars
                .map(
                  (e) => FloatingNavigationDestination(
                    label: e.label,
                    icon: _buildIcon(type: e),
                    selectedIcon: _buildIcon(type: e, selected: true),
                  ),
                )
                .toList(),
          ),
        );
      } else if (_mainController.enableMYBar) {
        bottomNav = Obx(
          () => NavigationBar(
            maintainBottomViewPadding: true,
            onDestinationSelected: _mainController.setIndex,
            selectedIndex: _mainController.selectedIndex.value,
            destinations: _mainController.navigationBars
                .map(
                  (e) => NavigationDestination(
                    label: e.label,
                    icon: _buildIcon(type: e),
                    selectedIcon: _buildIcon(type: e, selected: true),
                  ),
                )
                .toList(),
          ),
        );
      } else {
        bottomNav = Obx(
          () => BottomNavigationBar(
            currentIndex: _mainController.selectedIndex.value,
            onTap: _mainController.setIndex,
            iconSize: 16,
            selectedFontSize: 12,
            unselectedFontSize: 12,
            type: .fixed,
            items: _mainController.navigationBars
                .map(
                  (e) => BottomNavigationBarItem(
                    label: e.label,
                    icon: _buildIcon(type: e),
                    activeIcon: _buildIcon(type: e, selected: true),
                  ),
                )
                .toList(),
          ),
        );
      }

      if (_mainController.hideBottomBar) {
        if (_mainController.barOffset case final barOffset?) {
          return Obx(
            () => FractionalTranslation(
              translation: Offset(
                0.0,
                barOffset.value / Style.topBarHeight,
              ),
              child: bottomNav,
            ),
          );
        }
        if (_mainController.showBottomBar case final showBottomBar?) {
          return Obx(
            () => AnimatedSlide(
              curve: Curves.easeInOutCubicEmphasized,
              duration: const Duration(milliseconds: 500),
              offset: Offset(0, showBottomBar.value ? 0 : 1),
              child: bottomNav,
            ),
          );
        }
      }
    }

    return bottomNav;
  }

  Widget _sideBar() {
    if (_mainController.navigationBars.length > 1) {
      if (MediaQuery.isTabletOf(context) && _mainController.optTabletNav) {
        return Obx(_tabletSideBar);
      }
      return Obx(
        () => NavigationRail(
          groupAlignment: 0,
          minWidth: 80,
          scrollable: true,
          labelType: _mainController.hideSideBarLabel ? .none : .selected,
          leading: userAndSearchVertical(),
          backgroundColor: Colors.transparent,
          onDestinationSelected: _mainController.setIndex,
          selectedIndex: _mainController.selectedIndex.value,
          destinations: _mainController.navigationBars
              .map(
                (e) => NavigationRailDestination(
                  label: SizedBox(
                    width: 64,
                    child: Text(
                      e.label,
                      maxLines: 2,
                      overflow: .ellipsis,
                      textAlign: .center,
                    ),
                  ),
                  icon: _buildIcon(type: e),
                  selectedIcon: _buildIcon(type: e, selected: true),
                ),
              )
              .toList(),
        ),
      );
    }
    return Container(
      width: 80,
      margin: .only(top: 12 + _padding.top, left: _padding.left),
      child: userAndSearchVertical(),
    );
  }

  Widget _tabletSideBar() {
    final theme = Theme.of(context);
    final drawerTheme = NavigationDrawerTheme.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    const tilePadding = EdgeInsets.symmetric(vertical: 5, horizontal: 12);
    var labelWidth = 0.0;
    var iconWidth = 24.0;

    // Reserve space for either state so selecting a destination cannot resize it.
    for (final states in [
      <WidgetState>{},
      <WidgetState>{.selected},
    ]) {
      final labelStyle =
          drawerTheme.labelTextStyle?.resolve(states) ??
          theme.textTheme.labelLarge!;
      iconWidth = math.max(
        iconWidth,
        drawerTheme.iconTheme?.resolve(states)?.size ?? 24,
      );
      for (final destination in _mainController.navigationBars) {
        final painter = TextPainter(
          text: TextSpan(text: destination.label, style: labelStyle),
          textScaler: textScaler,
          textDirection: textDirection,
          maxLines: 1,
        )..layout();
        labelWidth = math.max(labelWidth, painter.width.ceilToDouble());
        painter.dispose();
      }
    }

    // NavigationDrawer's row has a 16px inset and a 12px icon/label gap.
    final horizontalSpace = tilePadding.horizontal + 16 + iconWidth + 12 + 16;
    final maxWidth = math.min(240.0, MediaQuery.sizeOf(context).width * 0.35);
    final width = _mainController.hideSideBarLabel
        ? 80.0
        : (labelWidth + horizontalSpace).clamp(130.0, maxWidth);
    final destinationsHeight =
        ((drawerTheme.tileHeight ?? 56) + tilePadding.vertical) *
        _mainController.navigationBars.length;

    return SizedBox(
      width: width + _padding.left,
      child: SafeArea(
        right: false,
        child: CustomMultiChildLayout(
          delegate: _TabletSideBarLayout(),
          children: [
            LayoutId(
              id: _TabletSideBarSlot.header,
              child: Padding(
                padding: const .only(top: 25),
                child: userAndSearchVertical(),
              ),
            ),
            LayoutId(
              id: _TabletSideBarSlot.destinations,
              child: SizedBox(
                height: destinationsHeight,
                child: MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  removeBottom: true,
                  removeLeft: true,
                  removeRight: true,
                  child: DrawerTheme(
                    data: DrawerThemeData(width: width),
                    child: NavigationDrawer(
                      backgroundColor: Colors.transparent,
                      onDestinationSelected: _mainController.setIndex,
                      selectedIndex: _mainController.selectedIndex.value,
                      tilePadding: tilePadding,
                      indicatorShape: const RoundedRectangleBorder(
                        borderRadius: .all(.circular(16)),
                      ),
                      children: _mainController.navigationBars
                          .map(
                            (e) => NavigationDrawerDestination(
                              label: _mainController.hideSideBarLabel
                                  ? Semantics(
                                      label: e.label,
                                      child: const SizedBox.shrink(),
                                    )
                                  : Tooltip(
                                      message: e.label,
                                      excludeFromSemantics: true,
                                      child: SizedBox(
                                        width: width - horizontalSpace,
                                        child: Text(
                                          e.label,
                                          maxLines: 1,
                                          overflow: .ellipsis,
                                        ),
                                      ),
                                    ),
                              icon: _buildIcon(type: e),
                              selectedIcon: _buildIcon(type: e, selected: true),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final useIosNavigation = IosNavigation.isAvailable;
    final pages = _mainController.navigationBars.map((destination) {
      return switch (destination) {
        .home when useIosNavigation => const HomePage(useIosNavigation: true),
        .dynamics when useIosNavigation => DynamicsPage(
          useIosNavigation: true,
          onDrawerChanged: (open) => _drawerOpen.value = open,
        ),
        _ => destination.page,
      };
    }).toList();
    Widget child;
    if (_mainController.mainTabBarView) {
      child = TabBarView(
        controller: _mainController.controller,
        physics: const NeverScrollableScrollPhysics(),
        scrollDirection: _mainController.useBottomNav || useIosNavigation
            ? .horizontal
            : .vertical,
        children: pages,
      );
    } else {
      child = PageView(
        controller: _mainController.controller,
        physics: const NeverScrollableScrollPhysics(),
        children: pages,
      );
    }

    child = useIosNavigation
        ? _withIosNavigation(child)
        : _withFlutterNavigation(child);

    if (PlatformUtils.isMobile) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarBrightness: _colorScheme.brightness,
          statusBarIconBrightness: _colorScheme.brightness.reverse,
          systemStatusBarContrastEnforced: false,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: _colorScheme.brightness.reverse,
        ),
        child: child,
      );
    }

    return child;
  }

  Widget _withIosNavigation(Widget child) {
    return Material(
      child: Obx(() {
        final destinations = _mainController.navigationBars;
        final dynCount = _mainController.dynCount.value;
        final badge = dynCount <= 0
            ? null
            : switch (_mainController.dynamicBadgeMode) {
                .hidden => null,
                .point => '',
                .number => dynCount.toString(),
              };
        final defaultSearch =
            _mainController.homeController.defaultSearch.value;
        return IosNavigationHost(
          destinations: destinations,
          selected: destinations[_mainController.selectedIndex.value],
          onSelected: (type) =>
              _mainController.setIndex(destinations.indexOf(type)),
          dynamicBadge: badge,
          searchHint:
              _mainController.homeController.enableSearchWord &&
                  defaultSearch.isNotEmpty
              ? defaultSearch
              : null,
          drawerOpen: _drawerOpen,
          child: child,
        );
      }),
    );
  }

  Widget _withFlutterNavigation(Widget child) {
    Widget? sideBar;
    Widget? bottomNav;
    final EdgeInsets padding;
    if (_mainController.useBottomNav) {
      bottomNav = _bottomNav;
      if (bottomNav != null) {
        bottomNav = MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: bottomNav,
        );
      }
      padding = _padding.copyWith(bottom: 0);
    } else {
      sideBar = DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            right: BorderSide(
              color: _colorScheme.outline.withValues(alpha: 0.06),
            ),
          ),
        ),
        child: _sideBar(),
      );
      padding = .only(top: _padding.top, right: _padding.right);
    }

    return Material(
      child: MainLayout(
        sideBar: sideBar,
        bottomNav: bottomNav,
        body: Padding(padding: padding, child: child),
      ),
    );
  }

  Widget _buildIcon({required NavigationBarType type, bool selected = false}) {
    final icon = selected ? type.selectIcon : type.icon;
    return type == .dynamics
        ? Obx(
            () {
              final dynCount = _mainController.dynCount.value;
              return Badge(
                isLabelVisible: dynCount > 0,
                label: _mainController.dynamicBadgeMode == .number
                    ? Text(dynCount.toString())
                    : null,
                padding: const .symmetric(horizontal: 6),
                child: icon,
              );
            },
          )
        : icon;
  }

  Widget userAndSearchVertical() {
    return Column(
      mainAxisSize: .min,
      children: [
        userAvatar(colorScheme: _colorScheme, mainController: _mainController),
        const SizedBox(height: 8),
        msgBadge(_mainController),
        IconButton(
          tooltip: 'common.search'.tr,
          icon: Icon(
            Icons.search_outlined,
            semanticLabel: 'common.search'.tr,
          ),
          onPressed: () => Get.toNamed('/search'),
        ),
      ],
    );
  }
}

enum _TabletSideBarSlot { header, destinations }

class _TabletSideBarLayout extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    final header = layoutChild(
      _TabletSideBarSlot.header,
      BoxConstraints.loose(size),
    );
    positionChild(
      _TabletSideBarSlot.header,
      Offset((size.width - header.width) / 2, 0),
    );

    final minimumTop = header.height + 16;
    final destinations = layoutChild(
      _TabletSideBarSlot.destinations,
      BoxConstraints(
        minWidth: size.width,
        maxWidth: size.width,
        maxHeight: math.max(0, size.height - minimumTop),
      ),
    );
    positionChild(
      _TabletSideBarSlot.destinations,
      Offset(0, math.max(minimumTop, (size.height - destinations.height) / 2)),
    );
  }

  @override
  bool shouldRelayout(_TabletSideBarLayout oldDelegate) => false;
}
