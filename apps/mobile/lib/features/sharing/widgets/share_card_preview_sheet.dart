import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/motion/armsphere_motion.dart';
import '../../../core/motion/armsphere_motion_primitives.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../models/share_card_models.dart';
import '../services/share_card_export_service.dart';

/// Native preview & share modal sheet for 9:16 Fighter, Matchup, and Official
/// Result share cards (MYTH-07).
///
/// Features:
/// - Live 9:16 preview inside a [RepaintBoundary] for off-screen PNG capture.
/// - Selectable Forged Gold / Noir Aura / Classic Titanium style toggle
///   available regardless of active app visual theme.
/// - Direct actions (no dead-end one-option intermediate sheet): Share Card,
///   Save Image, and Copy Profile/Dossier Link (Path A) or Copy Handle/Summary
///   (Path B).
class ShareCardPreviewSheet extends StatefulWidget {
  final String sheetTitle;
  final String fileBaseName;
  final String shareCaption;
  final String? copyableUrl;
  final String? fallbackCopyLabel;
  final String? fallbackCopyText;
  final bool allowStyleSwitch;
  final bool showCopyAction;
  final Widget Function(ShareCardVisualStyle style) cardBuilder;

  const ShareCardPreviewSheet({
    super.key,
    required this.sheetTitle,
    required this.fileBaseName,
    required this.shareCaption,
    required this.cardBuilder,
    this.copyableUrl,
    this.fallbackCopyLabel,
    this.fallbackCopyText,
    this.allowStyleSwitch = true,
    this.showCopyAction = true,
  });

  static Future<void> show({
    required BuildContext context,
    required String sheetTitle,
    required String fileBaseName,
    required String shareCaption,
    required Widget Function(ShareCardVisualStyle style) cardBuilder,
    String? copyableUrl,
    String? fallbackCopyLabel,
    String? fallbackCopyText,
    bool allowStyleSwitch = true,
    bool showCopyAction = true,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ShareCardPreviewSheet(
        sheetTitle: sheetTitle,
        fileBaseName: fileBaseName,
        shareCaption: shareCaption,
        cardBuilder: cardBuilder,
        copyableUrl: copyableUrl,
        fallbackCopyLabel: fallbackCopyLabel,
        fallbackCopyText: fallbackCopyText,
        allowStyleSwitch: allowStyleSwitch,
        showCopyAction: showCopyAction,
      ),
    );
  }

  @override
  State<ShareCardPreviewSheet> createState() => _ShareCardPreviewSheetState();
}

class _ShareCardPreviewSheetState extends State<ShareCardPreviewSheet> {
  final GlobalKey _repaintBoundaryKey = GlobalKey();
  ShareCardVisualStyle _selectedStyle = ShareCardVisualStyle.forgedGold;
  bool _busy = false;
  bool _savedJustNow = false;

  String get _resolvedFileName {
    final safeBase = widget.fileBaseName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_');
    return '${safeBase}_${_selectedStyle.name}.png';
  }

  Future<void> _handleShareImage() async {
    if (_busy) return;
    HapticFeedback.lightImpact();
    setState(() => _busy = true);
    try {
      var capture =
          await ShareCardExportService.captureBoundaryPng(_repaintBoundaryKey);
      if (!capture.isSuccess || capture.pngBytes == null) {
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
        capture = await ShareCardExportService.captureBoundaryPng(
          _repaintBoundaryKey,
        );
      }
      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      if (!capture.isSuccess || capture.pngBytes == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(
              capture.errorMessage ?? 'Could not capture share card image.',
            ),
            backgroundColor: tokens.combatCrimson,
          ),
        );
        return;
      }

