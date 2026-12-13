import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../theme/armsphere_theme_tokens.dart';

/// Isolated local persistence contract for the ArmSphere visual theme preference.
///
/// Intentionally decoupled from `HiveStorage` (`local_data_cache`),
/// `flutter_secure_storage` (auth tokens), and `OfflineQrPassCache` so toggling
/// or clearing user session caches never disrupts the user's UI theme, and
/// toggling themes never touches auth, router state, or QR credentials.
abstract class VisualThemeStore {
  static const String boxName = 'armsphere_ui_preferences';
  static const String preferenceKey = 'armsphere_visual_theme';

  /// Reads the currently persisted visual theme synchronously if available.
  ArmSphereVisualTheme? readSync();

  /// Persists [theme] to local preferences safely.
  Future<void> write(ArmSphereVisualTheme theme);
}

/// Production Hive-backed [VisualThemeStore] using a dedicated lightweight box
/// (`armsphere_ui_preferences`) completely separate from auth & SWR caches.
class HiveVisualThemeStore implements VisualThemeStore {
  Box<dynamic>? _box;

  HiveVisualThemeStore({Box<dynamic>? box}) : _box = box;

  /// Opens the lightweight UI preferences box during app boot so the initial
  /// [ArmSphereVisualTheme] is available synchronously on frame 1 (zero flash).
  static Future<HiveVisualThemeStore> initialize() async {
    try {
      final box = Hive.isBoxOpen(VisualThemeStore.boxName)
          ? Hive.box<dynamic>(VisualThemeStore.boxName)
          : await Hive.openBox<dynamic>(VisualThemeStore.boxName);
      return HiveVisualThemeStore(box: box);
    } catch (_) {
      return HiveVisualThemeStore();
    }
  }

  Box<dynamic>? _tryGetOpenBox() {
    if (_box != null && _box!.isOpen) return _box;
    try {
      if (Hive.isBoxOpen(VisualThemeStore.boxName)) {
        _box = Hive.box<dynamic>(VisualThemeStore.boxName);
        return _box;
      }
    } catch (_) {}
    return null;
  }

  @override
  ArmSphereVisualTheme? readSync() {
    try {
      final box = _tryGetOpenBox();
      if (box == null) return null;
      final raw = box.get(VisualThemeStore.preferenceKey) as String?;
      if (raw == null || raw.trim().isEmpty) return null;
      return ArmSphereVisualTheme.fromStorageValue(raw);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(ArmSphereVisualTheme theme) async {
    try {
      var box = _tryGetOpenBox();
      if (box == null) {
        if (Hive.isBoxOpen('local_data_cache') ||
            Hive.isBoxOpen('offline_sync_queue')) {
          box = await Hive.openBox<dynamic>(VisualThemeStore.boxName);
          _box = box;
        }
      }
      if (box != null && box.isOpen) {
        await box.put(VisualThemeStore.preferenceKey, theme.storageValue);
      }
    } catch (_) {
      // Safe no-op in headless/test environments without initialized Hive.
    }
  }
}

/// In-memory [VisualThemeStore] for deterministic unit and widget testing.
class MemoryVisualThemeStore implements VisualThemeStore {
  String? _storedValue;
  int writeCount = 0;

  MemoryVisualThemeStore({ArmSphereVisualTheme? initial})
      : _storedValue = initial?.storageValue;

  String? get rawStoredValue => _storedValue;

  @override
  ArmSphereVisualTheme? readSync() {
    if (_storedValue == null) return null;
    return ArmSphereVisualTheme.fromStorageValue(_storedValue);
  }

  @override
  Future<void> write(ArmSphereVisualTheme theme) async {
    _storedValue = theme.storageValue;
    writeCount++;
  }
}

/// Injectable visual theme preference store provider.
final visualThemeStoreProvider = Provider<VisualThemeStore>((ref) {
  return HiveVisualThemeStore();
});

/// Controller managing the active [ArmSphereVisualTheme].
///
/// Loads persisted preference synchronously on creation (falling back cleanly
/// to [kDefaultArmSphereVisualTheme]) and switches themes instantaneously
/// without mutating router, auth, or QR caches.
class VisualThemeNotifier extends StateNotifier<ArmSphereVisualTheme> {
  final VisualThemeStore _store;

  VisualThemeNotifier(this._store, {ArmSphereVisualTheme? initialTheme})
      : super(
          initialTheme ?? _store.readSync() ?? kDefaultArmSphereVisualTheme,
        );

  Future<void> setTheme(ArmSphereVisualTheme theme) async {
    if (state == theme) return;
    state = theme;
    await _store.write(theme);
  }

  Future<void> toggleTheme() async {
    final next = state == ArmSphereVisualTheme.forgedMythic
        ? ArmSphereVisualTheme.classicArena
        : ArmSphereVisualTheme.forgedMythic;
    await setTheme(next);
  }
}

/// Global Riverpod provider driving `MaterialApp.router.theme` and live
/// `ArmSphereThemeTokens` switching across the entire application.
final visualThemeProvider =
    StateNotifierProvider<VisualThemeNotifier, ArmSphereVisualTheme>((ref) {
  final store = ref.watch(visualThemeStoreProvider);
  return VisualThemeNotifier(store);
});
