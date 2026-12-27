import 'package:flutter/material.dart';
import '../routing/page_transitions.dart';
import '../widgets/crystal_glass_nav_controls.dart';
import 'armsphere_theme_tokens.dart';

export 'armsphere_theme_tokens.dart';

/// ArmSphere Design System & Theme Engine
///
/// Authoritative theme token definitions grounded in `docs/design/07_COLOR_AND_THEME_TOKENS.md`
/// and `docs/design/06_DESIGN_SYSTEM.md`.
///
/// Features:
/// - 4-tier surface architecture (void -> background -> cardSurface -> elevatedSurface)
/// - Mathematically verified WCAG AA / AAA contrast ratios
/// - Normalized spatial grid (8dp base) and border radii (8dp, 12dp, 16dp)
/// - Directional 4-stop image text scrims
/// - Centralized Material 3 ThemeData with form, button, and card decorators
class AppTheme {
  // ---------------------------------------------------------------------------
  // 1. Foundational Canvas & Surface Tiers (Forged Mythic Slate Canonical System)
  // ---------------------------------------------------------------------------
  /// Canonical Forged Mythic volcanic obsidian canvas (#090705).
  static const Color mythicCanvas = Color(0xFF090705);

  /// Ultimate dark canvas void background (#090705) - Deepest architectural foundation.
  static const Color voidBackground = mythicCanvas;

  /// Forged roasted-charcoal card fill (#140E0A @ 78%) - Warm volcanic obsidian.
  static const Color forgedCard = Color(0xC7140E0A);

  /// Dense legibility obsidian card fill (#16100C @ 88%) for dense forms & busy bright zones.
  static const Color forgedDenseCard = Color(0xE016100C);

  /// Backward-compatible alias for forgedCard.
  static const Color forgedCardSurface = forgedCard;

  /// Forged card brushed warm-gold outer border (#E6C274 @ 28%).
  static const Color forgedCardBorder = Color(0x47E6C274);

  /// Forged card warm golden top specular catchlight (#EAD090 @ 36%).
  static const Color forgedCardTopHairline = Color(0x5CEAD090);

  /// Forged roasted obsidian modal / sheet surface (#120D09 @ 96%).
  static const Color forgedModalSurface = Color(0xF5120D09);

  /// Restrained warm ember accent (#2A180D) - Used sparingly in active capsules & subtle vignettes.
  static const Color warmEmber = Color(0xFF2A180D);

  /// Restrained warm ember translucent vignette wash.
  static const Color emberWash = Color(0x882A180D);

  /// Forged 5-tab floating navigation capsule tokens (zero BackdropFilter).
  static const Color forgedNavCapsule = Color(0xEB100B08);
  static const Color forgedNavBorder = Color(0x52D4AF5A);
  static const Color forgedNavTopHairline = Color(0x61F5D27F);
  static const Color forgedNavActiveFill = Color(0x3DD4AF5A);
  static const Color forgedNavActiveBorder = mythicGoldLight;
  static const Color forgedNavActiveIcon = Color(0xFFFFE4A0);
  static const Color forgedNavInactiveIcon = Color(0xFFD8CFC2);

  /// Forged sub-screen AppBar smoked obsidian surface (~86% #0B0806, zero BackdropFilter).
  static const Color forgedAppBarSurface = Color(0xDB0B0806);

  /// Viewport base background (#050507) - Pure neutral jet-obsidian substrate (zero navy tint).
  static const Color background = Color(0xFF050507);

  /// Pure Obsidian Graphite (#050507)
  static const Color graphite = Color(0xFF050507);

  /// Translucent crystal jet-obsidian card container (~50% pure obsidian).
  static const Color titanium = Color(0x80060608);

  /// Smoked-Obsidian Crystal Glass card surface -> 100% Pure Crystal Transparent.
  static const Color cardSurface = Colors.transparent;

  /// Primary surface token (mapped to cardSurface).
  static const Color surface = Colors.transparent;

  /// Elevated action cell / secondary interactive container -> 100% Pure Crystal Transparent.
  static const Color elevatedSurface = Colors.transparent;

  /// Backward-compatible alias for elevatedSurface.
  static const Color surfaceElevated = Colors.transparent;

  /// Translucent obsidian glass header/elevated substrate (~88% pure obsidian).
  static const Color silverPlane = Color(0xE0070709);

  /// Recessed translucent obsidian well surface (~30% pure obsidian).
  static const Color brushedSteel = Color(0x4D050507);

  /// Recessed inner well container -> 100% Pure Crystal Transparent.
  static const Color recessedSurface = Colors.transparent;

  /// Crystal Wireframe Card Boundary (13% white = 0x21FFFFFF).
  static const Color borderTitanium = Color(0x21FFFFFF);

  /// Metallic specular upper-edge highlight border (rgba(255, 255, 255, 0.28) = 0x47FFFFFF).
  static const Color borderHighlight = Color(0x47FFFFFF);

  /// Structural card and container border (13% white = 0x21FFFFFF).
  static const Color border = Color(0x21FFFFFF);

  /// Muted structural divider for internal row separators (11% white = 0x1CFFFFFF).
  static const Color borderMuted = Color(0x1CFFFFFF);

  /// Subtle structural divider for secondary separators & recessed inner wells (13% white = 0x21FFFFFF).
  static const Color borderSubtle = Color(0x21FFFFFF);

  /// Elevated bright divider for focused states.
  static const Color borderLight = Color(0x47FFFFFF);

  /// Backward-compatible alias for structural card border.
  static const Color cardBorder = border;

  /// Obsidian rim border token (13% white specular sheen).
  static const Color obsidianRimBorder = Color(0x21FFFFFF);