      final result = await ShareCardExportService.shareCapturedCard(
        pngBytes: capture.pngBytes!,
        fileName: _resolvedFileName,
        shareText: widget.copyableUrl != null
            ? '${widget.shareCaption}\n${widget.copyableUrl}'
            : widget.shareCaption,
        subject: widget.sheetTitle,
      );
      if (!mounted) return;
      if (result.success) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(result.message),
            backgroundColor: tokens.semanticEmerald,
          ),
        );
      } else if (result.unsupportedPlatform) {
        // Clean fallback on unsupported platforms: copy share text/link so tap stays useful
        final copyPayload = widget.copyableUrl ??
            widget.fallbackCopyText ??
            widget.shareCaption;
        await Clipboard.setData(ClipboardData(text: copyPayload));
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: const Text(
              'Image rendered. Share details copied to clipboard.',
            ),
            backgroundColor: tokens.primaryAccent,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(result.message),
            backgroundColor: tokens.combatCrimson,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleSaveImage() async {
    if (_busy) return;
    HapticFeedback.lightImpact();
    setState(() => _busy = true);
    try {
      var capture =
          await ShareCardExportService.captureBoundaryPng(_repaintBoundaryKey);
      if (!capture.isSuccess || capture.pngBytes == null) {
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
        capture = await ShareCardExportService.captureBoundaryPng(
          _repaintBoundaryKey,
        );
      }
      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      if (!capture.isSuccess || capture.pngBytes == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(
              capture.errorMessage ?? 'Could not capture card image.',
            ),
            backgroundColor: tokens.combatCrimson,
          ),
        );
        return;
      }

      final result = await ShareCardExportService.saveCapturedCard(
        pngBytes: capture.pngBytes!,
        fileName: _resolvedFileName,
      );
      if (!mounted) return;
      if (result.success) {
        setState(() => _savedJustNow = true);
        Future<void>.delayed(const Duration(milliseconds: 1600), () {
          if (mounted) setState(() => _savedJustNow = false);
        });
      }
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text(result.message),
          backgroundColor:
              result.success ? tokens.semanticEmerald : tokens.semanticAmber,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleCopyAction() async {
    HapticFeedback.selectionClick();
    final tokens = ArmSphereThemeTokens.of(context);
    final url = widget.copyableUrl;
    if (url != null && url.isNotEmpty) {
      final safeUrl = PublicShareLinkConfig.assertSafePublicSharePayload(url);
      await Clipboard.setData(ClipboardData(text: safeUrl));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text('Public link copied to clipboard'),
          backgroundColor: tokens.semanticEmerald,
        ),
      );
      return;
    }

    final fallbackText =
        widget.fallbackCopyText?.trim().isNotEmpty == true
            ? widget.fallbackCopyText!.trim()
            : widget.shareCaption;
    await Clipboard.setData(ClipboardData(text: fallbackText));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      CrystalSnackBar(
        content: Text(
          '${widget.fallbackCopyLabel ?? 'Share summary'} copied to clipboard',
        ),
        backgroundColor: tokens.primaryAccent,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final media = MediaQuery.of(context);
    final mediaBasedMaxPreviewHeight =
        (media.size.height * 0.56).clamp(240.0, 520.0);

    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // When the sheet is hosted in a parent shorter than the media query
          // (e.g. split-screen or a standalone preview host), clamp the 9:16
          // preview to the space actually available so the action row stays
          // on screen instead of scrolling out of reach.
          final double maxPreviewHeight =
              constraints.maxHeight.isFinite
                  ? math.min(
                      mediaBasedMaxPreviewHeight,
                      constraints.maxHeight * 0.62,
                    )
                  : mediaBasedMaxPreviewHeight;

          return Container(
        decoration: BoxDecoration(
          color: tokens.modalSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(
            top: BorderSide(color: tokens.cardBorder, width: 1.0),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag Handle
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: tokens.textMuted.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Header
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.sheetTitle,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                        color: tokens.textPure,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: tokens.textMuted),
                  ),
                ],
              ),

              // Style Switcher (Forged Gold / Noir Aura / Classic Titanium)
              if (widget.allowStyleSwitch) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    for (final variant in ShareCardVisualStyle.values) ...[
                      if (variant != ShareCardVisualStyle.values.first)
                        const SizedBox(width: 8),
                      Expanded(
                        child: InkWell(
                          key: ValueKey<String>(
                            'share_card_style_${variant.name}',
                          ),
                          borderRadius: BorderRadius.circular(10),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _selectedStyle = variant);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: _selectedStyle == variant
                                  ? tokens.primaryAccent.withValues(alpha: 0.16)
                                  : tokens.cardSurface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _selectedStyle == variant
                                    ? tokens.primaryAccent
                                    : tokens.cardBorder,
                                width: _selectedStyle == variant ? 1.4 : 1.0,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              variant.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 11,
                                fontWeight: _selectedStyle == variant
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: _selectedStyle == variant
                                    ? tokens.primaryAccent
                                    : tokens.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
              ],

              // Live 9:16 Card Preview wrapped in RepaintBoundary with smooth cross-dissolve
              Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: maxPreviewHeight,
                    maxWidth: maxPreviewHeight * (9 / 16),
                  ),
                  child: SpecularCatchlightPass(
                    key: ValueKey<ShareCardVisualStyle>(_selectedStyle),
                    enabled: _selectedStyle == ShareCardVisualStyle.noirAura,
                    duration: ArmSphereMotion.noirAuraReveal,
                    borderRadius: BorderRadius.circular(18),
                    child: RepaintBoundary(
                      key: _repaintBoundaryKey,
                      child: AnimatedSwitcher(
                        duration: ArmSphereMotion.resolveFade(
                          context,
                          ArmSphereMotion.themeMorph,
                        ),
                        switchInCurve: ArmSphereMotion.knuckleAlignCurve,
                        switchOutCurve: ArmSphereMotion.popReverseCurve,
                        child: KeyedSubtree(
                          key: ValueKey<String>('card_${_selectedStyle.name}'),
                          child: widget.cardBuilder(_selectedStyle),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // Direct Action Row: Share Card + Save Image + Copy Link/Handle
              Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: ElevatedButton.icon(
                      key: const ValueKey<String>('share_card_native_share_btn'),
                      onPressed: _busy ? null : _handleShareImage,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: tokens.primaryAccent,
                        foregroundColor: const Color(0xFF0A0D14),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: _busy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFF0A0D14),
                              ),
                            )
                          : const Icon(Icons.ios_share_rounded, size: 18),
                      label: const Text(
                        'Share Card',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 4,
                    child: OutlinedButton.icon(
                      key: const ValueKey<String>('share_card_save_image_btn'),
                      onPressed: _busy ? null : _handleSaveImage,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: tokens.textPure,
                        side: BorderSide(color: tokens.cardBorder),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: AnimatedSwitcher(
                        duration: ArmSphereMotion.resolveFade(
                          context,
                          ArmSphereMotion.receiptSeal,
                        ),
                        child: Icon(
                          _savedJustNow
                              ? Icons.check_rounded
                              : Icons.download_rounded,
                          key: ValueKey<bool>(_savedJustNow),
                          size: 17,
                          color: _savedJustNow ? tokens.semanticEmerald : null,
                        ),
                      ),
                      label: Text(
                        _savedJustNow ? 'Saved' : 'Save',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                          color: _savedJustNow
                              ? tokens.semanticEmerald
                              : tokens.textPure,
                        ),
                      ),
                    ),
                  ),
                  if (widget.showCopyAction) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 4,
                      child: OutlinedButton.icon(
                        key: const ValueKey<String>('share_card_copy_action_btn'),
                        onPressed: _busy ? null : _handleCopyAction,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: tokens.primaryAccent,
                          side: BorderSide(
                            color: tokens.primaryAccent.withValues(alpha: 0.55),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.link_rounded, size: 17),
                        label: Text(
                          widget.copyableUrl != null
                              ? 'Copy Link'
                              : (widget.fallbackCopyLabel ?? 'Copy Handle'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w700,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      );
        },
      ),
    );
  }
}
