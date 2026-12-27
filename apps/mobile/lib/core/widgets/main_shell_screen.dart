import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/verification/widgets/verification_session_prompt.dart';
import '../constants/armsphere_asset_resolver.dart';
import '../constants/asset_paths.dart';
import '../providers/dependency_providers.dart';
import '../security/admin_permissions.dart';
import '../theme/app_theme.dart';
import '../widgets/crystal_slash_painter.dart';
import '../motion/armsphere_motion.dart';
import '../widgets/crystal_toast.dart';
import '../widgets/hybrid_cradle_dock_painter.dart';

/// Dimensions and footprint metrics for the floating bottom navigation dock.
const double kFloatingDockHeight = 64.0;
const double kFloatingDockBottomMargin = 12.0;

/// Total vertical height of the floating dock including its bottom margin (76.0 dp).
const double kFloatingDockTotalHeight =
    kFloatingDockHeight + kFloatingDockBottomMargin;

/// Compact global AppBar toolbar height (`~10dp` tighter than `56dp`) while
/// remaining strictly inside `SafeArea(top: true)` below the system status bar.
const double kCompactToolbarHeight = 46.0;

/// Compact dual-line AppBar toolbar height when a concise subtitle is shown.
const double kCompactDualLineToolbarHeight = 52.0;

/// App-level route observer so root screens inside [MainShellScreen] (such as
/// [CommunityFeedScreen]) reliably tear down media via [RouteAware] when
/// child routes or modals are pushed over them.
final RouteObserver<ModalRoute<dynamic>> appRouteObserver =
    RouteObserver<ModalRoute<dynamic>>();

/// Calculates dynamic bottom clearance for scrollable views inside or outside [MainShellScreen].
///
/// If inside the shell: returns `kFloatingDockTotalHeight + safeArea.bottom + additionalPadding`.
/// If outside the shell: returns `safeArea.bottom + additionalPadding`.
double mainShellBottomClearance(
  BuildContext context, {
  double additionalPadding = 44.0,
}) {
  return MainShellScope.bottomClearance(
    context,
    additionalPadding: additionalPadding,
  );
}

/// A [FloatingActionButtonLocation] that positions the button safely above the floating dock.
/// It delegates horizontal alignment to [FloatingActionButtonLocation.endFloat] and offsets
/// the vertical coordinate upward by [bottomOffset] (default: [kFloatingDockTotalHeight]).
class DockAwareEndFloatLocation extends FloatingActionButtonLocation {
  final double bottomOffset;

  const DockAwareEndFloatLocation({
    this.bottomOffset = kFloatingDockTotalHeight,
  });

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry scaffoldGeometry) {
    final double fabX =
        FloatingActionButtonLocation.endFloat.getOffset(scaffoldGeometry).dx;
    final double fabY =
        FloatingActionButtonLocation.endFloat.getOffset(scaffoldGeometry).dy -
            bottomOffset;
    return Offset(fabX, fabY);
  }
}

/// Scope provided by [MainShellScreen] to inform descendant screens and widgets
/// of the floating navigation dock's dimensions, active tab state, and
/// chronological step-by-step tab navigation controls.
class MainShellScope extends InheritedWidget {
  static const double kShellClearance = kFloatingDockTotalHeight;

  final double dockHeight;
  final double dockBottomMargin;
  final double? systemBottomInset;
  final bool isRootTab;
  final bool isDockVisible;
  final int activeTabIndex;
  final bool canStepBackTab;
  final int discoverResetEpoch;
  final int tabTransitionEpoch;
  final int tabSlideDirection;
  final List<ScrollController>? tabScrollControllers;
  final ValueChanged<int>? onNavigateToTab;
  final bool Function()? onStepBackTab;

  const MainShellScope({
    super.key,
    this.dockHeight = kFloatingDockHeight,
    this.dockBottomMargin = kFloatingDockBottomMargin,
    this.systemBottomInset,
    this.isRootTab = true,
    this.isDockVisible = true,
    this.activeTabIndex = 0,
    this.canStepBackTab = false,
    this.discoverResetEpoch = 0,
    this.tabTransitionEpoch = 0,
    this.tabSlideDirection = 1,
    this.tabScrollControllers,
    this.onNavigateToTab,
    this.onStepBackTab,
    required super.child,
  });