  /// Obsidian background color token.
  static const Color obsidian = mythicCanvas;

  /// Smoked obsidian glass surface token -> 100% Pure Crystal Transparent.
  static const Color smokedObsidianGlass = Colors.transparent;

  /// Backward-compatible alias for cardSurface.
  static const Color cardBackground = cardSurface;

  /// Backward-compatible alias for background (#050507).
  static const Color surfaceDark = background;

  /// Canonical G6 overlay surface (#0A0A0D at 94% opacity) for dialogs,
  /// bottom sheets, dropdown menus, popup menus, and date/time pickers.
  static const Color overlayG6Surface = Color(0xF00A0A0D);

  /// Canonical G6 overlay border (rgba(255, 255, 255, 0.14) = 0x24FFFFFF).
  static const Color overlayG6Border = Color(0x24FFFFFF);

  /// Canonical G6 backdrop scrim (70% black = 0xB3000000).
  static const Color overlayG6Barrier = Color(0xB3000000);

  /// Canonical scrimmed dark obsidian glass card fill (~78% #140E0A) for
  /// legible multi-row data cards & containers with crisp background separation.
  static const Color scrimmedCardSurface = Color(0xC7140E0A);

  /// Grounded obsidian glass card base (~80% #120D0A).
  static const Color obsidianGlassCard = Color(0xCC120D0A);

  /// Deep frosted obsidian glass header/dialog/dropdown substrate (~92% #0B0908).
  static const Color obsidianGlassHeader = Color(0xEB0B0908);

  /// Recessed obsidian well for inner tiles, inputs & stat pods (~85% #0E0A07).
  static const Color obsidianGlassWell = Color(0xD90E0A07);

  /// Subtle translucent hairline border (18% white).
  static const Color obsidianGlassBorder = Color(0x2EFFFFFF);

  /// Teams & Clubs gold border/outline token (45% Champagne Gold #D4AF5A).
  static const Color goldOutline = Color(0x73D4AF5A);

  /// Teams & Clubs subtle gold glass fill (13% Champagne Gold #D4AF5A).
  static const Color goldSubtleFill = Color(0x22D4AF5A);

  /// Teams & Clubs dark gold obsidian action button fill (~80% deep obsidian-gold).
  static const Color goldActionFill = Color(0xCC18120B);

  /// Canonical Forged Mythic dark obsidian AppBar surface (~72% #090705).
  static const Color frostedAppBarSurface = forgedAppBarSurface;

  /// Neutral platinum-silver accent token (backwards alias; live scorepads use Blue Corner).
  static const Color cornerWhiteAccent = Color(0xFFE2E8F0);

  /// Standardized Gold Standard primary button style (24k Championship Gold).
  static ButtonStyle get primaryGoldButtonStyle => ElevatedButton.styleFrom(
        backgroundColor: goldPrimary,
        foregroundColor: voidBackground,
        disabledBackgroundColor: const Color(0x40D4AF5A),
        disabledForegroundColor: textMuted,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        textStyle: const TextStyle(
          fontFamily: fontDisplay,
          fontWeight: FontWeight.w800,
          fontSize: 14,
          letterSpacing: 0.4,
        ),
      );

  /// Standardized Gold Standard destructive button style (Competition Crimson).
  static ButtonStyle get destructiveCrimsonButtonStyle => ElevatedButton.styleFrom(
        backgroundColor: crimson,
        foregroundColor: textPure,
        disabledBackgroundColor: const Color(0x40E23B3B),
        disabledForegroundColor: textMuted,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        textStyle: const TextStyle(
          fontFamily: fontDisplay,
          fontWeight: FontWeight.w800,
          fontSize: 14,
          letterSpacing: 0.4,
        ),
      );

  /// Standardized Gold Standard neutral dark glass button style.
  static ButtonStyle get neutralDarkGlassButtonStyle => ElevatedButton.styleFrom(
        backgroundColor: scrimmedCardSurface,
        foregroundColor: textPure,
        disabledBackgroundColor: const Color(0x800B0F18),
        disabledForegroundColor: textMuted,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        side: const BorderSide(color: overlayG6Border, width: 1.0),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        textStyle: const TextStyle(
          fontFamily: fontDisplay,
          fontWeight: FontWeight.w700,
          fontSize: 14,
          letterSpacing: 0.3,
        ),
      );

  // ---------------------------------------------------------------------------
  // 2. Accents & Semantics (Forged Mythic Slate Illumination)
  // ---------------------------------------------------------------------------
  /// Combat Ember Crimson (#DC2626) - Restricted to matchup/red-corner & live-bout contexts.
  static const Color combatEmberCrimson = Color(0xFFDC2626);

  /// Competition Crimson (#E23B3B) - Compatibility alias for existing competitive accents.
  static const Color crimson = Color(0xFFE23B3B);
  static const Color crimsonPrimary = Color(0xFFE23B3B);
  static const Color primaryAccent = crimson;
  static const Color primaryRed = crimson;
  static const Color combatCrimson = combatEmberCrimson;
  static const Color competitionCrimson = crimson;

  /// Restrained 12% Crimson glow.
  static const Color crimsonGlow = Color(0x1FDC2626);

  /// Forged Mythic Champagne Gold gradient family (#F2CE7E -> #D4AF5A -> #9E7424).
  static const Color mythicGoldLight = Color(0xFFF2CE7E);
  static const Color mythicGold = Color(0xFFD4AF5A);
  static const Color mythicGoldDeep = Color(0xFF9E7424);

