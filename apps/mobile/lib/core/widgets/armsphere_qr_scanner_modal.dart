import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import '../theme/app_theme.dart';
import 'crystal_toast.dart';

/// Result returned by a QR payload validation callback inside [ArmSphereQrScannerScreen].
class QrScanValidationResult<T> {
  final bool isValid;
  final T? data;
  final String? errorMessage;

  const QrScanValidationResult.valid(this.data)
      : isValid = true,
        errorMessage = null;

  const QrScanValidationResult.invalid(this.errorMessage)
      : isValid = false,
        data = null;
}

/// Launches the full-viewport ArmSphere obsidian & gold live camera QR scanner.
///
/// Handles runtime Android/iOS camera permissions, safe `MobileScannerController`
/// lifecycle management across backgrounding/disposal, live QR detection with
/// duplicate debounce, inline validation feedback, torch/camera controls, and a
/// non-cluttered manual entry fallback.
Future<T?> showArmSphereQrScanner<T>({
  required BuildContext context,
  required String title,
  String subtitle = "Align the athlete's permanent Profile QR inside the frame",
  String manualHint = 'Paste ARMSPHERE-ATHLETE-QR or User ID',
  String manualButtonLabel = 'Verify Code',
  required Future<QrScanValidationResult<T>> Function(String rawQr) onValidate,
  List<Widget> quickPickerChips = const [],
  String? quickPickerHeading,
  List<Map<String, dynamic>> searchableAthletes = const [],
}) {
  dismissCrystalOverlayToast();
  ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
  return Navigator.of(context, rootNavigator: true).push<T>(
    MaterialPageRoute<T>(
      fullscreenDialog: true,
      builder: (_) => ArmSphereQrScannerScreen<T>(
        title: title,
        subtitle: subtitle,
        manualHint: manualHint,
        manualButtonLabel: manualButtonLabel,
        onValidate: onValidate,
        quickPickerChips: quickPickerChips,
        quickPickerHeading: quickPickerHeading,
        searchableAthletes: searchableAthletes,
      ),
    ),
  );
}

/// Convenience wrapper that returns the raw scanned or manually entered QR payload.
Future<String?> showArmSphereRawQrScanner({
  required BuildContext context,
  required String title,
  String subtitle = "Align the athlete's permanent Profile QR inside the frame",
  String manualHint = 'Paste ARMSPHERE-ATHLETE-QR or User ID',
  String manualButtonLabel = 'Verify Code',
  List<Map<String, dynamic>> searchableAthletes = const [],
}) {
  return showArmSphereQrScanner<String>(
    context: context,
    title: title,
    subtitle: subtitle,
    manualHint: manualHint,
    manualButtonLabel: manualButtonLabel,
    searchableAthletes: searchableAthletes,
    onValidate: (raw) async {
      final clean = raw.trim();
      if (clean.isEmpty) {
        return const QrScanValidationResult<String>.invalid(
          'Enter or scan a valid QR code.',
        );
      }
      return QrScanValidationResult<String>.valid(clean);
    },
  );
}

enum _CameraPermissionState {
  checking,
  granted,
  denied,
  permanentlyDenied,
  unavailable,
}

class ArmSphereQrScannerScreen<T> extends StatefulWidget {
  final String title;
  final String subtitle;
  final String manualHint;
  final String manualButtonLabel;
  final Future<QrScanValidationResult<T>> Function(String rawQr) onValidate;
  final List<Widget> quickPickerChips;
  final String? quickPickerHeading;
  final List<Map<String, dynamic>> searchableAthletes;

  const ArmSphereQrScannerScreen({
    super.key,
    required this.title,
    required this.subtitle,
    required this.manualHint,
    required this.manualButtonLabel,
    required this.onValidate,
    this.quickPickerChips = const [],
    this.quickPickerHeading,
    this.searchableAthletes = const [],
  });

  @override
  State<ArmSphereQrScannerScreen<T>> createState() =>
      _ArmSphereQrScannerScreenState<T>();
}