  static MainShellScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<MainShellScope>();
  }

  /// Returns the dedicated, isolated [ScrollController] owned by [MainShellScreen]
  /// for root tab [tabIndex] (`0..4`), or `null` when rendered standalone outside
  /// the shell. Guarantees zero cross-tab scroll bleed and true per-tab memory.
  static ScrollController? scrollControllerForTab(
    BuildContext context,
    int tabIndex,
  ) {
    final controllers = maybeOf(context)?.tabScrollControllers;
    if (controllers == null || tabIndex < 0 || tabIndex >= controllers.length) {
      return null;
    }
    return controllers[tabIndex];
  }

  static bool isInsideShell(BuildContext context) {
    final scope = maybeOf(context);
    return scope != null && scope.isRootTab;
  }

  /// Navigates to one of the 5 canonical main tabs (`0..4`), highlighting it on
  /// the bottom navigation dock, recording the current tab in chronological
  /// back history, and resetting scroll offset to the top.
  static void goToMainTab(BuildContext context, int tabIndex) {
    final clamped = tabIndex.clamp(0, 4);
    final scope = maybeOf(context);
    if (scope?.onNavigateToTab != null) {
      scope!.onNavigateToTab!(clamped);
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(MainShellScreen.pathForTabIndex(clamped));
    }
  }

  /// Navigates to a main tab by its route path (e.g., `'/athlete/profile'`,
  /// `'/discover'`, `'/tournaments'`, `'/community/feed'`, `'/home'`).
  /// Returns `true` if [path] matched one of the 5 main tabs.
  static bool goToMainTabByPath(BuildContext context, String path) {
    final tabIndex = MainShellScreen.tabIndexForPath(path);
    if (tabIndex == null) return false;
    goToMainTab(context, tabIndex);
    return true;
  }

  /// Steps back one entry in the shell's chronological tab history stack if available.
  static bool stepBackIfPossible(BuildContext context) {
    final scope = maybeOf(context);
    if (scope?.onStepBackTab != null) {
      return scope!.onStepBackTab!();
    }
    return false;
  }

  /// Calculates dynamic bottom clearance for scrollable views.
  ///
  /// Uses the outer [systemBottomInset] / [MediaQuery.viewPaddingOf] so it never
  /// double-counts the dock height injected into `MediaQuery.padding.bottom` by
  /// `Scaffold(extendBody: true)`.
  static double bottomClearance(
    BuildContext context, {
    double additionalPadding = 16.0,
  }) {
    final scope = maybeOf(context);
    final double rawBottom = scope?.systemBottomInset ??
        MediaQuery.viewPaddingOf(context).bottom;
    if (scope != null && scope.isRootTab && scope.isDockVisible) {
      return scope.dockHeight +
          scope.dockBottomMargin +
          rawBottom +
          additionalPadding;
    }
    return rawBottom + additionalPadding;
  }

  /// Exact distance from the physical screen bottom to the top border of the
  /// floating bottom navigation dock (`dockHeight + dockBottomMargin + safeBottom`,
  /// or `0.0` outside the root shell / when the dock is hidden for fullscreen Reels).
  ///
  /// Uses `systemBottomInset` (outer `viewPadding.bottom`) instead of inner
  /// `MediaQuery.paddingOf(context).bottom` because `Scaffold(extendBody: true)`
  /// already adds the bottomNavigationBar height to `padding.bottom`.
  static double dockTopBoundary(BuildContext context) {
    final scope = maybeOf(context);
    if (scope != null && scope.isRootTab && scope.isDockVisible) {
      return scope.dockHeight +
          scope.dockBottomMargin +
          (scope.systemBottomInset ??
              MediaQuery.viewPaddingOf(context).bottom);
    }
    return 0.0;
  }

  /// Natural resting bottom padding inside a scrollable already clipped at
  /// [dockTopBoundary]. Keeps the final card resting `16dp` above the dock's
  /// top border with zero awkward empty gap.
  static double dockedScrollBottomPadding(
    BuildContext context, {
    double restingGap = 16.0,
  }) {
    final scope = maybeOf(context);
    if (scope != null && scope.isRootTab && scope.isDockVisible) {
      return restingGap;
    }
    return MediaQuery.viewPaddingOf(context).bottom + restingGap;
  }

  /// Returns a [FloatingActionButtonLocation] that lifts the button above the floating dock
  /// when rendered inside [MainShellScreen], or defaults to [FloatingActionButtonLocation.endFloat]
  /// when viewed outside the shell.
  static FloatingActionButtonLocation fabLocation(
    BuildContext context, {
    double extraOffset = 0.0,
  }) {
    if (isInsideShell(context)) {
      return DockAwareEndFloatLocation(
        bottomOffset: kFloatingDockTotalHeight + extraOffset,
      );
    }
    return FloatingActionButtonLocation.endFloat;
  }

  @override
  bool updateShouldNotify(MainShellScope oldWidget) =>
      dockHeight != oldWidget.dockHeight ||
      dockBottomMargin != oldWidget.dockBottomMargin ||
      systemBottomInset != oldWidget.systemBottomInset ||
      isRootTab != oldWidget.isRootTab ||
      isDockVisible != oldWidget.isDockVisible ||
      activeTabIndex != oldWidget.activeTabIndex ||
      canStepBackTab != oldWidget.canStepBackTab ||
      discoverResetEpoch != oldWidget.discoverResetEpoch ||
      tabTransitionEpoch != oldWidget.tabTransitionEpoch ||
      tabSlideDirection != oldWidget.tabSlideDirection;
}