  /// Canonical Forged Mythic Champagne Gold linear gradient.
  static const LinearGradient mythicGoldGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[
      mythicGoldLight,
      mythicGold,
      mythicGoldDeep,
    ],
  );

  /// Championship Champagne Gold (#D4AF5A) - Harmonized across all roles and tokens.
  static const Color goldPrimary = mythicGold;
  static const Color goldLight = mythicGoldLight;
  static const Color goldDark = mythicGoldDeep;
  static const Color championshipGold = goldPrimary;

  /// Restrained 10% Gold Halo glow.
  static const Color goldGlow = Color(0x1AD4AF5A);

  /// Glacial Steel-Blue (#38BDF8) - Restricted to matchup blue-corner & live telemetry.
  static const Color glacialSteelBlue = Color(0xFF38BDF8);

  /// Electric Cyan (#38BDF8) - Compatibility alias for glacialSteelBlue.
  static const Color cyan = glacialSteelBlue;
  static const Color cyanAccent = cyan;
  static const Color activeCyan = cyan;
  static const Color cyanLight = Color(0xFF7DD3FC);
  static const Color info = cyan;
  static const Color electricCyan = cyan;

  /// Restrained 12% Cyan glow.
  static const Color cyanGlow = Color(0x1F38BDF8);

  /// Championship Jade (#7CD4AE) - Refined muted emerald for truthful verified/active states.
  static const Color emerald = Color(0xFF7CD4AE);
  static const Color success = emerald;
  static const Color verifiedEmerald = emerald;

  /// Championship Jade badge fill (#0D261E @ 48%) and border (#3B8266 @ 38%).
  static const Color jadeBadgeSurface = Color(0x7A0D261E);
  static const Color jadeBadgeBorder = Color(0x613B8266);

  /// Restrained 12% Championship Jade glow.
  static const Color emeraldGlow = Color(0x1F3B8266);

  /// Semantic Provisional Amber (#F59E0B) - Reserved for pending, provisional, or diagnostic mismatch states.
  static const Color amber = Color(0xFFF59E0B);
  static const Color provisionalAmber = amber;

  /// Unified Warning / Secondary Gold (#D4AF5A) harmonized to Champagne Gold.
  static const Color warning = goldPrimary;
  static const Color secondaryAccent = goldPrimary;

  /// High-contrast Orange (#F97316).
  static const Color accentOrange = Color(0xFFF97316);
  static const Color primaryOrange = accentOrange;

  /// High-contrast Coral Red (#FF4D4D) - Explicit errors, field rejections.
  static const Color error = Color(0xFFFF4D4D);

  /// Distinct Purple (#C084FC) - Public event and grassroots indicator.
  static const Color highlightPurple = Color(0xFFC084FC);

  // ---------------------------------------------------------------------------
  // 2B. WCAG Contrast Ratio Utilities (Pure Verification Helpers)
  // ---------------------------------------------------------------------------
  /// Computes WCAG 2.1 contrast ratio (`1.0` to `21.0`) between [foreground] and [background].
  static double contrastRatio(Color foreground, Color background) {
    final l1 = foreground.computeLuminance();
    final l2 = background.computeLuminance();
    final lighter = l1 > l2 ? l1 : l2;
    final darker = l1 > l2 ? l2 : l1;
    return (lighter + 0.05) / (darker + 0.05);
  }

  /// Returns `true` when [foreground] over [background] meets WCAG AA
  /// (`>= 4.5` normal text, `>= 3.0` large text / UI graphics).
  static bool meetsWcagAa(
    Color foreground,
    Color background, {
    bool largeText = false,
  }) {
    final threshold = largeText ? 3.0 : 4.5;
    return contrastRatio(foreground, background) >= threshold;
  }

  // ---------------------------------------------------------------------------
  // 3. Crystal Glassmorphic / Glossmorphic Surface Tokens (100% Transparent)
  // ---------------------------------------------------------------------------
  /// Pure Crystal Transparent card surface.
  static const Color smokedCardSurface = Colors.transparent;

  /// Pure Crystal Transparent elevated card surface.
  static const Color smokedCardSurfaceElevated = Colors.transparent;

  /// Pure Crystal Transparent inner well surface for inputs, stat boxes & empty wells.
  static const Color glassSurface = Colors.transparent;

  /// Pure Crystal Transparent surface plane.
  static const Color glassSurfaceHeavy = Colors.transparent;
  static const Color glassSurfaceHigh = glassSurfaceHeavy;

  /// Pure Crystal Transparent floating plane.
  static const Color glassSurfaceLight = Colors.transparent;

  /// Crisp light-catching wireframe border (22% white reflection = 0x38FFFFFF).
  static const Color glassBorder = Color(0x38FFFFFF);

  /// Upper-crest specular glass highlight line (38% white reflection = 0x61FFFFFF).
  static const Color glassBorderSpecular = Color(0x61FFFFFF);

  /// Universal crisp text shadow for 100% readability over transparent wireframe cards.
  static const List<Shadow> crystalTextShadows = [
    Shadow(
      color: Color(0xE6000000),
      blurRadius: 6,
      offset: Offset(0, 1),
    ),
  ];

  // ---------------------------------------------------------------------------
  // 4. Neutral Typography & Readability (WCAG AAA >= 7.0:1 / AA >= 4.5:1)
  // ---------------------------------------------------------------------------
  /// Pure white (#FFFFFF) - Ultra-high emphasis numeric displays & headings.
  static const Color textPure = Color(0xFFFFFFFF);

  /// High-emphasis primary text (#F7F2EA) - Warm alabaster white.
  static const Color textPrimary = Color(0xFFF7F2EA);

  /// Medium-emphasis secondary text (#CFC5B6) - High-readability warm silver-stone.
  static const Color textSecondary = Color(0xFFCFC5B6);

  /// Muted metadata & caption text (#A89C8E) - WCAG-AA verified warm parchment ash.
  static const Color textMuted = Color(0xFFA89C8E);

  // ---------------------------------------------------------------------------
  // 5. Shimmer & Atmospheric Background Constants
  // ---------------------------------------------------------------------------
  /// Base placeholder skeleton color (#151B24).
  static const Color shimmerBase = Color(0xFF151B24);

  /// Shimmer highlight wave color (#1E2836).
  static const Color shimmerHighlight = Color(0xFF1E2836);

  /// Ambient background particle glow (shell-level decoration, 0x0F1B2A4A).
  static const Color ambientGlow = Color(0x0F1B2A4A);

  // ---------------------------------------------------------------------------
  // 5. Spacing Scale (8dp Normalized Grid)
  // ---------------------------------------------------------------------------
  static const double space2 = 2.0;
  static const double space4 = 4.0;
  static const double space6 = 6.0;
  static const double space8 = 8.0;
  static const double space10 = 10.0;
  static const double space12 = 12.0;
  static const double space14 = 14.0;
  static const double space16 = 16.0;
  static const double space20 = 20.0;
  static const double space24 = 24.0;
  static const double space28 = 28.0;
  static const double space32 = 32.0;
  static const double space40 = 40.0;
  static const double space48 = 48.0;
  static const double space64 = 64.0;

  // ---------------------------------------------------------------------------
  // 6. Border Radius Scale
  // ---------------------------------------------------------------------------
  /// 8dp - Compact tags, badges, scorepad chips, and inner selectors.
  static const double radiusSmall = 8.0;

  /// 12dp - Standard cards, text form fields, dialog boxes, and action buttons.
  static const double radiusMedium = 12.0;

  /// 16dp - Modal bottom sheets, hero cards, and tournament banners.
  static const double radiusLarge = 16.0;

  /// 24dp - Specialized floating dialogs and prominent action sheets.
  static const double radiusXLarge = 24.0;

  /// 999dp - Circular avatars and small indicator pills ONLY.
  /// BANNED: Never use radiusCircular on primary form action buttons.
  static const double radiusCircular = 999.0;

  // ---------------------------------------------------------------------------
  // 7. Motion & Duration Tiers (docs/design/11_MOTION_SYSTEM.md)
  // ---------------------------------------------------------------------------
  /// Level 0: Micro Feedback (120ms) - Tap down, scale depression, score increment.
  static const Duration durationMicro = Duration(milliseconds: 120);

  /// Level 1: Local Transitions (220ms) - Sheet opens, accordion expand, chip filter.
  static const Duration durationLocal = Duration(milliseconds: 220);

  /// Level 2: Navigation Routes (280ms) - Push/pop page transitions.
  static const Duration durationRoute = Duration(milliseconds: 280);

  /// Level 3: Feature Moments (500ms) - Match win, ELO count-up, bracket pan snap.
  static const Duration durationFeature = Duration(milliseconds: 500);

  /// Level 4: Cinematic Moments (900ms) - Splash boot, championship crowning.
  static const Duration durationCinematic = Duration(milliseconds: 900);

  /// Standard backward-compatible animation duration (300ms).
  static const Duration animationNormal = Duration(milliseconds: 300);

  // ---------------------------------------------------------------------------
  // 8. Typography Fonts (Verified in assets/fonts/)
  // ---------------------------------------------------------------------------
  /// SpaceGrotesk: Display headings, numbers, scores, ELO ratings, and monospace counters.
  static const String fontDisplay = 'SpaceGrotesk';

  /// Inter: High-legibility UI prose, form labels, body text, and captions.
  static const String fontBody = 'Inter';

  /// Monospace / Numeric font family.
  static const String fontMono = 'SpaceGrotesk';

  // ---------------------------------------------------------------------------
  // 9. Shadows & Directional Halos (BlurStyle.outer for transparent cards)
  // ---------------------------------------------------------------------------
  /// Active / Live card outer rim glow.
  static BoxShadow liveGlow() {
    return BoxShadow(
      color: primaryAccent.withValues(alpha: 0.3),
      blurRadius: 8.0,
      spreadRadius: 1.0,
      blurStyle: BlurStyle.outer,
    );
  }

  /// Restrained Champagne Gold outer halo for championship cards.
  static BoxShadow goldHalo() {
    return BoxShadow(
      color: goldPrimary.withValues(alpha: 0.25),
      blurRadius: 16.0,
      spreadRadius: 1.0,
      blurStyle: BlurStyle.outer,
    );
  }

  /// Restrained Luminous Cyan outer halo for active table telemetry.
  static BoxShadow cyanHalo() {
    return BoxShadow(
      color: cyanAccent.withValues(alpha: 0.25),
      blurRadius: 12.0,
      spreadRadius: 1.0,
      blurStyle: BlurStyle.outer,
    );
  }

  /// Competition Crimson outer halo for active bouts and critical actions.
  static BoxShadow crimsonHalo() {
    return BoxShadow(
      color: crimson.withValues(alpha: 0.28),
      blurRadius: 14.0,
      spreadRadius: 1.0,
      blurStyle: BlurStyle.outer,
    );
  }

  /// Verified Emerald outer halo for cleared states and certifications.
  static BoxShadow emeraldHalo() {
    return BoxShadow(
      color: emerald.withValues(alpha: 0.25),
      blurRadius: 12.0,
      spreadRadius: 1.0,
      blurStyle: BlurStyle.outer,
    );
  }

  /// Zero-fill outer shadow for transparent cards (prevents BoxShadow grey-fill bug).
  static BoxShadow cardShadow() {
    return const BoxShadow(
      color: Colors.transparent,
      blurRadius: 0.0,
      blurStyle: BlurStyle.outer,
    );
  }

  /// Zero-fill outer shadow for transparent cards.
  static BoxShadow titaniumShadow() {
    return const BoxShadow(
      color: Colors.transparent,
      blurRadius: 0.0,
      blurStyle: BlurStyle.outer,
    );
  }

  /// Zero-fill outer shadow for floating crystal dock.
  static BoxShadow glassDockShadow() {
    return const BoxShadow(
      color: Colors.transparent,
      blurRadius: 0.0,
      blurStyle: BlurStyle.outer,
    );
  }

  // ---------------------------------------------------------------------------
  // 10. Pure Crystal Transparent Gradients & Surface Shaders
  // ---------------------------------------------------------------------------
  /// 100% Transparent gradient token (backward-compatible constant).
  static const LinearGradient machinedTitaniumGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Colors.transparent,
      Colors.transparent,
    ],
  );

  /// 100% Transparent secondary gradient token.
  static const LinearGradient brushedSteelGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Colors.transparent,
      Colors.transparent,
    ],
  );

  /// 100% Transparent hero banner gradient token.
  static const LinearGradient cinematicBannerGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Colors.transparent,
      Colors.transparent,
    ],
  );

  /// 100% Transparent upcoming match gradient token.
  static const LinearGradient upcomingMatchGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Colors.transparent,
      Colors.transparent,
    ],
  );

  /// 100% Transparent glass sheen gradient token.
  static const LinearGradient glassSheenGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Colors.transparent,
      Colors.transparent,
    ],
  );

  /// Competition Crimson directional gradient.
  static const LinearGradient competitionCrimsonGradient = LinearGradient(
    colors: [
      Color(0xFFFF5252),
      Color(0xFFE23B3B),
      Color(0xFF9E1F1F),
    ],
  );

  /// Championship Champagne Gold directional gradient.
  static const LinearGradient championshipGoldGradient = LinearGradient(
    colors: [
      Color(0xFFF2CE7E),
      Color(0xFFD4AF5A),
      Color(0xFF9E7424),
    ],
  );

  /// Electric Cyan telemetry gradient.
  static const LinearGradient electricCyanGradient = LinearGradient(
    colors: [
      Color(0xFF7DD3FC),
      Color(0xFF38BDF8),
      Color(0xFF0284C7),
    ],
  );

  /// Championship Jade status gradient.
  static const LinearGradient verifiedEmeraldGradient = LinearGradient(
    colors: [
      Color(0xFF9BE3C4),
      Color(0xFF7CD4AE),
      Color(0xFF3B8266),
    ],
  );

  /// Grounded Optical Glass Card Box Decoration (warm charcoal tint, crisp edge & soft shadow).
  static BoxDecoration machinedTitaniumDecoration({
    double radius = 18.0,
    Color? borderColor,
    Color? customBackground,
    List<BoxShadow>? customShadow,
    Color? accentGlow,
  }) {
    return BoxDecoration(
      color: customBackground ?? forgedCard,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: borderColor ??
            (accentGlow != null
                ? accentGlow.withValues(alpha: 0.45)
                : const Color(0x2EFFFFFF)),
        width: 1.0,
      ),
      boxShadow: customShadow ??
          [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.34),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
            if (accentGlow != null)
              BoxShadow(
                color: accentGlow.withValues(alpha: 0.12),
                blurRadius: 14,
                spreadRadius: -2,
              ),
          ],
    );
  }

  /// Grounded Optical Glass Box Decoration for compact cards & controls.
  static BoxDecoration brushedSteelDecoration({
    double radius = 14.0,
    Color? borderColor,
    List<BoxShadow>? customShadow,
  }) {
    return BoxDecoration(
      color: obsidianGlassWell,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: borderColor ?? const Color(0x2EFFFFFF),
        width: 1.0,
      ),
      boxShadow: customShadow ?? const [],
    );
  }

  /// Grounded Optical Glass Outer Card Box Decoration.
  static BoxDecoration smokedGlassDecoration({
    double radius = 18.0,
    double? borderRadius,
    Color? borderColor,
    Color? surfaceColor,
    List<BoxShadow>? customShadow,
  }) {
    final effectiveRadius = borderRadius ?? radius;
    return BoxDecoration(
      color: surfaceColor ?? forgedCard,
      borderRadius: BorderRadius.circular(effectiveRadius),
      border: Border.all(
        color: borderColor ?? const Color(0x30FFFFFF),
        width: 1.0,
      ),
      boxShadow: customShadow ??
          [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.32),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
    );
  }

  /// Grounded Inner Well Decoration (`radius: 14`, `1px` crisp rim).
  static BoxDecoration recessedObsidianWellDecoration({
    double radius = 14.0,
    double? borderRadius,
    Color? borderColor,
    Color? backgroundColor,
  }) {
    final effectiveRadius = borderRadius ?? radius;
    return BoxDecoration(
      color: backgroundColor ?? obsidianGlassWell,
      borderRadius: BorderRadius.circular(effectiveRadius),
      border: Border.all(
        color: borderColor ?? const Color(0x2EFFFFFF),
        width: 1.0,
      ),
      boxShadow: const [],
    );
  }

  // ---------------------------------------------------------------------------
  // 11. Gradient Scrims (docs/design/35_MEDIA_ART_DIRECTION.md)
  // ---------------------------------------------------------------------------
  /// Directional 4-stop hero gradient scrim so 9:16 stage artwork shines through transparent cards.
  static BoxDecoration heroScrim() {
    return const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0.0, 0.45, 0.78, 1.0],
        colors: [
          Color(0x00000000),
          Color(0x00000000),
          Color(0x40000000),
          Color(0x73000000),
        ],
      ),
    );
  }

  /// Radial vignette scrim for athlete profile cutouts and Tale of the Tape.
  static BoxDecoration cutoutRadialScrim() {
    return const BoxDecoration(
      gradient: RadialGradient(
        center: Alignment(0.0, -0.2),
        radius: 0.85,
        stops: [0.30, 0.70, 1.0],
        colors: [
          Color(0x00000000),
          Color(0x40000000),
          Color(0x73000000),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 12. Material 3 ThemeData Specification (Dual Visual Theme Engine)
  // ---------------------------------------------------------------------------
  /// Default dark theme delegating to [kDefaultArmSphereVisualTheme] with
  /// [ArmSphereThemeTokens] attached as a [ThemeExtension].
  static ThemeData get darkTheme => themeFor(kDefaultArmSphereVisualTheme);

  /// Independently calibrated warm-stone Light Theme with [ArmSphereThemeTokens.lightArena]
  /// attached as a [ThemeExtension].
  static ThemeData get lightTheme => themeFor(
        kDefaultArmSphereVisualTheme,
        brightness: Brightness.light,
      );

  /// Builds the full Material 3 [ThemeData] for [visualTheme]
  /// (`classicArena` or `forgedMythic`) and [brightness], attaching
  /// [ArmSphereThemeTokens] as the canonical dynamic token source of truth.
  static ThemeData themeFor(
    ArmSphereVisualTheme visualTheme, {
    Brightness brightness = Brightness.dark,
  }) {
    final tokens = ArmSphereThemeTokens.forTheme(
      visualTheme,
      brightness: brightness,
    );
    final bool isLight = tokens.isLight;
    final Color accentPrimary = tokens.primaryAccent;
    final Color modalFill = tokens.modalSurface;
    final Color canvasFill = tokens.canvas;
    final Color accentBorder = accentPrimary.withValues(alpha: isLight ? 0.42 : 0.45);
    final Color accentTrack = accentPrimary.withValues(alpha: 0.16);
    final List<Shadow>? textShadows = tokens.adaptiveTextShadows;
    final Color dividerTint = isLight ? tokens.cardBorder : const Color(0x26FFFFFF);

    final ColorScheme colorScheme = isLight
        ? ColorScheme.light(
            surface: modalFill,
            surfaceContainerLowest: canvasFill,
            surfaceContainerLow: tokens.cardSurface,
            surfaceContainer: modalFill,
            surfaceContainerHigh: tokens.denseCardSurface,
            surfaceContainerHighest: tokens.recessedSurface,
            primary: accentPrimary,
            secondary: tokens.primaryAccentLight,
            error: tokens.combatCrimson,
            onSurface: tokens.textPrimary,
            onSurfaceVariant: tokens.textSecondary,
            onPrimary: const Color(0xFFFFFFFF),
            onSecondary: const Color(0xFFFFFFFF),
            onError: const Color(0xFFFFFFFF),
            outline: tokens.cardBorder,
            outlineVariant: tokens.cardBorderBottom,
          )
        : ColorScheme.dark(
            surface: modalFill,
            surfaceContainerLowest: canvasFill,
            surfaceContainerLow: tokens.cardSurface,
            surfaceContainer: modalFill,
            surfaceContainerHigh: tokens.denseCardSurface,
            surfaceContainerHighest: tokens.appBarSurface,
            primary: accentPrimary,
            secondary: tokens.primaryAccentLight,
            error: error,
            onSurface: tokens.textPure,
            onSurfaceVariant: tokens.textSecondary,
            onPrimary: canvasFill,
            onSecondary: canvasFill,
            onError: tokens.textPure,
            outline: tokens.cardBorder,
            outlineVariant: overlayG6Border,
          );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      extensions: <ThemeExtension<dynamic>>[tokens],
      scaffoldBackgroundColor: canvasFill,
      canvasColor: modalFill,
      primaryColor: accentPrimary,
      hoverColor: isLight ? const Color(0x0D000000) : const Color(0x0FFFFFFF),
      highlightColor:
          isLight ? const Color(0x14000000) : const Color(0x12FFFFFF),
      splashColor: isLight ? const Color(0x12000000) : const Color(0x18FFFFFF),
      colorScheme: colorScheme,
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: accentPrimary,
        circularTrackColor: accentTrack,
        linearTrackColor: accentTrack,
      ),
      dividerColor: dividerTint,
      dividerTheme: DividerThemeData(
        color: dividerTint,
        thickness: 1.0,
        space: 1.0,
      ),
      textTheme: TextTheme(
        displayLarge: TextStyle(
          fontFamily: fontDisplay,
          fontWeight: FontWeight.bold,
          fontSize: 32.0,
          color: tokens.textPrimary,
          letterSpacing: -0.5,
          shadows: textShadows,
        ),
        displayMedium: TextStyle(
          fontFamily: fontDisplay,
          fontWeight: FontWeight.bold,
          fontSize: 28.0,
          color: tokens.textPrimary,
          letterSpacing: -0.5,
          shadows: textShadows,
        ),
        displaySmall: TextStyle(
          fontFamily: fontDisplay,
          fontWeight: FontWeight.bold,
          fontSize: 24.0,
          color: tokens.textPrimary,
          shadows: textShadows,
        ),
        headlineLarge: TextStyle(
          fontFamily: fontDisplay,
          fontWeight: FontWeight.w700,
          fontSize: 22.0,
          color: tokens.textPrimary,
          shadows: textShadows,
        ),
        headlineMedium: TextStyle(
          fontFamily: fontDisplay,
          fontWeight: FontWeight.w600,
          fontSize: 20.0,
          color: tokens.textPrimary,
          shadows: textShadows,
        ),
        headlineSmall: TextStyle(
          fontFamily: fontDisplay,
          fontWeight: FontWeight.w600,
          fontSize: 18.0,
          color: tokens.textPrimary,
          shadows: textShadows,
        ),
        titleLarge: TextStyle(
          fontFamily: fontBody,
          fontWeight: FontWeight.w600,
          fontSize: 16.0,
          color: tokens.textPrimary,
          shadows: textShadows,
        ),
        titleMedium: TextStyle(
          fontFamily: fontBody,
          fontWeight: FontWeight.w500,
          fontSize: 15.0,
          color: tokens.textPrimary,
          shadows: textShadows,
        ),
        titleSmall: TextStyle(
          fontFamily: fontBody,
          fontWeight: FontWeight.w500,
          fontSize: 13.0,
          color: tokens.textSecondary,
          shadows: textShadows,
        ),
        bodyLarge: TextStyle(
          fontFamily: fontBody,
          fontWeight: FontWeight.normal,
          fontSize: 16.0,
          color: tokens.textPrimary,
          height: 1.5,
          shadows: textShadows,
        ),
        bodyMedium: TextStyle(
          fontFamily: fontBody,
          fontWeight: FontWeight.normal,
          fontSize: 14.0,
          color: tokens.textSecondary,
          height: 1.4,
          shadows: textShadows,
        ),
        bodySmall: TextStyle(
          fontFamily: fontBody,
          fontWeight: FontWeight.normal,
          fontSize: 12.0,
          color: tokens.textMuted,
          height: 1.3,
          shadows: textShadows,
        ),
        labelLarge: TextStyle(
          fontFamily: fontBody,
          fontWeight: FontWeight.w600,
          fontSize: 14.0,
          color: tokens.textPrimary,
          letterSpacing: 0.1,
          shadows: textShadows,
        ),
        labelMedium: TextStyle(
          fontFamily: fontBody,
          fontWeight: FontWeight.w500,
          fontSize: 12.0,
          color: tokens.textSecondary,
          shadows: textShadows,
        ),
        labelSmall: TextStyle(
          fontFamily: fontBody,
          fontWeight: FontWeight.normal,
          fontSize: 11.0,
          color: tokens.textMuted,
          shadows: textShadows,
        ),
      ),
      cardTheme: CardThemeData(
        color: tokens.cardSurface,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0x38FFFFFF), width: 1.0),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.transparent,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16.0, vertical: 16.0),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: tokens.cardBorder, width: 1.0),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: tokens.cardBorder, width: 1.0),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: accentPrimary, width: 1.2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: error, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: error, width: 1.2),
        ),
        labelStyle: const TextStyle(
          fontFamily: fontBody,
          color: textSecondary,
          fontSize: 14.0,
          shadows: crystalTextShadows,
        ),
        hintStyle: const TextStyle(
          fontFamily: fontBody,
          color: textMuted,
          fontSize: 14.0,
          shadows: crystalTextShadows,
        ),
        errorStyle: const TextStyle(
          fontFamily: fontBody,
          color: error,
          fontSize: 12.0,
          shadows: crystalTextShadows,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: accentPrimary,
          disabledBackgroundColor: Colors.transparent,
          disabledForegroundColor: textMuted,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 14.0),
          side: BorderSide(color: accentBorder, width: 1.0),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontFamily: fontBody,
            fontWeight: FontWeight.w600,
            fontSize: 15.0,
            letterSpacing: 0.2,
            shadows: crystalTextShadows,
          ),
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: textPrimary,
          disabledForegroundColor: textMuted,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 14.0),
          side: BorderSide(color: tokens.cardBorder, width: 1.0),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontFamily: fontBody,
            fontWeight: FontWeight.w500,
            fontSize: 14.0,
            shadows: crystalTextShadows,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: accentPrimary,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSmall),
          ),
          textStyle: const TextStyle(
            fontFamily: fontBody,
            fontWeight: FontWeight.w500,
            fontSize: 14.0,
            shadows: crystalTextShadows,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: Colors.transparent,
        disabledColor: Colors.transparent,
        selectedColor: Colors.transparent,
        secondarySelectedColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        labelStyle: const TextStyle(
          fontFamily: fontBody,
          color: textPrimary,
          fontSize: 12.0,
          shadows: crystalTextShadows,
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: fontBody,
          color: accentPrimary,
          fontSize: 12.0,
          shadows: crystalTextShadows,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 6.0),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusSmall),
          side: BorderSide(color: tokens.cardBorder, width: 1.0),
        ),
      ),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.all(Colors.transparent),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return accentBorder;
          }
          return const Color(0x59FFFFFF);
        }),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return accentPrimary;
          }
          return textSecondary;
        }),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: modalFill,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.black,
        barrierColor: overlayG6Barrier,
        elevation: 8,
        titleTextStyle: const TextStyle(
          fontFamily: fontDisplay,
          fontWeight: FontWeight.w800,
          fontSize: 18,
          color: textPure,
        ),
        contentTextStyle: const TextStyle(
          fontFamily: fontBody,
          fontSize: 14,
          color: textPrimary,
          height: 1.45,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: tokens.cardBorder, width: 1.0),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: modalFill,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: modalFill,
        modalBarrierColor: overlayG6Barrier,
        elevation: 8,
        modalElevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          side: BorderSide(color: tokens.cardBorder, width: 1.0),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: overlayG6Surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.black,
        elevation: 8,
        textStyle: const TextStyle(
          fontFamily: fontBody,
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: textPure,
        ),
        labelTextStyle: const WidgetStatePropertyAll(
          TextStyle(
            fontFamily: fontBody,
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: textPure,
          ),
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
          side: const BorderSide(color: overlayG6Border, width: 1.0),
        ),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: const WidgetStatePropertyAll(overlayG6Surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shadowColor: const WidgetStatePropertyAll(Colors.black),
          elevation: const WidgetStatePropertyAll(8),
          side: const WidgetStatePropertyAll(
            BorderSide(color: overlayG6Border, width: 1.0),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusMedium),
            ),
          ),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: const TextStyle(
          fontFamily: fontBody,
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: textPure,
        ),
        menuStyle: MenuStyle(
          backgroundColor: const WidgetStatePropertyAll(overlayG6Surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shadowColor: const WidgetStatePropertyAll(Colors.black),
          elevation: const WidgetStatePropertyAll(8),
          side: const WidgetStatePropertyAll(
            BorderSide(color: overlayG6Border, width: 1.0),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusMedium),
            ),
          ),
        ),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: overlayG6Surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.black,
        elevation: 10,
        headerBackgroundColor: const Color(0xFF0A0D14),
        headerForegroundColor: textPure,
        weekdayStyle: const TextStyle(
          fontFamily: fontDisplay,
          fontWeight: FontWeight.w700,
          fontSize: 12,
          color: textSecondary,
        ),
        dayStyle: const TextStyle(
          fontFamily: fontBody,
          fontWeight: FontWeight.w600,
          fontSize: 13.5,
          color: textPure,
        ),
        dayForegroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return voidBackground;
          if (states.contains(WidgetState.disabled)) return textMuted;
          return textPure;
        }),
        dayBackgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return goldPrimary;
          return Colors.transparent;
        }),
        todayForegroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return voidBackground;
          return goldPrimary;
        }),
        todayBackgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return goldPrimary;
          return Colors.transparent;
        }),
        todayBorder: const BorderSide(color: goldPrimary, width: 1.2),
        yearForegroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return voidBackground;
          return textPure;
        }),
        yearBackgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return goldPrimary;
          return Colors.transparent;
        }),
        dividerColor: overlayG6Border,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: overlayG6Border, width: 1.0),
        ),
        confirmButtonStyle: TextButton.styleFrom(
          foregroundColor: goldPrimary,
          textStyle: const TextStyle(
            fontFamily: fontDisplay,
            fontWeight: FontWeight.w800,
          ),
        ),
        cancelButtonStyle: TextButton.styleFrom(
          foregroundColor: textSecondary,
          textStyle: const TextStyle(
            fontFamily: fontDisplay,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: overlayG6Surface,
        elevation: 10,
        dialBackgroundColor: const Color(0xFF0A0D14),
        dialHandColor: goldPrimary,
        dialTextColor: textPure,
        hourMinuteColor: const Color(0xFF10141E),
        hourMinuteTextColor: textPure,
        dayPeriodColor: const Color(0xFF10141E),
        dayPeriodTextColor: textPure,
        dayPeriodBorderSide: const BorderSide(color: overlayG6Border),
        entryModeIconColor: goldPrimary,
        helpTextStyle: const TextStyle(
          fontFamily: fontDisplay,
          fontWeight: FontWeight.w700,
          color: textSecondary,
          letterSpacing: 0.8,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: overlayG6Border, width: 1.0),
        ),
      ),
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (context) => const CrystalNavCapsuleIcon(
          icon: Icons.arrow_back_ios_new_rounded,
          iconSize: 17,
          iconColor: textPure,
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: textPrimary, size: 24),
        actionsIconTheme: IconThemeData(color: textPrimary, size: 24),
        titleTextStyle: TextStyle(
          fontFamily: fontDisplay,
          fontWeight: FontWeight.bold,
          fontSize: 20,
          color: textPrimary,
          letterSpacing: -0.2,
          shadows: crystalTextShadows,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: tokens.appBarSurface,
        elevation: 0,
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: accentBorder, width: 1.0),
        ),
        contentTextStyle: const TextStyle(
          fontFamily: fontBody,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: textPure,
          shadows: crystalTextShadows,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: Colors.transparent,
        foregroundColor: accentPrimary,
        elevation: 0,
        highlightElevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: accentBorder, width: 1.2),
        ),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: Colors.transparent,
        elevation: 0,
        selectedItemColor: accentPrimary,
        unselectedItemColor: textMuted,
        selectedLabelStyle: const TextStyle(
          fontFamily: fontBody,
          fontWeight: FontWeight.w600,
          fontSize: 11.0,
          shadows: crystalTextShadows,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: fontBody,
          fontWeight: FontWeight.normal,
          fontSize: 11.0,
          shadows: crystalTextShadows,
        ),
        type: BottomNavigationBarType.fixed,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: AppPageTransitionsBuilder(),
          TargetPlatform.iOS: AppPageTransitionsBuilder(),
          TargetPlatform.linux: AppPageTransitionsBuilder(),
          TargetPlatform.windows: AppPageTransitionsBuilder(),
          TargetPlatform.macOS: AppPageTransitionsBuilder(),
          TargetPlatform.fuchsia: AppPageTransitionsBuilder(),
        },
      ),
    );
  }
}

/// Official Design Authority Canonical Alias
typedef ArmSphereTheme = AppTheme;
