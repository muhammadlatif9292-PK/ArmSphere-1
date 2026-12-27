import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../utils/display_formatters.dart';
import '../utils/reduced_motion.dart';
import 'full_screen_media_viewer.dart';

/// Shared dual-theme Organization Crest Avatar.
///
/// Renders the organization's real uploaded logo (`http://` / `https://`)
/// inside a refined circular crest ring. When no logo has been uploaded yet
/// (or when network loading fails), gracefully renders a sharp metallic
/// monogram crest (e.g. `PAL`) — never a broken image placeholder.
class OrganizationCrestAvatar extends StatelessWidget {
  final String? logoUrl;
  final String? organizationName;
  final String? abbreviation;
  final double size;
  final Color? borderColor;
  final double? borderWidth;
  final bool showGlow;
  final String? semanticLabel;
  final bool enableFullScreenViewer;

  const OrganizationCrestAvatar({
    super.key,
    this.logoUrl,
    this.organizationName,
    this.abbreviation,
    this.size = 44,
    this.borderColor,
    this.borderWidth,
    this.showGlow = false,
    this.semanticLabel,
    this.enableFullScreenViewer = false,
  });

  bool _hasValidNetworkLogo(String? raw) {
    if (raw == null) return false;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    final lower = trimmed.toLowerCase();
    return lower.startsWith('https://') || lower.startsWith('http://');
  }

  String _resolveMonogram() {
    final abbr = ArmSphereFormatters.formatOrganizationAbbreviation(
      organizationName,
      explicitAbbreviation: abbreviation,
      fallback: 'ORG',
    ).trim();
    if (abbr.isEmpty) return 'ORG';
    final clean = abbr.replaceAll(RegExp(r'\s+'), '');
    return clean.length > 4 ? clean.substring(0, 4).toUpperCase() : clean.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final resolvedBorderColor = borderColor ??
        tokens.primaryAccent.withValues(alpha: tokens.isLight ? 0.72 : 0.78);
    final resolvedBorderWidth = borderWidth ?? (size >= 64 ? 1.8 : 1.25);
    final hasLogo = _hasValidNetworkLogo(logoUrl);
    final monogram = _resolveMonogram();
    final label = semanticLabel ??
        ((organizationName?.trim().isNotEmpty ?? false)
            ? '${organizationName!.trim()} crest'
            : 'Organization crest');

    final innerSize = (size - resolvedBorderWidth * 2).clamp(12.0, double.infinity);
    final heroTag = enableFullScreenViewer
        ? 'org_crest_${organizationName ?? monogram}_${logoUrl ?? 'mono'}'
        : null;

    final crestContent = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: tokens.denseCardSurface,
        border: Border.all(
          color: resolvedBorderColor,
          width: resolvedBorderWidth,
        ),
        boxShadow: showGlow
            ? [
                BoxShadow(
                  color: tokens.primaryAccent
                      .withValues(alpha: tokens.isLight ? 0.16 : 0.24),
                  blurRadius: size * 0.24,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
      child: ClipOval(
        child: hasLogo
            ? Image.network(
                logoUrl!.trim(),
                width: innerSize,
                height: innerSize,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                frameBuilder: (ctx, child, frame, wasSynchronouslyLoaded) {
                  if (wasSynchronouslyLoaded || ReducedMotion.isReduced(ctx)) {
                    return child;
                  }
                  return AnimatedOpacity(
                    opacity: frame == null ? 0.0 : 1.0,
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    child: child,
                  );
                },
                errorBuilder: (_, __, ___) => _MetallicMonogramFallback(
                  monogram: monogram,
                  size: innerSize,
                ),
                loadingBuilder: (context, child, loadingProgress) {
                  if (loadingProgress == null) return child;
                  return _MetallicMonogramFallback(
                    monogram: monogram,
                    size: innerSize,
                  );
                },
              )
            : _MetallicMonogramFallback(
                monogram: monogram,
                size: innerSize,
              ),
      ),
    );

    if (!enableFullScreenViewer) {
      return Semantics(
        image: true,
        label: label,
        child: crestContent,
      );
    }

    return Semantics(
      button: true,
      image: true,
      label: '$label. Tap to view full screen',
      child: GestureDetector(
        onTap: () {
          FullScreenMediaViewer.show(
            context,
            imageUrl: hasLogo ? logoUrl!.trim() : null,
            title: organizationName?.trim().isNotEmpty == true
                ? organizationName!.trim()
                : 'Organization Crest',
            fallbackMonogram: monogram,
            heroTag: heroTag,
          );
        },
        child: Hero(tag: heroTag!, child: crestContent),
      ),
    );
  }
}

class _MetallicMonogramFallback extends StatelessWidget {
  final String monogram;
  final double size;

  const _MetallicMonogramFallback({
    required this.monogram,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final fontSize = (size * (monogram.length >= 4 ? 0.25 : 0.30)).clamp(7.0, 26.0);
    final textColor = tokens.isLight
        ? tokens.primaryAccent
        : tokens.primaryAccentLight;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: tokens.isLight
              ? [
                  tokens.cardSurface,
                  tokens.recessedSurface,
                ]
              : [
                  const Color(0xFF1F1B14),
                  const Color(0xFF0E0D0B),
                ],
        ),
      ),
      alignment: Alignment.center,
      padding: EdgeInsets.all((size * 0.08).clamp(1.0, 6.0)),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          monogram,
          maxLines: 1,
          softWrap: false,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: fontSize,
            fontWeight: FontWeight.w900,
            letterSpacing: monogram.length >= 4 ? 0.3 : 0.8,
            color: textColor,
          ),
        ),
      ),
    );
  }
}