/// Primary Navigation Shell for ArmSphere
///
/// Upgraded to ArmSphere Crystal Glassmorphism Design System:
/// - Compact floating crystal dock with optical backdrop blur (`sigma: 28`).
/// - Crisp specular rim highlight and refractive crimson active tab capsule.
/// - Restricted strictly to the 5 primary root tab destinations.
/// - Auto-highlights the corresponding tab whenever any main screen is opened from anywhere.
/// - Tracks chronological tab visit history so pressing Back steps backward one screen at a time.
/// - Resets scroll position to the top (`0.0`) whenever shifting tabs or opening a screen.
class MainShellScreen extends ConsumerStatefulWidget {
  final StatefulNavigationShell navigationShell;
  final bool? isAdminModeOverride;
  final String? activeRole;
  final bool enableVerificationPrompt;

  /// Canonical root tab paths where the bottom navigation dock is permitted to appear.
  static const Set<String> kRootTabPaths = <String>{
    '/home',
    '/discover',
    '/tournaments',
    '/techniques',
    '/athlete/profile',
    // Test harness & secondary alias root tab paths:
    '/arena',
    '/events',
    '/passport',
    '/profile',
  };

  /// Maps any canonical root tab path to its `0..4` bottom dock index.
  static int? tabIndexForPath(String? rawPath) {
    if (rawPath == null || rawPath.isEmpty) return null;
    final clean = normalizePath(rawPath);
    switch (clean) {
      case '/home':
      case '/arena':
      case '/athlete/dashboard':
        return 0;
      case '/discover':
        return 1;
      case '/tournaments':
      case '/events':
      case '/tournament/dashboard':
        return 2;
      case '/techniques':
        return 3;
      case '/athlete/profile':
      case '/passport':
      case '/profile':
        return 4;
      default:
        return null;
    }
  }

  /// Returns the canonical primary route path for a `0..4` tab index.
  static String pathForTabIndex(int index) {
    switch (index) {
      case 0:
        return '/home';
      case 1:
        return '/discover';
      case 2:
        return '/tournaments';
      case 3:
        return '/techniques';
      case 4:
        return '/athlete/profile';
      default:
        return '/home';
    }
  }

  static String normalizePath(String path) {
    if (path.isEmpty) return '/';
    final qIndex = path.indexOf('?');
    final clean = qIndex >= 0 ? path.substring(0, qIndex) : path;
    if (clean.length > 1 && clean.endsWith('/')) {
      return clean.substring(0, clean.length - 1);
    }
    return clean;
  }

  const MainShellScreen({
    super.key,
    required this.navigationShell,
    this.isAdminModeOverride,
    this.activeRole,
    this.enableVerificationPrompt = true,
  });

