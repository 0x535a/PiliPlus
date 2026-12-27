import 'dart:async';
import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/main_layout.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/pages/search/view.dart';
import 'package:PiliPlus/utils/ios/native_navigation.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

final iosNavigationRouteObserver = RouteObserver<ModalRoute<dynamic>>();

class IosNavigationHost extends StatefulWidget {
  const IosNavigationHost({
    super.key,
    required this.destinations,
    required this.selected,
    required this.onSelected,
    required this.dynamicBadge,
    required this.searchHint,
    required this.drawerOpen,
    required this.child,
  });

  final List<NavigationBarType> destinations;
  final NavigationBarType selected;
  final ValueChanged<NavigationBarType> onSelected;
  final String? dynamicBadge;
  final String? searchHint;
  final ValueNotifier<bool> drawerOpen;
  final Widget child;

  @override
  State<IosNavigationHost> createState() => _IosNavigationHostState();
}

class _IosNavigationHostState extends State<IosNavigationHost>
    with RouteAware, WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final _feedInsetsAnimation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  ModalRoute<dynamic>? _route;
  EdgeInsets _nativeInsets = EdgeInsets.zero;
  EdgeInsets? _feedInsetsStart;
  bool? _ipadSidebarVisible;
  EdgeInsets _searchInsets = EdgeInsets.zero;
  double _windowControlsLeft = 0;
  IosSearchSession? _search;
  Map<String, Object?>? _sent;
  bool _covered = false;
  Timer? _installRetry;

  BuildContext? _scrollSource;
  double _pendingScroll = 0;
  bool _scrollScheduled = false;

  bool get _visible => !_covered && !widget.drawerOpen.value;

  EdgeInsets get _animatedFeedInsets {
    final start = _feedInsetsStart;
    if (start == null || _feedInsetsAnimation.isCompleted) return _nativeInsets;
    return EdgeInsets.lerp(
      start,
      _nativeInsets,
      Curves.easeInOutCubic.transform(_feedInsetsAnimation.value),
    )!;
  }

  @override
  void initState() {
    super.initState();
    IosNavigation.channel.setMethodCallHandler(_onNativeCall);
    WidgetsBinding.instance.addObserver(this);
    widget.drawerOpen.addListener(_updateNative);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (_route == route) return;
    iosNavigationRouteObserver.unsubscribe(this);
    _route = route;
    if (route != null) {
      _covered = !route.isCurrent;
      iosNavigationRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPushNext() {
    _covered = true;
    _updateNative();
  }

  @override
  void didPopNext() {
    _covered = false;
    _updateNative();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _sent == null) _updateNative();
  }

  @override
  void dispose() {
    _installRetry?.cancel();
    _feedInsetsAnimation.dispose();
    widget.drawerOpen.removeListener(_updateNative);
    iosNavigationRouteObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    IosNavigation.channel.setMethodCallHandler(null);
    IosNavigation.send('update', {'visible': false});
    super.dispose();
  }

  Future<void> _onNativeCall(MethodCall call) async {
    if (!mounted) return;
    switch (call.method) {
      case 'selected':
        if (!_visible) return;
        final id = call.arguments as String;
        for (final destination in widget.destinations) {
          if (destination.name == id) {
            widget.onSelected(destination);
            break;
          }
        }
      case 'searchStarted':
        if (_visible && _search == null) {
          setState(() {
            _scrollSource = null;
            _pendingScroll = 0;
            _feedInsetsAnimation.stop();
            _feedInsetsStart = null;
            _searchInsets = _nativeInsets;
            _search = IosSearchSession(call.arguments as String?);
          });
        }
      case 'searchChanged':
        _search?.receiveText(call.arguments as String);
      case 'searchSubmitted':
        _search?.receiveText(call.arguments as String, submit: true);
      case 'searchEnded':
        if (_search != null) setState(() => _search = null);
      case 'insets':
        final args = call.arguments as Map;
        final insets = EdgeInsets.fromLTRB(
          (args['left'] as num).toDouble(),
          (args['top'] as num).toDouble(),
          (args['right'] as num).toDouble(),
          (args['bottom'] as num).toDouble(),
        );
        final windowControlsLeft =
            (args['windowControlsLeft'] as num?)?.toDouble() ?? 0;
        final searching = args['searching'] == true;
        final ipadSidebarVisible = args['ipadSidebarVisible'] as bool?;
        if (_windowControlsLeft == windowControlsLeft &&
            (searching
                ? _searchInsets == insets
                : _nativeInsets == insets &&
                      _ipadSidebarVisible == ipadSidebarVisible)) {
          return;
        }
        setState(() {
          _windowControlsLeft = windowControlsLeft;
          if (searching) {
            _searchInsets = insets;
          } else {
            _updateFeedInsets(insets, ipadSidebarVisible);
          }
        });
    }
  }

  void _updateFeedInsets(EdgeInsets insets, bool? ipadSidebarVisible) {
    final placementChanged = _ipadSidebarVisible != ipadSidebarVisible;
    // UIKit only reports a sidebar placement for a regular-width iPad.
    final animate =
        _ipadSidebarVisible != null &&
        ipadSidebarVisible != null &&
        _visible &&
        _search == null &&
        !MediaQuery.disableAnimationsOf(context) &&
        (placementChanged || _feedInsetsAnimation.isAnimating);
    if (animate) {
      if (placementChanged || _nativeInsets != insets) {
        // Continue from the current geometry if UIKit reports another layout.
        _feedInsetsStart = _animatedFeedInsets;
        _feedInsetsAnimation.forward(from: 0);
      }
    } else {
      _feedInsetsAnimation.stop();
      _feedInsetsStart = null;
    }
    _nativeInsets = insets;
    _ipadSidebarVisible = ipadSidebarVisible;
  }

  Map<String, Object?> _state(ColorScheme colors) {
    return {
      'items': [
        for (final destination in widget.destinations)
          {
            'id': destination.name,
            'title': destination.label,
            'symbol': switch (destination) {
              .home => 'house',
              .dynamics => 'play.circle',
              .mine => 'person.crop.circle',
            },
            if (destination == .dynamics && widget.dynamicBadge != null)
              'badge': widget.dynamicBadge,
          },
      ],
      'selected': widget.selected.name,
      'visible': _visible,
      'dark': colors.brightness == .dark,
      'tint': colors.primary.toARGB32(),
      'searchHint': widget.searchHint,
      'searchPlaceholder': widget.searchHint ?? 'search.search'.tr,
    };
  }

  void _updateNative() {
    if (!mounted) return;
    final state = _state(ColorScheme.of(context));
    final previous = _sent;
    if (previous != null &&
        state.entries.every((entry) {
          if (entry.key == 'items') return true;
          return previous[entry.key] == entry.value;
        }) &&
        _sameItems(previous['items'] as List, state['items'] as List)) {
      return;
    }
    if (!_visible) {
      _scrollSource = null;
      _pendingScroll = 0;
    }
    _sent = state;
    unawaited(_sendState(state));
  }

  bool _sameItems(List previous, List next) {
    if (previous.length != next.length) return false;
    for (var index = 0; index < previous.length; index++) {
      if (!mapEquals(previous[index] as Map, next[index] as Map)) return false;
    }
    return true;
  }

  Future<void> _sendState(Map<String, Object?> state) async {
    final installed = await IosNavigation.channel.invokeMethod<bool>(
      'update',
      state,
    );
    if (!mounted || !identical(state, _sent) || installed == true) return;
    _sent = null;
    if (_visible) {
      _installRetry?.cancel();
      _installRetry = Timer(const Duration(milliseconds: 160), _updateNative);
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (!_visible ||
        _search != null ||
        notification.metrics.axis != .vertical) {
      return false;
    }

    if (notification is ScrollUpdateNotification) {
      final metrics = notification.metrics;
      final reportedDelta = notification.scrollDelta ?? 0;
      if (notification.dragDetails != null) {
        _scrollSource = notification.context;
      }
      if (_scrollSource == null || _scrollSource != notification.context) {
        return false;
      }
      final delta =
          reportedDelta < 0 &&
              notification.dragDetails != null &&
              metrics.pixels < metrics.minScrollExtent
          ? reportedDelta
          : metrics.pixels.clamp(
                  metrics.minScrollExtent,
                  metrics.maxScrollExtent,
                ) -
                (metrics.pixels - reportedDelta).clamp(
                  metrics.minScrollExtent,
                  metrics.maxScrollExtent,
                );
      _queueScroll(delta);
    } else if (notification is OverscrollNotification &&
        notification.dragDetails != null &&
        notification.overscroll < 0) {
      _queueScroll(notification.overscroll);
    } else if (notification is ScrollEndNotification &&
        notification.context == _scrollSource) {
      _scrollSource = null;
    }
    return false;
  }

  void _queueScroll(double delta) {
    if (delta == 0) return;
    _pendingScroll += delta * Pref.uiScale;
    if (_scrollScheduled) return;
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollScheduled = false;
      final scroll = _pendingScroll;
      _pendingScroll = 0;
      if (mounted && _visible && _search == null && scroll != 0) {
        IosNavigation.send('scroll', scroll);
      }
    });
  }

  @override
  void didUpdateWidget(covariant IosNavigationHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      _scrollSource = null;
      _pendingScroll = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateNative());
    final safe = MediaQuery.viewPaddingOf(context);
    final native = _nativeInsets / Pref.uiScale;
    EdgeInsets contentInsets(EdgeInsets insets) => EdgeInsets.fromLTRB(
      math.max(safe.left, insets.left),
      math.max(safe.top, insets.top),
      math.max(safe.right, insets.right),
      0,
    );
    final search = _search;
    final searchInsets = _searchInsets / Pref.uiScale;
    final keyboardBottom = MediaQuery.viewInsetsOf(context).bottom;

    return Stack(
      fit: .expand,
      children: [
        Offstage(
          offstage: search != null,
          child: TickerMode(
            enabled: search == null,
            child: AnimatedBuilder(
              animation: _feedInsetsAnimation,
              child: widget.child,
              builder: (context, child) {
                final feedInsets = contentInsets(
                  MediaQuery.disableAnimationsOf(context)
                      ? native
                      : _animatedFeedInsets / Pref.uiScale,
                );
                return Padding(
                  padding: feedInsets,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _onScroll,
                    child: MainNavigationClearance(
                      bottom: math.max(safe.bottom, native.bottom),
                      headerLeft: math.max(
                        0,
                        _windowControlsLeft / Pref.uiScale - feedInsets.left,
                      ),
                      child: child!,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        if (search != null)
          Padding(
            padding: contentInsets(searchInsets).copyWith(
              bottom: keyboardBottom,
            ),
            child: SearchPage(
              key: ObjectKey(search),
              nativeSearch: search,
              nativeBottomClearance: math.max(
                0,
                math.max(safe.bottom, searchInsets.bottom) - keyboardBottom,
              ),
            ),
          ),
      ],
    );
  }
}
