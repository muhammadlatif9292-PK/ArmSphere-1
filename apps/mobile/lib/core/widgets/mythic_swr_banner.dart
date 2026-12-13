import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../cache/mythic_swr_cache.dart';
import '../theme/app_theme.dart';
import '../utils/reduced_motion.dart';

/// Compact, non-blocking status bar for Cache-First / SWR surfaces.
///
/// - When refreshing cached data in the background: shows a subtle 2px
///   champagne-gold progress hairline + calm "Updating..." micro-label without
///   hiding or blocking current content.
/// - When a background refresh fails while cached data is visible: shows a
///   non-destructive Forged Mythic Slate amber banner retaining cached data
///   with an explicit Retry button.
class MythicSwrStatusBanner extends StatelessWidget {
  final SwrSurfaceMeta meta;
  final VoidCallback onRetry;
  final String refreshingLabel;
  final String errorLabel;

  const MythicSwrStatusBanner({
    super.key,
    required this.meta,
    required this.onRetry,
    this.refreshingLabel = 'Refreshing latest data…',
    this.errorLabel = 'Showing cached data · Refresh failed',
  });

  @override
  Widget build(BuildContext context) {
    if (!meta.isRefreshing && !meta.hasStaleError) {
      return const SizedBox.shrink();
    }

    if (meta.hasStaleError) {
      return Semantics(
        liveRegion: true,
        label: '$errorLabel. Tap retry to refresh.',
        child: Container(
          key: const ValueKey<String>('mythic_swr_stale_error_banner'),
          margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: AppTheme.forgedCard,
            borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
            border: Border.all(
              color: AppTheme.amber.withValues(alpha: 0.48),
              width: 1.0,
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                size: 16,
                color: AppTheme.amber,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  errorLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: AppTheme.fontBody,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  onRetry();
                },
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.mythicGoldLight,
                  minimumSize: const Size(52, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'Retry',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final reduced = ReducedMotion.isReduced(context);
    return Semantics(
      liveRegion: true,
      label: refreshingLabel,
      child: Container(
        key: const ValueKey<String>('mythic_swr_refreshing_banner'),
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: reduced
                  ? const SizedBox(
                      height: 2,
                      child: ColoredBox(color: AppTheme.mythicGold),
                    )
                  : const LinearProgressIndicator(
                      minHeight: 2,
                      color: AppTheme.mythicGold,
                      backgroundColor: AppTheme.forgedCard,
                    ),
            ),
            const SizedBox(height: 4),
            Text(
              refreshingLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: AppTheme.fontBody,
                fontSize: 11,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