  @override
  ConsumerState<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends ConsumerState<MainShellScreen>
    with WidgetsBindingObserver {
  bool _isDockVisible = true;
  double _scrollDeltaAccumulator = 0.0;
  RouteInformationProvider? _routeInfoProvider;
  RouterDelegate<Object>? _routerDelegate;

  /// Five dedicated, completely independent [ScrollController]s — one per
  /// root bottom-navigation tab (`0: Arena`, `1: Discover`, `2: Events`,
  /// `3: Community`, `4: Passport`). Never shared across tabs.
  final List<ScrollController> _tabScrollControllers =
      List<ScrollController>.generate(5, (_) => ScrollController());

  /// Chronological stack of previously visited root tab indices (`0..4`).
  final List<int> _tabHistory = <int>[];
  late int _lastRecordedTabIndex;
  int _discoverResetEpoch = 0;
  DateTime? _lastBackPressAt;
  String? _lastObservedTopPath;
  bool? _lastObservedAdminMode;
  String? _lastObservedRole;
  bool _isResettingForRoleChange = false;
  bool _isSteppingBackTab = false;
  bool _isRedirectingPushedTab = false;
  ArmSphereVisualTheme? _precachedVisualTheme;
  int _tabSlideDirection = 1;
  int _tabTransitionEpoch = 0;
  bool _didScheduleVerificationPrompt = false;

  static const List<String> _kSharedPrecacheAssets = <String>[
    ArmSphereAssets.athleteDashboardHero,
    ArmSphereAssets.arenaRadarCard,
    ArmSphereAssets.cardStandbyTable,
    ArmSphereAssets.avatarNeutralDark,
    ArmSphereAssets.teamCrestDefault,
  ];

  void _precachePrimaryAssets() {
    final activeTheme = ArmSphereThemeTokens.of(context).visualTheme;
    if (_precachedVisualTheme == activeTheme) return;
    _precachedVisualTheme = activeTheme;

    final assetsToCache = <String>{
      ..._kSharedPrecacheAssets,
      for (final slot in ArmSphereVisualSlot.values)
        if (ArmSphereAssetResolver.resolve(slot, activeTheme) != null)
          ArmSphereAssetResolver.resolve(slot, activeTheme)!,
    };
    for (final path in assetsToCache) {
      precacheImage(AssetImage(path), context).catchError((_) {});
    }
  }

  String _resolveEffectiveRole(BuildContext context) {
    if (widget.activeRole != null && widget.activeRole!.trim().isNotEmpty) {
      return AdminPermissions.sanitizePersonalRole(widget.activeRole);
    }
    try {
      final container = ProviderScope.containerOf(context);
      final authState = container.read(authProvider);
      final profileRole = authState.userProfile?['role']?.toString();
      final effectiveRole = authState.activeRole ??
          (authState.verifiedRoles.length == 1
              ? authState.verifiedRoles.first
              : (profileRole ?? 'ATHLETE'));
      return AdminPermissions.sanitizePersonalRole(effectiveRole);
    } catch (_) {
      return (widget.isAdminModeOverride ?? false) ? 'SYSTEM_ADMIN' : 'ATHLETE';
    }
  }

  bool _resolveIsAdminMode(BuildContext context) {
    if (widget.isAdminModeOverride != null) {
      return widget.isAdminModeOverride!;
    }
    return AdminPermissions.isAdminWorkspaceRole(
      _resolveEffectiveRole(context),
    );
  }

  /// Pops all imperatively pushed routes on [router] so no sub-screens
  /// (such as `/settings` or `/settings/roles`) remain stranded on top of
  /// any shell branch stack.
  void _popAllImperativeRoutes(GoRouter? router) {
    if (router == null) return;
    int safetyCounter = 0;
    try {
      while (router.canPop() && safetyCounter < 24) {
        router.pop();
        safetyCounter++;
      }
    } catch (_) {}
  }

  /// Walks descendant [NavigatorState]s inside the shell's branch `IndexedStack`
  /// and pops each branch navigator back to its root route (`route.isFirst`).
  void _resetAllBranchNavigators() {
    if (!mounted) return;
    void visitor(Element element) {
      if (element is StatefulElement && element.state is NavigatorState) {
        final navState = element.state as NavigatorState;
        try {
          navState.popUntil((route) => route.isFirst);
        } catch (_) {}
      }
      element.visitChildren(visitor);
    }

    try {
      context.visitChildElements(visitor);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lastRecordedTabIndex = widget.navigationShell.currentIndex;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    bool hasScope = false;
    try {
      ProviderScope.containerOf(context, listen: false);
      hasScope = true;
    } catch (_) {
      hasScope = false;
    }
    if (!hasScope) return;
    try {
      unawaited(
        ref.read(offlineSyncManagerProvider).syncQueue().catchError((_) {}),
      );
    } catch (_) {}
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _precachePrimaryAssets();
    final router = GoRouter.maybeOf(context);
    final newInfoProvider = router?.routeInformationProvider;
    final newDelegate = router?.routerDelegate;
    if (_routeInfoProvider != newInfoProvider) {
      _routeInfoProvider?.removeListener(_onRouteChanged);
      _routeInfoProvider = newInfoProvider;
      _routeInfoProvider?.addListener(_onRouteChanged);
    }
    if (_routerDelegate != newDelegate) {
      _routerDelegate?.removeListener(_onRouteChanged);
      _routerDelegate = newDelegate;
      _routerDelegate?.addListener(_onRouteChanged);
    }
    _lastObservedTopPath ??= _resolveTopRoutePath(context);
    if (!_didScheduleVerificationPrompt && widget.enableVerificationPrompt) {
      _didScheduleVerificationPrompt = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _resolveIsAdminMode(context)) return;
        bool hasScope = false;
        try {
          ProviderScope.containerOf(context, listen: false);
          hasScope = true;
        } catch (_) {
          hasScope = false;
        }
        if (!hasScope) return;
        unawaited(
          maybeShowVerificationSessionPrompt(context, ref).catchError((_) {}),
        );
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _routeInfoProvider?.removeListener(_onRouteChanged);
    _routerDelegate?.removeListener(_onRouteChanged);
    for (final controller in _tabScrollControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _onRouteChanged() {
    if (!mounted) return;
    final String topPath = _resolveTopRoutePath(context);
    final bool pathChanged = topPath != _lastObservedTopPath;
    _lastObservedTopPath = topPath;

    final int? pathTabIdx = MainShellScreen.tabIndexForPath(topPath);

    // If a main tab route (e.g. '/athlete/profile', '/discover', '/tournaments')
    // was imperatively pushed on top of a different shell branch via context.push(),
    // pop ALL pushed routes and switch the shell branch cleanly so the
    // bottom navigation dock highlights the target tab and no stale sub-routes remain.
    if (pathTabIdx != null &&
        pathTabIdx != widget.navigationShell.currentIndex &&
        !_isRedirectingPushedTab) {
      final router = GoRouter.maybeOf(context);
      bool canPopSafely = false;
      try {
        canPopSafely = router != null && router.canPop();
      } catch (_) {
        canPopSafely = false;
      }
      if (canPopSafely) {
        _isRedirectingPushedTab = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          try {
            _popAllImperativeRoutes(router);
            _resetAllBranchNavigators();
            _navigateToTabInternal(
              pathTabIdx,
              recordHistory: !_isResettingForRoleChange,
            );
          } finally {
            _isRedirectingPushedTab = false;
          }
        });
      }
    }

    if (pathChanged) {
      _isDockVisible = true;
      _scrollDeltaAccumulator = 0.0;
      // Do NOT reset scroll positions here: when a feature route is pushed via
      // context.push(...) or popped via Back navigation, the previous screen
      // must preserve its exact scroll offset in history while the newly pushed
      // route naturally starts at offset 0.0.
    }

    setState(() {});
  }

  @override
  void didUpdateWidget(covariant MainShellScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool roleChanged =
        (oldWidget.activeRole != null &&
            widget.activeRole != null &&
            oldWidget.activeRole != widget.activeRole) ||
        (oldWidget.isAdminModeOverride != null &&
            widget.isAdminModeOverride != null &&
            oldWidget.isAdminModeOverride != widget.isAdminModeOverride);

    final int newIndex = widget.navigationShell.currentIndex;
    if (roleChanged || _isResettingForRoleChange) {
      _tabHistory.clear();
      _lastRecordedTabIndex = newIndex;
      _discoverResetEpoch++;
      _isDockVisible = true;
      _scrollDeltaAccumulator = 0.0;
      _resetAllBranchNavigators();
      _resetScrollPositionsToTop(activeTabOnly: false);
      return;
    }

    if (oldWidget.navigationShell.currentIndex != newIndex) {
      if (!_isSteppingBackTab && _lastRecordedTabIndex != newIndex) {
        if (_tabHistory.isEmpty || _tabHistory.last != _lastRecordedTabIndex) {
          _tabHistory.add(_lastRecordedTabIndex);
        }
      }
      _lastRecordedTabIndex = newIndex;
      _isDockVisible = true;
      _scrollDeltaAccumulator = 0.0;
      // Preserve each tab's independent scroll position across tab switches.
    }
  }

  /// Smoothly scrolls ONLY the dedicated [ScrollController] for [tabIndex]
  /// back to offset `0.0` (used strictly when re-tapping the already-active tab).
  void _scrollActiveTabToTop(int tabIndex) {
    if (!mounted || tabIndex < 0 || tabIndex >= _tabScrollControllers.length) {
      return;
    }
    final controller = _tabScrollControllers[tabIndex];
    if (!controller.hasClients) return;
    final bool reduced = MediaQuery.disableAnimationsOf(context);
    for (final position in controller.positions) {
      if (position.hasPixels && position.pixels > 0.0) {
        try {
          if (reduced) {
            position.jumpTo(0.0);
          } else {
            position.animateTo(
              0.0,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
            );
          }
        } catch (_) {}
      }
    }
  }

  /// Resets vertical [ScrollPosition]s to offset `0.0` (used ONLY on full
  /// account/role transitions, NEVER on normal tab switching).
  void _resetScrollPositionsToTop({bool activeTabOnly = false}) {
    if (!mounted) return;
    for (int i = 0; i < _tabScrollControllers.length; i++) {
      if (activeTabOnly && i != widget.navigationShell.currentIndex) continue;
      final controller = _tabScrollControllers[i];
      if (!controller.hasClients) continue;
      for (final position in controller.positions) {
        if (position.hasPixels && position.pixels > 0.0) {
          try {
            position.jumpTo(0.0);
          } catch (_) {}
        }
      }
    }
    void visitor(Element element) {
      if (activeTabOnly &&
          element.widget is Offstage &&
          (element.widget as Offstage).offstage) {
        return;
      }
      if (element is StatefulElement && element.state is ScaffoldState) {
        StageScrollDimmerController.resetForScaffold(
          element.state as ScaffoldState,
        );
      }
      element.visitChildren(visitor);
    }

    try {
      context.visitChildElements(visitor);
    } catch (_) {}
  }

  /// Resolves the top-most active route path, prioritizing
  /// `routerDelegate.currentConfiguration.last.matchedLocation` so imperative
  /// `context.push(...)` routes (like `/notifications` or `/athlete/:id/training-log`)
  /// are accurately detected instead of being masked by `routeInformationProvider`.
  String _resolveTopRoutePath(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      try {
        final config = router.routerDelegate.currentConfiguration;
        if (config.isNotEmpty) {
          final lastMatched = config.last.matchedLocation;
          if (lastMatched.isNotEmpty) {
            return MainShellScreen.normalizePath(lastMatched);
          }
        }
        final configUriPath = config.uri.path;
        if (configUriPath.isNotEmpty) {
          return MainShellScreen.normalizePath(configUriPath);
        }
      } catch (_) {}
      try {
        final infoPath = router.routeInformationProvider.value.uri.path;
        if (infoPath.isNotEmpty) {
          return MainShellScreen.normalizePath(infoPath);
        }
      } catch (_) {}
    }
    try {
      final statePath = GoRouterState.of(context).uri.path;
      if (statePath.isNotEmpty) {
        return MainShellScreen.normalizePath(statePath);
      }
    } catch (_) {}
    return '/home';
  }

  bool _isRootTabRoute(BuildContext context) {
    final topPath = _resolveTopRoutePath(context);
    return MainShellScreen.kRootTabPaths.contains(topPath);
  }

  int _resolveEffectiveTabIndex(BuildContext context) {
    final topPath = _resolveTopRoutePath(context);
    return MainShellScreen.tabIndexForPath(topPath) ??
        widget.navigationShell.currentIndex;
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    // Keep the floating Bottom Navigation Pill permanently visible across all scroll states.
    if (!_isDockVisible) {
      setState(() => _isDockVisible = true);
    }
    if (notification.metrics.axis == Axis.vertical) {
      StageScrollDimmerController.updateFromScroll(
        notification.context ?? context,
        notification.metrics.pixels,
      );
    }
    return false;
  }

  void _navigateToTabInternal(
    int index, {
    required bool recordHistory,
    bool resetTargetToTop = false,
  }) {
    final int currentIdx = widget.navigationShell.currentIndex;
    final bool isReTapActiveTab = index == currentIdx;

    if (recordHistory && !isReTapActiveTab && !_isResettingForRoleChange) {
      if (_tabHistory.isEmpty || _tabHistory.last != currentIdx) {
        _tabHistory.add(currentIdx);
      }
    }
    if (!isReTapActiveTab) {
      _tabSlideDirection = index >= currentIdx ? 1 : -1;
      _tabTransitionEpoch++;
    }
    _lastRecordedTabIndex = index;
    if (!_isDockVisible) {
      setState(() {
        _isDockVisible = true;
        _scrollDeltaAccumulator = 0.0;
      });
    } else {
      _scrollDeltaAccumulator = 0.0;
    }

    // Pop any top-level imperative overlay routes (e.g. /settings), while
    // preserving each branch's own stack & scroll position when switching tabs.
    _popAllImperativeRoutes(GoRouter.maybeOf(context));

    // go_router 10.x: router.push() inside a shell attaches imperative
    // matches to the CURRENT BRANCH's match list, invisible to
    // router.canPop(). Resetting the branch on every tab switch drops those
    // stale overlays (e.g. /settings/roles) so they can never resurface,
    // while root-page scroll offsets survive via page-key element
    // preservation and the dedicated POLISH-02 per-tab ScrollControllers.
    widget.navigationShell.goBranch(
      index,
      initialLocation: true,
    );

    if (isReTapActiveTab || resetTargetToTop) {
      _scrollActiveTabToTop(index);
    }
    setState(() {});
  }

  /// Attempts to pop the active branch's nested [NavigatorState] if it has
  /// pushed sub-routes.
  bool _popActiveBranchIfPossible() {
    bool popped = false;
    void visitor(Element element) {
      if (popped) return;
      if (element.widget is Offstage && (element.widget as Offstage).offstage) {
        return;
      }
      if (element is StatefulElement && element.state is NavigatorState) {
        final nav = element.state as NavigatorState;
        if (nav.canPop()) {
          nav.pop();
          popped = true;
          return;
        }
      }
      element.visitChildren(visitor);
    }

    try {
      context.visitChildElements(visitor);
    } catch (_) {}
    return popped;
  }

  /// Steps back one tab in `_tabHistory` or returns to Arena (`index 0`).
  bool _stepBackTab() {
    final router = GoRouter.maybeOf(context);
    if (router != null && router.canPop()) {
      router.pop();
      return true;
    }
    if (_popActiveBranchIfPossible()) {
      return true;
    }
    if (widget.navigationShell.currentIndex != 0) {
      _isSteppingBackTab = true;
      try {
        HapticFeedback.selectionClick();
        _navigateToTabInternal(
          0,
          recordHistory: false,
          resetTargetToTop: false,
        );
      } finally {
        _isSteppingBackTab = false;
      }
      setState(() {});
      return true;
    }
    return false;
  }

  /// Bulletproof Android system Back handler at the shell root:
  /// 1. Pop any pushed detail/modal route first.
  /// 2. If on a non-Arena bottom tab (`1..4`), switch cleanly to Arena (`0`)
  ///    without losing Arena's scroll offset.
  /// 3. If already at Arena root (`0`), require a second Back press within
  ///    2 seconds (`Press back again to exit ArmSphere`) before exiting.
  void _handleSystemBack() {
    if (_stepBackTab()) {
      _lastBackPressAt = null;
      return;
    }
    final now = DateTime.now();
    if (_lastBackPressAt != null &&
        now.difference(_lastBackPressAt!) <= const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _lastBackPressAt = now;
    HapticFeedback.selectionClick();
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      CrystalSnackBar(
        content: const Text('Press back again to exit ArmSphere'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _onTap(BuildContext context, int index) {
    final bool isSameTab = index == widget.navigationShell.currentIndex;
    HapticFeedback.selectionClick();
    _navigateToTabInternal(
      index,
      recordHistory: !isSameTab,
      resetTargetToTop: isSameTab,
    );
  }

  @override
  Widget build(BuildContext context) {
    final String effectiveRole = _resolveEffectiveRole(context);
    final bool isAdminMode = _resolveIsAdminMode(context);
    final bool roleOrModeChanged =
        (_lastObservedAdminMode != null &&
            _lastObservedAdminMode != isAdminMode) ||
        (_lastObservedRole != null && _lastObservedRole != effectiveRole);

    if (roleOrModeChanged) {
      _isResettingForRoleChange = true;
      _tabHistory.clear();
      _lastRecordedTabIndex = 0;
      _discoverResetEpoch++;
      _isDockVisible = true;
      _scrollDeltaAccumulator = 0.0;
      _resetAllBranchNavigators();
      _resetScrollPositionsToTop(activeTabOnly: false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _resetAllBranchNavigators();
        _tabHistory.clear();
        _lastRecordedTabIndex = widget.navigationShell.currentIndex;
        _isResettingForRoleChange = false;
      });
    }
    _lastObservedAdminMode = isAdminMode;
    _lastObservedRole = effectiveRole;

    final bool isRootTab = _isRootTabRoute(context);
    final int effectiveTabIndex = _resolveEffectiveTabIndex(context);
    final bool showDock = isRootTab;
    final double systemBottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final bool canInterceptBack =
        _tabHistory.isNotEmpty || widget.navigationShell.currentIndex != 0;

    return MainShellScope(
      systemBottomInset: systemBottomInset,
      isRootTab: isRootTab,
      isDockVisible: showDock,
      activeTabIndex: effectiveTabIndex,
      canStepBackTab: canInterceptBack,
      discoverResetEpoch: _discoverResetEpoch,
      tabTransitionEpoch: _tabTransitionEpoch,
      tabSlideDirection: _tabSlideDirection,
      tabScrollControllers: _tabScrollControllers,
      onNavigateToTab: (index) => _navigateToTabInternal(
        index,
        recordHistory: index != widget.navigationShell.currentIndex,
        resetTargetToTop: index == widget.navigationShell.currentIndex,
      ),
      onStepBackTab: _stepBackTab,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            _handleSystemBack();
          }
        },
        child: Builder(
          builder: (shellContext) {
            final shellTokens = ArmSphereThemeTokens.of(shellContext);
            final bool isLight = shellTokens.isLight;
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: isLight
                  ? SystemUiOverlayStyle.dark.copyWith(
                      statusBarColor: Colors.transparent,
                      statusBarIconBrightness: Brightness.dark,
                      statusBarBrightness: Brightness.light,
                      systemNavigationBarColor: shellTokens.canvas,
                      systemNavigationBarIconBrightness: Brightness.dark,
                    )
                  : SystemUiOverlayStyle.light.copyWith(
                      statusBarColor: Colors.transparent,
                      statusBarIconBrightness: Brightness.light,
                      statusBarBrightness: Brightness.dark,
                      systemNavigationBarColor: shellTokens.canvas,
                      systemNavigationBarIconBrightness: Brightness.light,
                    ),
              child: Scaffold(
                backgroundColor: shellTokens.canvas,
                extendBody: true,
                resizeToAvoidBottomInset: false,
                body: NotificationListener<ScrollNotification>(
                  onNotification: _handleScrollNotification,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Solid opaque canvas substrate — eliminates any unrelated
                      // backdrop image flash during tab switches or route pops.
                      ColoredBox(color: shellTokens.canvas),
                      // Keep navigationShell 100% opaque at Offset.zero so every
                      // tab's own MythicBackdropScaffold stays locked and steady.
                      // Foreground glide happens inside each tab via
                      // TabForegroundTransition reading MainShellScope.
                      widget.navigationShell,
                    ],
                  ),
                ),
                bottomNavigationBar: !showDock
                    ? null
                    : IgnorePointer(
                        ignoring: !showDock,
                        child: AnimatedSlide(
                          key: const ValueKey('crystal_floating_nav_slide'),
                          offset: showDock ? Offset.zero : const Offset(0.0, 1.35),
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                          child: AnimatedOpacity(
                            key: const ValueKey('crystal_floating_nav_opacity'),
                            opacity: showDock ? 1.0 : 0.0,
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeOutCubic,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  stops: const [0.0, 0.35, 1.0],
                                  colors: [
                                    shellTokens.scrimBase.withValues(alpha: 0.0),
                                    shellTokens.scrimBase
                                        .withValues(alpha: isLight ? 0.62 : 0.48),
                                    shellTokens.scrimBase
                                        .withValues(alpha: isLight ? 0.90 : 0.80),
                                  ],
                                ),
                              ),
                              child: SafeArea(
                                top: false,
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    18,
                                    0,
                                    18,
                                    kFloatingDockBottomMargin,
                                  ),
                                  child: Builder(
                                    builder: (dockContext) {
                                      final tokens =
                                          ArmSphereThemeTokens.of(dockContext);
                                      final disableAnim =
                                          MediaQuery.disableAnimationsOf(dockContext);
                                      final targetIndex =
                                          effectiveTabIndex.clamp(0, 4).toDouble();
                                      return SizedBox(
                                        key: const ValueKey(
                                            'crystal_floating_nav_dock'),
                                        height: kFloatingDockHeight,
                                        child: TweenAnimationBuilder<double>(
                                          key: const ValueKey(
                                              'hybrid_cradle_dock_animator'),
                                          tween: Tween<double>(end: targetIndex),
                                          duration: disableAnim
                                              ? Duration.zero
                                              : const Duration(milliseconds: 240),
                                          curve: Curves.easeOutCubic,
                                          builder: (_, animatedIndex, child) {
                                            return CustomPaint(
                                              painter: HybridCradleDockPainter(
                                                normalizedIndex: animatedIndex,
                                                tabCount: 5,
                                                capsuleFill: tokens.navCapsuleFill,
                                                capsuleBorder:
                                                    tokens.navCapsuleBorder,
                                                topHairline: tokens.navTopHairline,
                                                dotColor: tokens.navActiveIcon,
                                                shadowColor: (tokens.isLight
                                                        ? const Color(0xFF3A2D1D)
                                                        : Colors.black)
                                                    .withValues(
                                                  alpha: tokens.isLight
                                                      ? 0.24
                                                      : 0.65,
                                                ),
                                                isLight: tokens.isLight,
                                              ),
                                              child: child,
                                            );
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.only(top: 7.0),
                                            child: Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.spaceAround,
                                    children: isAdminMode
                                      ? [
                                          _buildNavItem(
                                            context,
                                            index: 0,
                                            activeTabIndex: effectiveTabIndex,
                                            icon: Icons.space_dashboard_outlined,
                                            activeIcon:
                                                Icons.space_dashboard_rounded,
                                            label: 'Command',
                                          ),
                                          _buildNavItem(
                                            context,
                                            index: 1,
                                            activeTabIndex: effectiveTabIndex,
                                            icon: Icons.badge_outlined,
                                            activeIcon: Icons.badge_rounded,
                                            label: 'Roster',
                                          ),
                                          _buildNavItem(
                                            context,
                                            index: 2,
                                            activeTabIndex: effectiveTabIndex,
                                            icon: Icons.emoji_events_outlined,
                                            activeIcon:
                                                Icons.emoji_events_rounded,
                                            label: 'Arena Ops',
                                          ),
                                          _buildNavItem(
                                            context,
                                            index: 3,
                                            activeTabIndex: effectiveTabIndex,
                                            icon: Icons.gavel_outlined,
                                            activeIcon: Icons.gavel_rounded,
                                            label: 'Governance',
                                          ),
                                          _buildNavItem(
                                            context,
                                            index: 4,
                                            activeTabIndex: effectiveTabIndex,
                                            icon: Icons
                                                .admin_panel_settings_outlined,
                                            activeIcon:
                                                Icons.admin_panel_settings_rounded,
                                            label: 'Dossier',
                                          ),
                                        ]
                                      : [
                                          _buildNavItem(
                                            context,
                                            index: 0,
                                            activeTabIndex: effectiveTabIndex,
                                            icon: Icons.home_outlined,
                                            activeIcon: Icons.home_rounded,
                                            label: 'Arena',
                                          ),
                                          _buildNavItem(
                                            context,
                                            index: 1,
                                            activeTabIndex: effectiveTabIndex,
                                            icon: Icons.travel_explore_outlined,
                                            activeIcon:
                                                Icons.travel_explore_rounded,
                                            label: 'Discover',
                                          ),
                                          _buildNavItem(
                                            context,
                                            index: 2,
                                            activeTabIndex: effectiveTabIndex,
                                            icon: Icons.emoji_events_outlined,
                                            activeIcon:
                                                Icons.emoji_events_rounded,
                                            label: 'Events',
                                          ),
                                          _buildNavItem(
                                            context,
                                            index: 3,
                                            activeTabIndex: effectiveTabIndex,
                                            icon: Icons.fitness_center_outlined,
                                            activeIcon:
                                                Icons.fitness_center_rounded,
                                            label: 'Techniques',
                                          ),
                                          _buildNavItem(
                                            context,
                                            index: 4,
                                            activeTabIndex: effectiveTabIndex,
                                            icon: Icons.person_outline_rounded,
                                            activeIcon: Icons.person_rounded,
                                            label: 'Passport',
                                          ),
                                    ],
                                          ),
                                        ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildNavItem(
    BuildContext context, {
    required int index,
    required int activeTabIndex,
    required IconData icon,
    required IconData activeIcon,
    required String label,
  }) {
    final isSelected = activeTabIndex == index;
    final tokens = ArmSphereThemeTokens.of(context);

    return Expanded(
      child: Semantics(
        container: true,
        button: true,
        selected: isSelected,
        label: '$label tab',
        tooltip: label,
        onTap: () => _onTap(context, index),
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _onTap(context, index),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 48,
                height: 28,
                child: Center(
                  child: AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    transform: Matrix4.translationValues(
                      0.0,
                      isSelected ? -2.5 : 0.0,
                      0.0,
                    ),
                    child: Icon(
                      isSelected ? activeIcon : icon,
                      size: isSelected ? 22.5 : 21.0,
                      color: isSelected
                          ? tokens.navActiveIcon
                          : tokens.navInactiveIcon,
                      shadows: tokens.adaptiveTextShadows,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 3),
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 10.5,
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w600,
                      letterSpacing: 0.3,
                      color: isSelected
                          ? (tokens.isLight ? tokens.navActiveIcon : tokens.textPure)
                          : tokens.navInactiveIcon,
                      shadows: tokens.adaptiveTextShadows,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
