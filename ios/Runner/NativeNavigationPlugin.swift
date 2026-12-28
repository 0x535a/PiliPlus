import Flutter
import UIKit

final class NativeNavigationPlugin: NSObject, FlutterPlugin {
  private let channel: FlutterMethodChannel
  private var host: AnyObject?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.example.piliplus/navigation",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(NativeNavigationPlugin(channel: channel), channel: channel)
  }

  private init(channel: FlutterMethodChannel) {
    self.channel = channel
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "isSupported" {
      if #available(iOS 26.0, *) {
        result(true)
      } else {
        result(false)
      }
      return
    }

    guard #available(iOS 26.0, *) else {
      result(FlutterMethodNotImplemented)
      return
    }
    switch call.method {
    case "update":
      guard let state = call.arguments as? [String: Any] else {
        result(false)
        return
      }
      if host == nil, state["visible"] as? Bool == true {
        if let flutter = Self.flutterController {
          let navigation = NativeNavigationController(channel: channel)
          navigation.install(over: flutter)
          host = navigation
        }
      }
      let navigation = host as? NativeNavigationController
      navigation?.apply(state)
      result(navigation != nil)
    case "scroll":
      if let delta = call.arguments as? Double {
        (host as? NativeNavigationController)?.scroll(by: delta)
      }
      result(nil)
    case "searchText":
      if let text = call.arguments as? String {
        (host as? NativeNavigationController)?.setSearchText(text)
      }
      result(nil)
    case "searchFocus":
      (host as? NativeNavigationController)?.focusSearch()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static var flutterController: FlutterViewController? {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
    let window = windows.first { $0.isKeyWindow && $0.rootViewController is FlutterViewController }
      ?? windows.first { $0.rootViewController is FlutterViewController }
    return window?.rootViewController as? FlutterViewController
  }
}

