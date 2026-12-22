import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_stripe/flutter_stripe.dart' hide Card;
import 'core/constants/asset_paths.dart';
import 'core/routing/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/providers/dependency_providers.dart';
import 'core/providers/visual_theme_provider.dart';
import 'core/providers/theme_entitlements_provider.dart';
import 'core/storage/hive_storage.dart';
import 'core/notifications/push_notification_manager.dart';
import 'core/widgets/biometric_lock_gate.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Stripe using environment configuration
  try {
    const publishableKey = String.fromEnvironment('STRIPE_PUBLISHABLE_KEY');
    if (publishableKey.isNotEmpty) {
      Stripe.publishableKey = publishableKey;
    }
  } catch (_) {
    // Safeguard against initialization errors
  }

  // Initialize Hive local cache storage & isolated UI theme preference store
  final hiveStorage = HiveStorage();
  await hiveStorage.initialize();
  final visualThemeStore = await HiveVisualThemeStore.initialize();

  runApp(
    ProviderScope(
      overrides: [
        // Inject production Hive local storage instance
        hiveStorageProvider.overrideWithValue(hiveStorage),
        // Inject isolated visual theme preference store for synchronous boot
        visualThemeStoreProvider.overrideWithValue(visualThemeStore),
      ],
      child: const ArmSphereApp(),
    ),
  );
}

class ArmSphereApp extends ConsumerStatefulWidget {
  const ArmSphereApp({super.key});

  @override
  ConsumerState<ArmSphereApp> createState() => _ArmSphereAppState();
}

class _ArmSphereAppState extends ConsumerState<ArmSphereApp> {
  bool _didPrecacheAssets = false;

  static const List<String> _kStartupPrecacheAssets = <String>[
    ArmSphereAssets.stageArena,
    ArmSphereAssets.stageDiscover,
    ArmSphereAssets.stageChampionshipBelts,
    ArmSphereAssets.stageCommunity,
    ArmSphereAssets.stagePassportVault,
    ArmSphereAssets.stageReferee,
    ArmSphereAssets.stageAdminGovernance,
    ArmSphereAssets.stageAuthWalkout,
    ArmSphereAssets.athleteDashboardHero,
    ArmSphereAssets.arenaRadarCard,
    ArmSphereAssets.cardStandbyTable,
    ArmSphereAssets.avatarNeutralDark,
    ArmSphereAssets.teamCrestDefault,
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(pushNotificationManagerProvider).initialize(ref);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didPrecacheAssets) {
      _didPrecacheAssets = true;
      for (final path in _kStartupPrecacheAssets) {
        precacheImage(AssetImage(path), context).catchError((_) {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final visualTheme = ref.watch(effectiveVisualThemeProvider);

    return MaterialApp.router(
      title: 'ArmSphere Mobile',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.themeFor(visualTheme),
      themeAnimationDuration: const Duration(milliseconds: 280),
      themeAnimationCurve: Curves.easeOutCubic,
      routerConfig: router,
      builder: (context, child) {
        return BiometricLockGate(
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