class _ArmSphereQrScannerScreenState<T>
    extends State<ArmSphereQrScannerScreen<T>>
    with WidgetsBindingObserver {
  late final MobileScannerController _scannerController;
  final TextEditingController _manualController = TextEditingController();
  final TextEditingController _athleteSearchController = TextEditingController();

  _CameraPermissionState _permissionState = _CameraPermissionState.checking;
  bool _isValidating = false;
  bool _isClosing = false;
  bool _isDisposed = false;
  bool _showManualEntry = false;
  String _athleteSearchQuery = '';
  String? _statusError;
  String? _lastRejectedPayload;
  Timer? _rejectCooldownTimer;
  Timer? _cameraWatchdogTimer;

  /// Bounds every camera probe so a platform channel that never answers
  /// (widget tests, broken plugin registration) cannot leave the viewport on
  /// an indefinite `CircularProgressIndicator` that never lets the UI — or
  /// `pumpAndSettle` — settle.
  static const Duration _cameraStatusTimeout = Duration(seconds: 4);
  static const Duration _cameraStartTimeout = Duration(seconds: 6);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _scannerController = MobileScannerController(
      autoStart: false,
      facing: CameraFacing.back,
      detectionSpeed: DetectionSpeed.normal,
      formats: const [BarcodeFormat.qrCode],
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      dismissCrystalOverlayToast();
    });

    unawaited(_initCameraAndPermissions());
  }

  @override
  void dispose() {
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _rejectCooldownTimer?.cancel();
    _cameraWatchdogTimer?.cancel();
    _manualController.dispose();
    _athleteSearchController.dispose();
    unawaited(_scannerController.stop().catchError((_) {}));
    _scannerController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isDisposed || _isClosing) return;

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(_safeStopCamera());
      return;
    }

    if (state == AppLifecycleState.resumed) {
      if (_permissionState == _CameraPermissionState.permanentlyDenied ||
          _permissionState == _CameraPermissionState.denied ||
          _permissionState == _CameraPermissionState.unavailable) {
        unawaited(_recheckPermissionAfterSettings());
      } else if (_permissionState == _CameraPermissionState.granted) {
        unawaited(_safeStartCamera());
      }
    }
  }

  /// Arms a one-shot fallback: if the permission probe still has not resolved
  /// after `_cameraStatusTimeout + 1s`, drop the viewport to the static
  /// "camera unavailable" state instead of spinning forever.
  void _armCameraWatchdog() {
    _cameraWatchdogTimer?.cancel();
    _cameraWatchdogTimer = Timer(
      _cameraStatusTimeout + const Duration(seconds: 1),
      () {
        if (!mounted || _isDisposed || _isClosing) return;
        if (_permissionState == _CameraPermissionState.checking) {
          setState(() {
            _permissionState = _CameraPermissionState.unavailable;
          });
        }
      },
    );
  }

  Future<void> _initCameraAndPermissions({bool forceRequest = false}) async {
    if (kIsWeb) {
      if (!mounted) return;
      setState(() {
        _permissionState = _CameraPermissionState.granted;
      });
      await _safeStartCamera();
      return;
    }

    _armCameraWatchdog();
    try {
      PermissionStatus status = forceRequest
          ? PermissionStatus.denied
          : await Permission.camera.status;

      // Cancel watchdog BEFORE presenting the interactive Android/iOS OS dialog
      // so taking >5 seconds to tap Allow never kills the viewfinder.
      _cameraWatchdogTimer?.cancel();

      if (forceRequest ||
          (!status.isGranted &&
              !status.isLimited &&
              !status.isPermanentlyDenied &&
              !status.isRestricted)) {
        status = await Permission.camera.request();
      }
      if (!mounted) return;

      if (status.isGranted || status.isLimited) {
        setState(() {
          _permissionState = _CameraPermissionState.granted;
          _showManualEntry = false;
          _statusError = null;
        });
        await _safeStartCamera();
      } else if (status.isPermanentlyDenied || status.isRestricted) {
        setState(() {
          _permissionState = _CameraPermissionState.permanentlyDenied;
        });
      } else {
        setState(() {
          _permissionState = _CameraPermissionState.denied;
        });
      }
    } on MissingPluginException {
      _cameraWatchdogTimer?.cancel();
      if (!mounted) return;
      setState(() {
        _permissionState = _CameraPermissionState.unavailable;
      });
    } on PlatformException {
      _cameraWatchdogTimer?.cancel();
      if (!mounted) return;
      setState(() {
        _permissionState = _CameraPermissionState.unavailable;
      });
    } catch (_) {
      _cameraWatchdogTimer?.cancel();
      if (!mounted) return;
      setState(() {
        _permissionState = _CameraPermissionState.unavailable;
      });
    }
  }

  Future<void> _recheckPermissionAfterSettings() async {
    if (kIsWeb || _isDisposed) return;
    _armCameraWatchdog();
    try {
      final status = await Permission.camera.status;
      if (!mounted) return;
      if (status.isGranted || status.isLimited) {
        setState(() {
          _permissionState = _CameraPermissionState.granted;
          _showManualEntry = false;
          _statusError = null;
        });
        await _safeStartCamera();
      } else if (status.isPermanentlyDenied || status.isRestricted) {
        setState(() {
          _permissionState = _CameraPermissionState.permanentlyDenied;
        });
      }
    } catch (_) {}
  }

  Future<void> _requestPermissionAgain() async {
    HapticFeedback.selectionClick();
    if (_permissionState == _CameraPermissionState.permanentlyDenied) {
      await openAppSettings();
      return;
    }
    if (!mounted) return;
    setState(() {
      _permissionState = _CameraPermissionState.checking;
      _statusError = null;
    });
    if (kIsWeb) {
      await _initCameraAndPermissions(forceRequest: true);
      return;
    }
    try {
      // Directly invoke the OS prompt on user tap; never let the watchdog
      // interrupt the user reading the Android permission dialog.
      _cameraWatchdogTimer?.cancel();
      final status = await Permission.camera.request();
      if (!mounted) return;
      if (status.isGranted || status.isLimited) {
        setState(() {
          _permissionState = _CameraPermissionState.granted;
          _showManualEntry = false;
          _statusError = null;
        });
        await _safeStartCamera();
      } else if (status.isPermanentlyDenied || status.isRestricted) {
        setState(() {
          _permissionState = _CameraPermissionState.permanentlyDenied;
        });
      } else {
        setState(() {
          _permissionState = _CameraPermissionState.denied;
        });
      }
    } on MissingPluginException {
      if (!mounted) return;
      setState(() {
        _permissionState = _CameraPermissionState.unavailable;
      });
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        _permissionState = _CameraPermissionState.unavailable;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _permissionState = _CameraPermissionState.denied;
      });
    }
  }

  Future<void> _safeStartCamera() async {
    if (_isDisposed || _isClosing) return;
    _cameraWatchdogTimer?.cancel();
    try {
      if (!_scannerController.value.isRunning) {
        await _scannerController.start().timeout(_cameraStartTimeout);
      }
      if (mounted && !_isDisposed && !_isClosing) {
        _cameraWatchdogTimer?.cancel();
      }
    } on MissingPluginException {
      if (mounted) {
        setState(() {
          _permissionState = _CameraPermissionState.unavailable;
        });
      }
    } catch (_) {
      // MobileScanner.errorBuilder handles runtime camera errors gracefully.
    }
  }

  Future<void> _safeStopCamera() async {
    if (_isDisposed) return;
    try {
      if (_scannerController.value.isRunning) {
        await _scannerController.stop();
      }
    } catch (_) {}
  }

  Future<void> _handlePayload(String raw, {bool fromCamera = false}) async {
    final clean = raw.trim();
    if (clean.isEmpty || _isValidating || _isClosing) return;
    if (fromCamera && _lastRejectedPayload == clean) return;

    setState(() {
      _isValidating = true;
      _statusError = null;
    });

    try {
      final result = await widget.onValidate(clean);
      if (!mounted || _isClosing) return;

      if (result.isValid) {
        _isClosing = true;
        HapticFeedback.mediumImpact();
        await _safeStopCamera();
        if (mounted) {
          Navigator.of(context).pop<T>(result.data);
        }
        return;
      }

      HapticFeedback.heavyImpact();
      _lastRejectedPayload = clean;
      _rejectCooldownTimer?.cancel();
      _rejectCooldownTimer = Timer(const Duration(milliseconds: 2200), () {
        _lastRejectedPayload = null;
      });
      setState(() {
        _isValidating = false;
        _statusError =
            result.errorMessage ?? 'QR code not recognized for this event.';
      });
    } catch (e) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      _lastRejectedPayload = clean;
      _rejectCooldownTimer?.cancel();
      _rejectCooldownTimer = Timer(const Duration(milliseconds: 2200), () {
        _lastRejectedPayload = null;
      });
      setState(() {
        _isValidating = false;
        _statusError = e.toString().replaceFirst('Exception: ', '').trim();
      });
    }
  }

  void _onBarcodeDetect(BarcodeCapture capture) {
    if (_isValidating || _isClosing) return;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue?.trim();
      if (value != null && value.isNotEmpty) {
        unawaited(_handlePayload(value, fromCamera: true));
        return;
      }
    }
  }

  Future<void> _closeScanner() async {
    if (_isClosing) return;
    _isClosing = true;
    await _safeStopCamera();
    if (mounted) {
      Navigator.of(context).pop<T>();
    }
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          unawaited(_closeScanner());
        }
      },
      child: Scaffold(
        backgroundColor: AppTheme.voidBackground,
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.only(bottom: bottomInset),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Minimal Camera-First Header (Title + Close X)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.qr_code_scanner_rounded,
                        color: AppTheme.goldPrimary,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textPure,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: const ValueKey('armsphere_qr_close_btn'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: _closeScanner,
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: AppTheme.obsidianGlassWell,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: AppTheme.obsidianGlassBorder,
                              ),
                            ),
                            child: const Icon(
                              Icons.close_rounded,
                              color: AppTheme.textPure,
                              size: 20,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // 2. Spacious Live Camera Viewfinder
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF06080E),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: _statusError != null
                                ? AppTheme.crimson.withValues(alpha: 0.75)
                                : AppTheme.goldOutline,
                            width: 1.2,
                          ),
                        ),
                        child: _buildViewportContent(disableAnimations),
                      ),
                    ),
                  ),
                ),

                // 3. Status / Feedback Line & Manual Fallback Drawer
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_statusError != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xD61A0D10),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: AppTheme.crimson.withValues(alpha: 0.65),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                color: AppTheme.crimson,
                                size: 18,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _statusError!,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.textPure,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                      ] else if (_isValidating) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.obsidianGlassCard,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppTheme.goldOutline),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppTheme.goldPrimary,
                                ),
                              ),
                              SizedBox(width: 10),
                              Text(
                                'Verifying Profile QR...',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.goldLight,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],

                      // Slim Single Collapsed Bottom Bar (Manual Entry / Search ^)
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: _showManualEntry ? 12 : 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.obsidianGlassCard,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: _showManualEntry
                                ? AppTheme.goldOutline
                                : AppTheme.obsidianGlassBorder,
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            InkWell(
                              key: const ValueKey('armsphere_qr_manual_toggle'),
                              borderRadius: BorderRadius.circular(10),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  _showManualEntry = !_showManualEntry;
                                });
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.keyboard_alt_outlined,
                                      size: 17,
                                      color: AppTheme.goldPrimary,
                                    ),
                                    const SizedBox(width: 9),
                                    const Expanded(
                                      child: Text(
                                        'Manual Entry / Search',
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.textPure,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      _showManualEntry
                                          ? Icons.keyboard_arrow_down_rounded
                                          : Icons.keyboard_arrow_up_rounded,
                                      color: AppTheme.textSecondary,
                                      size: 20,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (_showManualEntry) ...[
                              const SizedBox(height: 12),
                              TextField(
                                key: const ValueKey('armsphere_qr_manual_input'),
                                controller: _manualController,
                                textInputAction: TextInputAction.search,
                                onSubmitted: (v) => _handlePayload(v),
                                onChanged: (_) {
                                  if (_statusError != null) {
                                    setState(() => _statusError = null);
                                  }
                                },
                                style: const TextStyle(
                                  color: AppTheme.textPure,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                                decoration: InputDecoration(
                                  hintText: widget.manualHint,
                                  helperText:
                                      'Paste QR code or enter full name (e.g. Muhammad Ali)',
                                  helperStyle: const TextStyle(
                                    color: AppTheme.textMuted,
                                    fontSize: 11,
                                  ),
                                  hintStyle: const TextStyle(
                                    color: AppTheme.textMuted,
                                    fontSize: 12.5,
                                  ),
                                  prefixIcon: const Icon(
                                    Icons.qr_code_2_rounded,
                                    color: AppTheme.goldPrimary,
                                    size: 19,
                                  ),
                                  suffixIcon: _manualController.text.isNotEmpty
                                      ? IconButton(
                                          icon: const Icon(
                                            Icons.close_rounded,
                                            size: 18,
                                            color: AppTheme.textSecondary,
                                          ),
                                          onPressed: () {
                                            _manualController.clear();
                                            setState(() => _statusError = null);
                                          },
                                        )
                                      : null,
                                  filled: true,
                                  fillColor: AppTheme.obsidianGlassWell,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(
                                      color: AppTheme.obsidianGlassBorder,
                                    ),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(
                                      color: AppTheme.obsidianGlassBorder,
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(
                                      color: AppTheme.goldPrimary,
                                      width: 1.3,
                                    ),
                                  ),
                                ),
                              ),
                              if (widget.searchableAthletes.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                const Text(
                                  'OR SEARCH REGISTERED ATHLETE BY NAME',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.6,
                                    color: AppTheme.goldLight,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                TextField(
                                  key: const ValueKey(
                                      'armsphere_qr_athlete_search'),
                                  controller: _athleteSearchController,
                                  onChanged: (v) =>
                                      setState(() => _athleteSearchQuery = v),
                                  style: const TextStyle(
                                    color: AppTheme.textPure,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    hintText:
                                        'Search athlete name or division...',
                                    hintStyle: const TextStyle(
                                      color: AppTheme.textMuted,
                                      fontSize: 12,
                                    ),
                                    prefixIcon: const Icon(
                                      Icons.person_search_rounded,
                                      color: AppTheme.goldPrimary,
                                      size: 18,
                                    ),
                                    suffixIcon: _athleteSearchQuery.isNotEmpty
                                        ? IconButton(
                                            icon: const Icon(
                                              Icons.close_rounded,
                                              size: 16,
                                              color: AppTheme.textSecondary,
                                            ),
                                            onPressed: () {
                                              _athleteSearchController.clear();
                                              setState(() =>
                                                  _athleteSearchQuery = '');
                                            },
                                          )
                                        : null,
                                    filled: true,
                                    fillColor: AppTheme.obsidianGlassWell,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: const BorderSide(
                                        color: AppTheme.obsidianGlassBorder,
                                      ),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: const BorderSide(
                                        color: AppTheme.obsidianGlassBorder,
                                      ),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: const BorderSide(
                                        color: AppTheme.goldPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Builder(
                                  builder: (context) {
                                    final q = _athleteSearchQuery
                                        .trim()
                                        .toLowerCase();
                                    final filtered = widget.searchableAthletes
                                        .where((a) {
                                          if (q.isEmpty) return true;
                                          final name = (a['athleteName'] ??
                                                  a['fullName'] ??
                                                  a['displayName'] ??
                                                  a['name'] ??
                                                  '')
                                              .toString()
                                              .toLowerCase();
                                          final div = (a['categoryLabel'] ??
                                                  a['divisionLabel'] ??
                                                  a['weightClass'] ??
                                                  '')
                                              .toString()
                                              .toLowerCase();
                                          return name.contains(q) ||
                                              div.contains(q);
                                        })
                                        .take(12)
                                        .toList();
                                    if (filtered.isEmpty) {
                                      return const Padding(
                                        padding:
                                            EdgeInsets.symmetric(vertical: 8),
                                        child: Text(
                                          'No matching registered athletes.',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: AppTheme.textMuted,
                                          ),
                                        ),
                                      );
                                    }
                                    return ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(maxHeight: 138),
                                      child: ListView.separated(
                                        shrinkWrap: true,
                                        itemCount: filtered.length,
                                        separatorBuilder: (_, __) =>
                                            const SizedBox(height: 4),
                                        itemBuilder: (_, idx) {
                                          final a = filtered[idx];
                                          final name = (a['athleteName'] ??
                                                  a['fullName'] ??
                                                  a['displayName'] ??
                                                  a['name'] ??
                                                  'Athlete')
                                              .toString();
                                          final div = (a['categoryLabel'] ??
                                                  a['divisionLabel'] ??
                                                  a['weightClass'] ??
                                                  '')
                                              .toString();
                                          final uid = (a['userId'] ??
                                                  a['athleteId'] ??
                                                  a['id'] ??
                                                  '')
                                              .toString()
                                              .trim();
                                          final explicitQr = (a['profileQrCode'] ??
                                                  a['settingsIdentityQr'] ??
                                                  a['qrCode'] ??
                                                  '')
                                              .toString()
                                              .trim();
                                          final canonicalQr = explicitQr
                                                  .isNotEmpty
                                              ? explicitQr
                                              : 'ARMSPHERE-ATHLETE-QR:$uid';
                                          return Material(
                                            color: AppTheme.obsidianGlassWell,
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            child: InkWell(
                                              key: ValueKey(
                                                  'qr_scanner_athlete_${uid.isNotEmpty ? uid : idx}'),
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              onTap: () => _handlePayload(
                                                canonicalQr,
                                              ),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 8,
                                                ),
                                                child: Row(
                                                  children: [
                                                    const Icon(
                                                      Icons
                                                          .qr_code_2_rounded,
                                                      size: 16,
                                                      color:
                                                          AppTheme.goldPrimary,
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Text(
                                                            name,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style:
                                                                const TextStyle(
                                                              fontSize: 12.5,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                              color: AppTheme
                                                                  .textPure,
                                                            ),
                                                          ),
                                                          if (div.isNotEmpty)
                                                            Text(
                                                              div,
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style:
                                                                  const TextStyle(
                                                                fontSize: 11,
                                                                color: AppTheme
                                                                    .textSecondary,
                                                              ),
                                                            ),
                                                        ],
                                                      ),
                                                    ),
                                                    const Icon(
                                                      Icons
                                                          .arrow_forward_ios_rounded,
                                                      size: 12,
                                                      color: AppTheme
                                                          .goldPrimary,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    );
                                  },
                                ),
                              ],
                              if (widget.quickPickerChips.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                if (widget.quickPickerHeading != null) ...[
                                  Text(
                                    widget.quickPickerHeading!,
                                    style: const TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.6,
                                      color: AppTheme.goldLight,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                ],
                                ConstrainedBox(
                                  constraints: const BoxConstraints(maxHeight: 92),
                                  child: SingleChildScrollView(
                                    child: Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: widget.quickPickerChips,
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                              SizedBox(
                                height: 46,
                                child: OutlinedButton.icon(
                                  key: const ValueKey('armsphere_qr_manual_submit'),
                                  onPressed: _isValidating
                                      ? null
                                      : () => _handlePayload(
                                            _manualController.text,
                                          ),
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: AppTheme.goldActionFill,
                                    foregroundColor: AppTheme.textPure,
                                    side: const BorderSide(
                                      color: AppTheme.goldPrimary,
                                      width: 1.2,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.verified_rounded,
                                    size: 18,
                                    color: AppTheme.goldPrimary,
                                  ),
                                  label: Text(
                                    widget.manualButtonLabel,
                                    style: const TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                      color: AppTheme.textPure,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Centers a static viewport message, and scrolls instead of overflowing
  /// when the viewfinder is too short to fit it (landscape phones, or the
  /// manual-entry drawer expanded).
  Widget _staticViewportMessage(Widget child) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildViewportContent(bool disableAnimations) {
    if (_permissionState == _CameraPermissionState.checking) {
      return _staticViewportMessage(
        const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: AppTheme.goldPrimary),
            SizedBox(height: 14),
            Text(
              'Opening Camera...',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
            ),
          ],
        ),
      );
    }

    if (_permissionState == _CameraPermissionState.denied ||
        _permissionState == _CameraPermissionState.permanentlyDenied) {
      final isPermanent =
          _permissionState == _CameraPermissionState.permanentlyDenied;
      return _staticViewportMessage(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: AppTheme.goldSubtleFill,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppTheme.goldOutline),
                ),
                child: const Icon(
                  Icons.videocam_off_rounded,
                  color: AppTheme.goldPrimary,
                  size: 28,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                isPermanent
                    ? 'Camera Access Blocked'
                    : 'Camera Permission Needed',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textPure,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                isPermanent
                    ? 'Camera permission was permanently denied. Open App Settings to enable the camera for live QR scanning, or enter the code manually below.'
                    : 'Allow camera access to scan ArmSphere Profile QR codes instantly.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              OutlinedButton.icon(
                onPressed: _requestPermissionAgain,
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppTheme.goldActionFill,
                  foregroundColor: AppTheme.textPure,
                  side: const BorderSide(
                    color: AppTheme.goldPrimary,
                    width: 1.2,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: Icon(
                  isPermanent ? Icons.settings_rounded : Icons.camera_alt_rounded,
                  size: 18,
                  color: AppTheme.goldPrimary,
                ),
                label: Text(
                  isPermanent ? 'Open App Settings' : 'Grant Camera Permission',
                  style: const TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ],
        ),
      );
    }

    if (_permissionState == _CameraPermissionState.unavailable) {
      return _staticViewportMessage(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: AppTheme.goldSubtleFill,
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.goldOutline),
              ),
              child: const Icon(
                Icons.qr_code_2_rounded,
                color: AppTheme.goldPrimary,
                size: 30,
              ),
            ),
              const SizedBox(height: 14),
              const Text(
                'Camera Preview Unavailable',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textPure,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'No active camera feed was detected on this device. Retry camera access or open Manual Entry / Search below.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.textSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('armsphere_qr_retry_camera_btn'),
                    onPressed: _requestPermissionAgain,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: AppTheme.goldActionFill,
                      foregroundColor: AppTheme.textPure,
                      side: const BorderSide(
                        color: AppTheme.goldPrimary,
                        width: 1.2,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 11,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(
                      Icons.refresh_rounded,
                      size: 17,
                      color: AppTheme.goldPrimary,
                    ),
                    label: const Text(
                      'Grant Camera Permission',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    key: const ValueKey('armsphere_qr_open_settings_btn'),
                    onPressed: () => openAppSettings(),
                    icon: const Icon(
                      Icons.settings_rounded,
                      size: 16,
                      color: AppTheme.textSecondary,
                    ),
                    label: const Text(
                      'Open App Settings',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
        ),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        MobileScanner(
          controller: _scannerController,
          fit: BoxFit.cover,
          onDetect: _onBarcodeDetect,
          errorBuilder: (context, error) {
            final isDenied =
                error.errorCode == MobileScannerErrorCode.permissionDenied;
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.videocam_off_rounded,
                      color: AppTheme.goldPrimary,
                      size: 38,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      isDenied
                          ? 'Camera permission is required'
                          : 'Unable to start camera feed',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPure,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      error.errorDetails?.message ??
                          'Check camera permissions or use manual QR entry below.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: isDenied
                          ? () => openAppSettings()
                          : () => _safeStartCamera(),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: AppTheme.goldActionFill,
                        foregroundColor: AppTheme.textPure,
                        side: const BorderSide(color: AppTheme.goldPrimary),
                      ),
                      icon: Icon(
                        isDenied ? Icons.settings_rounded : Icons.refresh_rounded,
                        size: 16,
                        color: AppTheme.goldPrimary,
                      ),
                      label: Text(isDenied ? 'Open App Settings' : 'Retry Camera'),
                    ),
                  ],
                ),
              ),
            );
          },
        ),

        // Subtle Obsidian Cutout + Gold Reticle Brackets. Static reticle:
        // an always-animating scan line never lets pumpAndSettle settle and
        // is decorative only, so it renders at a fixed midpoint.
        IgnorePointer(
          child: CustomPaint(
            painter: _QrReticleOverlayPainter(
              scanProgress: 0.5,
              accentColor: _statusError != null
                  ? AppTheme.crimson
                  : AppTheme.goldPrimary,
            ),
            size: Size.infinite,
          ),
        ),

        // Top Subtle Guidance Chip (syncs dynamically with reticle error state)
        Positioned(
          top: 14,
          left: 20,
          right: 20,
          child: Center(
            child: Container(
              key: const ValueKey('armsphere_qr_guidance_chip'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: AppTheme.obsidianGlassHeader,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: _statusError != null
                      ? AppTheme.crimson.withValues(alpha: 0.72)
                      : AppTheme.obsidianGlassBorder,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _statusError != null
                        ? Icons.error_outline_rounded
                        : Icons.center_focus_strong_rounded,
                    size: 15,
                    color: _statusError != null
                        ? AppTheme.crimson
                        : AppTheme.goldPrimary,
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      _statusError != null
                          ? 'Align QR code or try manual entry'
                          : 'Center QR code inside the gold frame',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: _statusError != null
                            ? AppTheme.crimson
                            : AppTheme.textPure,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // Bottom Camera Controls Bar (Torch & Flip Camera)
        Positioned(
          bottom: 16,
          left: 16,
          right: 16,
          child: Center(
            child: ValueListenableBuilder<MobileScannerState>(
              valueListenable: _scannerController,
              builder: (context, state, _) {
                final torchUnavailable =
                    state.torchState == TorchState.unavailable;
                final torchOn = state.torchState == TorchState.on;
                final isFront = state.cameraDirection == CameraFacing.front;

                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.obsidianGlassHeader,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: AppTheme.goldOutline),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!torchUnavailable) ...[
                        _ScannerControlButton(
                          icon: torchOn
                              ? Icons.flash_on_rounded
                              : Icons.flash_off_rounded,
                          label: torchOn ? 'Flash On' : 'Flash',
                          isActive: torchOn,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            unawaited(
                              _scannerController
                                  .toggleTorch()
                                  .catchError((_) {}),
                            );
                          },
                        ),
                        const SizedBox(width: 8),
                      ],
                      _ScannerControlButton(
                        icon: isFront
                            ? Icons.camera_front_rounded
                            : Icons.cameraswitch_rounded,
                        label: 'Flip',
                        isActive: false,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          unawaited(
                            _scannerController
                                .switchCamera()
                                .catchError((_) {}),
                          );
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _ScannerControlButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isActive;
  final VoidCallback onTap;

  const _ScannerControlButton({
    required this.icon,
    required this.label,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: isActive ? AppTheme.goldSubtleFill : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: isActive ? AppTheme.goldPrimary : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 17,
                color: isActive ? AppTheme.goldPrimary : AppTheme.textPure,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: isActive ? AppTheme.goldLight : AppTheme.textPure,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QrReticleOverlayPainter extends CustomPainter {
  final double scanProgress;
  final Color accentColor;

  _QrReticleOverlayPainter({
    required this.scanProgress,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double boxSize =
        (size.shortestSide * 0.68).clamp(180.0, 290.0);
    final Rect scanRect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2),
      width: boxSize,
      height: boxSize,
    );
    final RRect scanRRect =
        RRect.fromRectAndRadius(scanRect, const Radius.circular(20));

    // Dark obsidian surround with crisp transparent cutout
    final Path overlayPath = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(scanRRect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      overlayPath,
      Paint()..color = const Color(0x9E070A11),
    );

    // Subtle hairline border around scan square
    canvas.drawRRect(
      scanRRect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Refined Gold L-Corner Brackets
    final Paint bracketPaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;

    const double cornerLen = 28.0;
    const double r = 20.0;

    // Top-left
    canvas.drawPath(
      Path()
        ..moveTo(scanRect.left, scanRect.top + cornerLen)
        ..lineTo(scanRect.left, scanRect.top + r)
        ..quadraticBezierTo(
          scanRect.left,
          scanRect.top,
          scanRect.left + r,
          scanRect.top,
        )
        ..lineTo(scanRect.left + cornerLen, scanRect.top),
      bracketPaint,
    );
    // Top-right
    canvas.drawPath(
      Path()
        ..moveTo(scanRect.right - cornerLen, scanRect.top)
        ..lineTo(scanRect.right - r, scanRect.top)
        ..quadraticBezierTo(
          scanRect.right,
          scanRect.top,
          scanRect.right,
          scanRect.top + r,
        )
        ..lineTo(scanRect.right, scanRect.top + cornerLen),
      bracketPaint,
    );
    // Bottom-left
    canvas.drawPath(
      Path()
        ..moveTo(scanRect.left, scanRect.bottom - cornerLen)
        ..lineTo(scanRect.left, scanRect.bottom - r)
        ..quadraticBezierTo(
          scanRect.left,
          scanRect.bottom,
          scanRect.left + r,
          scanRect.bottom,
        )
        ..lineTo(scanRect.left + cornerLen, scanRect.bottom),
      bracketPaint,
    );
    // Bottom-right
    canvas.drawPath(
      Path()
        ..moveTo(scanRect.right - cornerLen, scanRect.bottom)
        ..lineTo(scanRect.right - r, scanRect.bottom)
        ..quadraticBezierTo(
          scanRect.right,
          scanRect.bottom,
          scanRect.right,
          scanRect.bottom - r,
        )
        ..lineTo(scanRect.right, scanRect.bottom - cornerLen),
      bracketPaint,
    );

    // Subtle Animated Gold Scan Sweep Line
    final double lineY =
        scanRect.top + 16 + (scanRect.height - 32) * scanProgress;
    final Rect lineRect = Rect.fromLTWH(
      scanRect.left + 16,
      lineY,
      scanRect.width - 32,
      2.0,
    );
    final Paint linePaint = Paint()
      ..shader = LinearGradient(
        colors: [
          accentColor.withValues(alpha: 0.0),
          accentColor.withValues(alpha: 0.85),
          accentColor.withValues(alpha: 0.0),
        ],
      ).createShader(lineRect);
    canvas.drawRect(lineRect, linePaint);
  }

  @override
  bool shouldRepaint(covariant _QrReticleOverlayPainter oldDelegate) =>
      oldDelegate.scanProgress != scanProgress ||
      oldDelegate.accentColor != accentColor;
}