@available(iOS 26.0, *)
private final class NativeNavigationController: UITabBarController,
  UITabBarControllerDelegate, UISearchControllerDelegate, UISearchResultsUpdating {
  private struct Item: Equatable {
    let id: String
    let title: String
    let symbol: String
    let badge: String?

    init?(_ spec: [String: Any]) {
      guard let id = spec["id"] as? String,
        let title = spec["title"] as? String,
        let symbol = spec["symbol"] as? String else { return nil }
      self.id = id
      self.title = title
      self.symbol = symbol
      badge = spec["badge"] as? String
    }

    func matchesTab(_ other: Item) -> Bool {
      id == other.id && title == other.title && symbol == other.symbol
    }
  }

  private let channel: FlutterMethodChannel
  private let overlay = NavigationOverlayView()
  private let searchController = UISearchController(searchResultsController: nil)
  private var searchPlaceholder: String?
  private var recommendedSearch: String?
  private var searchNavigation: UINavigationController?
  private var searchTab: UISearchTab?
  private var items: [Item] = []
  private var activeID: String?
  private var searching = false
  private var applying = false
  private var compacted = false
  private var scrollDistance = 0.0
  private var lastInsets: UIEdgeInsets?
  private var lastInsetsWereForSearch = false
  private var lastWindowControlsLeft: CGFloat = 0
  private var lastIpadSidebarVisible: Bool?
  private var pendingInsetsReport = false

  init(channel: FlutterMethodChannel) {
    self.channel = channel
    super.init(nibName: nil, bundle: nil)
    view.backgroundColor = .clear
    view.isOpaque = false
    delegate = self
    mode = .tabSidebar
    registerForTraitChanges([UITraitHorizontalSizeClass.self]) {
      (navigation: NativeNavigationController, _: UITraitCollection) in
      if navigation.traitCollection.horizontalSizeClass != .compact {
        navigation.setCompacted(false, animated: false)
      }
    }
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(searchKeyboardFrameChanged),
      name: UIResponder.keyboardDidChangeFrameNotification,
      object: nil
    )
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func install(over flutter: FlutterViewController) {
    flutter.addChild(self)
    flutter.view.addSubview(overlay)
    view.backgroundColor = .clear
    view.isOpaque = false
    overlay.addSubview(view)
    overlay.translatesAutoresizingMaskIntoConstraints = false
    view.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      overlay.leadingAnchor.constraint(equalTo: flutter.view.leadingAnchor),
      overlay.trailingAnchor.constraint(equalTo: flutter.view.trailingAnchor),
      overlay.topAnchor.constraint(equalTo: flutter.view.topAnchor),
      overlay.bottomAnchor.constraint(equalTo: flutter.view.bottomAnchor),
      view.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
      view.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
      view.topAnchor.constraint(equalTo: overlay.topAnchor),
      view.bottomAnchor.constraint(equalTo: overlay.bottomAnchor),
    ])
    overlay.navigationView = view
    overlay.onLayout = { [weak self] in self?.reportInsetsSoon() }
    overlay.isHidden = true
    didMove(toParent: flutter)
  }

  func apply(_ state: [String: Any]) {
    applying = true
    defer { applying = false }

    if let dark = state["dark"] as? Bool {
      let style: UIUserInterfaceStyle = dark ? .dark : .light
      if overrideUserInterfaceStyle != style {
        overrideUserInterfaceStyle = style
        searchController.overrideUserInterfaceStyle = style
      }
    }
    if let tint = state["tint"] as? UInt32 {
      view.tintColor = UIColor(
        red: CGFloat((tint >> 16) & 255) / 255,
        green: CGFloat((tint >> 8) & 255) / 255,
        blue: CGFloat(tint & 255) / 255,
        alpha: 1
      )
    }
    if let placeholder = state["searchPlaceholder"] as? String {
      searchPlaceholder = placeholder
      recommendedSearch = state["searchHint"] as? String
      if !searching { updateSearchPrompt() }
    }

    if let specs = state["items"] as? [[String: Any]] {
      let nextItems = specs.compactMap(Item.init)
      if nextItems.count != items.count || !zip(nextItems, items).allSatisfy({
        $0.matchesTab($1)
      }) {
        installTabs(nextItems)
      }
      items = nextItems
      updateTabBadges(visibleIdentifiers: compactTabIdentifiers)
    }

    if let id = state["selected"] as? String {
      if activeID != id {
        setCompacted(false, animated: false)
        if searching {
          finishSearch()
          searchController.isActive = false
        }
      }
      activeID = id
      if !searching, let target = tabs.first(where: { $0.identifier == id }) {
        if selectedTab !== target { selectedTab = target }
      }
    }
    if let visible = state["visible"] as? Bool {
      let wasHidden = overlay.isHidden
      overlay.isHidden = !visible
      if !visible {
        lastInsets = nil
        searchController.searchBar.searchTextField.resignFirstResponder()
      } else if wasHidden, searching, !searchController.isActive {
        searchController.isActive = true
      }
    }
    reportInsetsSoon()
  }

  private func installTabs(_ specs: [Item]) {
    let destinations = specs.map { item in
      let tab = UITab(
        title: item.title,
        image: UIImage(systemName: item.symbol),
        identifier: item.id
      ) { _ in NavigationTabContent() }
      tab.allowsHiding = false
      tab.preferredPlacement = .fixed
      return tab
    }

    let search = searchTab ?? makeSearchTab()
    let wasSearching = searching
    tabs = destinations + [search]
    if wasSearching {
      selectedTab = search
    }
  }

  private func makeSearchTab() -> UISearchTab {
    searchController.delegate = self
    searchController.searchResultsUpdater = self
    searchController.obscuresBackgroundDuringPresentation = false
    searchController.hidesNavigationBarDuringPresentation = false
    searchController.searchBar.searchTextField.addTarget(
      self, action: #selector(submitSearch), for: .editingDidEndOnExit
    )

    let tab = UISearchTab { [weak self] _ in
      let content = NavigationTabContent()
      content.definesPresentationContext = true
      content.navigationItem.searchController = self?.searchController
      content.navigationItem.hidesSearchBarWhenScrolling = false
      content.onLayout = { [weak self] in self?.reportInsetsSoon() }
      let navigation = UINavigationController(rootViewController: content)
      navigation.view.backgroundColor = .clear
      self?.searchNavigation = navigation
      return navigation
    }
    tab.automaticallyActivatesSearch = true
    tab.allowsHiding = false
    searchTab = tab
    return tab
  }

  func scroll(by delta: Double) {
    guard !searching, !overlay.isHidden, delta.isFinite,
      traitCollection.horizontalSizeClass == .compact, items.count > 1 else { return }

    // ScrollViews in Flutter do not produce a UIKit scroll gesture. Use the
    // system's compact tab layout for the same two states, retaining search.
    scrollDistance = compacted ? min(0, scrollDistance + delta) : max(0, scrollDistance + delta)
    if compacted, scrollDistance <= -16 {
      setCompacted(false, animated: true)
    } else if !compacted, scrollDistance >= 24 {
      setCompacted(true, animated: true)
    }
  }

  private func setCompacted(_ compact: Bool, animated: Bool) {
    scrollDistance = 0
    guard compact != compacted else { return }
    compacted = compact
    let identifiers: [String]?
    if compact, let activeID, let searchTab {
      identifiers = [activeID, searchTab.identifier]
    } else {
      identifiers = nil
    }
    if compact {
      // Clear badges before UIKit animates their tabs out of the bar.
      UIView.performWithoutAnimation {
        updateTabBadges(visibleIdentifiers: identifiers)
        view.layoutIfNeeded()
      }
    }
    let update = {
      self.compactTabIdentifiers = identifiers
      if !compact { self.updateTabBadges(visibleIdentifiers: nil) }
      self.view.layoutIfNeeded()
    }
    if animated && !UIAccessibility.isReduceMotionEnabled {
      UIView.animate(
        withDuration: 0.25,
        delay: 0,
        options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseInOut],
        animations: update
      )
    } else {
      update()
    }
  }

  private func updateTabBadges(visibleIdentifiers: [String]?) {
    for (tab, item) in zip(tabs, items) {
      let badge = visibleIdentifiers?.contains(tab.identifier) == false ? nil : item.badge
      if tab.badgeValue != badge { tab.badgeValue = badge }
    }
  }

  func setSearchText(_ text: String) {
    if searching, searchController.searchBar.text != text {
      searchController.searchBar.text = text
    }
  }

  func focusSearch() {
    DispatchQueue.main.async { [weak self] in
      guard let self, searching, !overlay.isHidden else { return }
      searchController.searchBar.searchTextField.becomeFirstResponder()
    }
  }

  func tabBarController(
    _ tabBarController: UITabBarController,
    didSelectTab tab: UITab,
    previousTab: UITab?
  ) {
    guard !applying else { return }
    if tab === searchTab {
      beginSearch()
      if traitCollection.horizontalSizeClass == .regular {
        // On iPad the regular tab layout can select Search without activating
        // its navigation-bar field. Focus it on the next layout pass.
        DispatchQueue.main.async { [weak self] in
          guard let self, searching, !overlay.isHidden, selectedTab === searchTab else { return }
          if !searchController.isActive { searchController.isActive = true }
          searchController.searchBar.searchTextField.becomeFirstResponder()
        }
      }
    } else if searching {
      // UIKit may restore the previous tab before the search delegate finishes.
      finishSearch()
      if tab.identifier != activeID {
        channel.invokeMethod("selected", arguments: tab.identifier)
      }
    } else if compacted && tab.identifier == activeID {
      setCompacted(false, animated: true)
    } else if previousTab !== searchTab {
      channel.invokeMethod("selected", arguments: tab.identifier)
    }
  }

  func willPresentSearchController(_ searchController: UISearchController) {
    beginSearch()
    reportInsetsSoon()
  }

  func didPresentSearchController(_ searchController: UISearchController) {
    reportInsetsSoon()
  }

  func didDismissSearchController(_ searchController: UISearchController) {
    guard !overlay.isHidden else { return }
    finishSearch()
    DispatchQueue.main.async { [weak self] in
      guard let self, !searching, selectedTab === searchTab,
        let target = tabs.first(where: { $0.identifier == self.activeID }) else { return }
      selectedTab = target
    }
  }

  private func updateSearchPrompt() {
    let bar = searchController.searchBar
    if bar.placeholder != searchPlaceholder { bar.placeholder = searchPlaceholder }
    let requiresInput = recommendedSearch == nil
    if bar.enablesReturnKeyAutomatically != requiresInput {
      bar.enablesReturnKeyAutomatically = requiresInput
    }
  }

  private func beginSearch() {
    guard !searching else { return }
    updateSearchPrompt()
    searching = true
    // Send the exact recommendation visible for this activation. A background
    // refresh takes effect after this search session finishes.
    channel.invokeMethod("searchStarted", arguments: recommendedSearch)
    reportInsetsSoon()
  }

  private func finishSearch() {
    guard searching else { return }
    searching = false
    searchController.searchBar.text = nil
    updateSearchPrompt()
    channel.invokeMethod("searchEnded", arguments: nil)
    reportInsetsSoon()
  }

  func updateSearchResults(for searchController: UISearchController) {
    if searching {
      channel.invokeMethod("searchChanged", arguments: searchController.searchBar.text ?? "")
    }
  }

  @objc private func submitSearch() {
    if searching {
      channel.invokeMethod("searchSubmitted", arguments: searchController.searchBar.text ?? "")
    }
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    reportInsetsSoon()
  }

  @objc private func searchKeyboardFrameChanged() {
    if searching { reportInsetsSoon() }
  }

  private func reportInsetsSoon() {
    guard !pendingInsetsReport else { return }
    pendingInsetsReport = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      pendingInsetsReport = false
      reportInsets()
    }
  }

  private func reportInsets() {
    guard !overlay.isHidden else { return }
    let bounds = view.bounds
    let content = contentLayoutGuide.layoutFrame
    guard !bounds.isEmpty, !content.isEmpty else { return }

    var top = max(0, content.minY - bounds.minY)
    var bottom = max(0, bounds.maxY - content.maxY)
    if searching {
      let navigationBar = searchNavigation.flatMap { visibleFrame(of: $0.navigationBar) }
      let searchField = visibleFrame(of: searchController.searchBar.searchTextField)
      if traitCollection.horizontalSizeClass == .compact || traitCollection.userInterfaceIdiom == .phone {
        // The compact search tab places its field by the keyboard. Its hosting
        // navigation bar can still be laid out at the top with nothing to show.
        top = view.safeAreaInsets.top
        if let tabFrame = visibleFrame(of: tabBar), tabFrame.midY >= bounds.midY {
          bottom = max(bottom, bounds.maxY - tabFrame.minY)
        }
        if let searchField, searchField.midY >= (navigationBar?.maxY ?? top) {
          bottom = max(bottom, bounds.maxY - searchField.minY)
        }
      } else if let searchField, searchField.midY < bounds.midY {
        top = max(top, searchField.maxY, navigationBar?.maxY ?? 0)
      }
    }
    let insets = UIEdgeInsets(
      top: top,
      left: max(0, content.minX - bounds.minX),
      bottom: bottom,
      right: max(0, bounds.maxX - content.maxX)
    )
    let windowControlsLeft = windowControlsLeftInset()
    let ipadSidebarVisible: Bool? = traitCollection.userInterfaceIdiom == .pad
      && traitCollection.horizontalSizeClass == .regular ? !sidebar.isHidden : nil
    overlay.searchContentFrame = searching ? bounds.inset(by: insets) : nil
    guard insets != lastInsets || searching != lastInsetsWereForSearch
      || windowControlsLeft != lastWindowControlsLeft
      || ipadSidebarVisible != lastIpadSidebarVisible else { return }
    lastInsets = insets
    lastInsetsWereForSearch = searching
    lastWindowControlsLeft = windowControlsLeft
    lastIpadSidebarVisible = ipadSidebarVisible
    var arguments: [String: Any] = [
      "top": Double(insets.top),
      "left": Double(insets.left),
      "bottom": Double(insets.bottom),
      "right": Double(insets.right),
      "searching": searching,
      "windowControlsLeft": Double(windowControlsLeft),
    ]
    if let ipadSidebarVisible { arguments["ipadSidebarVisible"] = ipadSidebarVisible }
    channel.invokeMethod("insets", arguments: arguments)
  }

  private func windowControlsLeftInset() -> CGFloat {
    guard traitCollection.userInterfaceIdiom == .pad,
      traitCollection.horizontalSizeClass == .compact else { return 0 }
    let adapted = overlay.edgeInsets(for: .safeArea(cornerAdaptation: .horizontal)).left
    return adapted > overlay.safeAreaInsets.left ? adapted : 0
  }

  private func visibleFrame(of chrome: UIView) -> CGRect? {
    guard let window = view.window, let chromeWindow = chrome.window else { return nil }
    var ancestor: UIView? = chrome
    while let current = ancestor {
      guard !current.isHidden, current.alpha > 0.01 else { return nil }
      ancestor = current.superview
    }
    let frameInWindow = chrome.convert(chrome.bounds, to: chromeWindow)
    let frame = window.convert(frameInWindow, from: chromeWindow)
    let visible = view.convert(frame, from: window).intersection(view.bounds)
    return visible.isEmpty ? nil : visible
  }
}

@available(iOS 26.0, *)
private final class NavigationTabContent: UIViewController {
  var onLayout: (() -> Void)?

  override func loadView() {
    let content = NavigationContentView()
    content.backgroundColor = .clear
    content.isOpaque = false
    view = content
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    onLayout?()
  }
}

private final class NavigationContentView: UIView {}

private final class NavigationOverlayView: UIView {
  weak var navigationView: UIView?
  var searchContentFrame: CGRect?
  var onLayout: (() -> Void)?

  override func layoutSubviews() {
    super.layoutSubviews()
    onLayout?()
  }

  override func safeAreaInsetsDidChange() {
    super.safeAreaInsetsDidChange()
    onLayout?()
  }

  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    guard let hit = super.hitTest(point, with: event), hit !== self,
      hit !== navigationView else { return nil }
    var placeholder = false
    var node: UIView? = hit
    while let current = node, current !== self {
      // UIKit can move the search field and its Cancel button outside the
      // measured bar while the keyboard is up. Keep actual controls tappable.
      if current is UIControl || current.accessibilityTraits.contains(.button) { return hit }
      if current is NavigationContentView { placeholder = true }
      node = current.superview
    }
    if placeholder || searchContentFrame?.contains(point) == true { return nil }
    return hit
  }
}
