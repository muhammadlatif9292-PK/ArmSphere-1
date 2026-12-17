import '../theme/armsphere_theme_tokens.dart';
import 'asset_paths.dart';

/// Semantic artwork slots shared across both ArmSphere visual theme families.
///
/// Screens reference an [ArmSphereVisualSlot] instead of hardcoding a single
/// image path so toggling between [ArmSphereVisualTheme.classicArena] and
/// [ArmSphereVisualTheme.forgedMythic] swaps the artwork family cleanly.
enum ArmSphereVisualSlot {
  /// Arena home, Sign In, Create Account, Password Recovery, and Org Portal backdrop.
  arenaBackdrop,

  /// Role Selection (`WelcomeScreen`) hero header.
  roleHeroGrip,

  /// Events, Championships, Awards & Belt Ceremony backdrop.
  championshipBelt,

  /// Head-to-Head comparison & Tale of the Tape backdrop.
  taleOfTapeRift,

  /// Athlete Passport, Settings & Biometric Vault backdrop.
  passportSanctum,

  /// Training Log, PR Vault & Lift Analytics backdrop.
  trainingForge,

  /// Global/Provincial ELO Leaderboards & Podium backdrop.
  leaderboardPodium,

  /// Default fighter portrait / silhouette avatar fallback.
  defaultFighterAvatar,

  /// Regional Pakistan Landmark — Islamabad (Faisal Mosque) for Discover / Federal Hub / Shareable Cards.
  landmarkIslamabad,

  /// Regional Pakistan Landmark — Lahore (Minar-e-Pakistan) for Regional Hub / Community / Shareable Cards.
  landmarkLahore,

  /// Referee Dashboard, Live Scorepad & Certifications backdrop.
  refereeTable,

  /// System Admin Command, Roster, Arena Ops & Governance backdrop.
  adminCommand,

  /// Organization Executive Deck & Tournament Operator backdrop.
  organizationArena,
}

/// Centralized Dual-Pack Asset Resolver (MYTH-02B).
///
/// - In [ArmSphereVisualTheme.classicArena]: resolves strictly to the verified
///   original bundled assets already present in `apps/mobile/assets/images/`
///   (zero original assets modified or removed).
/// - In [ArmSphereVisualTheme.forgedMythic]: resolves to the isolated v1.2
///   `.webp` asset pack in `apps/mobile/assets/mythic/`. When a mythic file has
///   not yet been dropped into `apps/mobile/assets/mythic/`, consumers
///   ([MythicAssetImage] / [MythicBackdropScaffold]) degrade cleanly to the
///   Forged Mythic obsidian-ember gradient without throwing or displaying a
///   broken image icon.
abstract final class ArmSphereAssetResolver {
  /// Relative directory registered in `apps/mobile/pubspec.yaml` for the
  /// Forged Mythic `.webp` artwork pack.
  static const String mythicAssetsDir = 'assets/mythic/';

  /// Resolves [slot] for the active [theme].
  ///
  /// Optionally accepts [classicOverride] for sub-surfaces that have a
  /// specialized verified original asset in Classic Arena (e.g., Auth Walkout
  /// `ArmSphereAssets.stageAuthWalkout9x16` when sharing [ArmSphereVisualSlot.arenaBackdrop]).
  static String? resolve(
    ArmSphereVisualSlot slot,
    ArmSphereVisualTheme theme, {
    String? classicOverride,
  }) {
    if (theme == ArmSphereVisualTheme.classicArena) {
      final trimmedOverride = classicOverride?.trim();
      if (trimmedOverride != null && trimmedOverride.isNotEmpty) {
        return trimmedOverride;
      }
      return switch (slot) {
        ArmSphereVisualSlot.arenaBackdrop => ArmSphereAssets.stageArena9x16,
        ArmSphereVisualSlot.roleHeroGrip => ArmSphereAssets.heroWelcomeGrip,
        ArmSphereVisualSlot.championshipBelt =>
          ArmSphereAssets.stageChampionshipBelts9x16,
        ArmSphereVisualSlot.taleOfTapeRift =>
          ArmSphereAssets.stageHeadToHead9x16,
        ArmSphereVisualSlot.passportSanctum =>
          ArmSphereAssets.stagePassportVault9x16,
        ArmSphereVisualSlot.trainingForge =>
          ArmSphereAssets.stageTrainingLab9x16,
        ArmSphereVisualSlot.leaderboardPodium =>
          ArmSphereAssets.stageRankings9x16,
        ArmSphereVisualSlot.defaultFighterAvatar =>
          ArmSphereAssets.avatarNeutralDark,
        ArmSphereVisualSlot.landmarkIslamabad =>
          ArmSphereAssets.stageDiscover9x16,
        ArmSphereVisualSlot.landmarkLahore =>
          ArmSphereAssets.stageCommunity9x16,
        ArmSphereVisualSlot.refereeTable => ArmSphereAssets.stageReferee9x16,
        ArmSphereVisualSlot.adminCommand =>
          ArmSphereAssets.stageAdminGovernance9x16,
        ArmSphereVisualSlot.organizationArena => ArmSphereAssets.stageArena9x16,
      };
    }

    return switch (slot) {
      ArmSphereVisualSlot.arenaBackdrop =>
        '${mythicAssetsDir}bg_arena_mythic_obsidian.webp',
      ArmSphereVisualSlot.roleHeroGrip =>
        '${mythicAssetsDir}hero_role_grip_forged.webp',
      ArmSphereVisualSlot.championshipBelt =>
        '${mythicAssetsDir}bg_championship_belt_forged.webp',
      ArmSphereVisualSlot.taleOfTapeRift =>
        '${mythicAssetsDir}bg_tale_of_tape_rift.webp',
      ArmSphereVisualSlot.passportSanctum =>
        '${mythicAssetsDir}bg_passport_sanctum_halo.webp',
      ArmSphereVisualSlot.trainingForge =>
        '${mythicAssetsDir}bg_training_iron_forge.webp',
      ArmSphereVisualSlot.leaderboardPodium =>
        '${mythicAssetsDir}bg_podium_champions_obsidian.webp',
      ArmSphereVisualSlot.defaultFighterAvatar =>
        '${mythicAssetsDir}avatar_forged_silhouette_default.webp',
      ArmSphereVisualSlot.landmarkIslamabad =>
        '${mythicAssetsDir}landmark_islamabad_faisal.webp',
      ArmSphereVisualSlot.landmarkLahore =>
        '${mythicAssetsDir}landmark_lahore_minar.webp',
      ArmSphereVisualSlot.refereeTable =>
        '${mythicAssetsDir}bg_arena_mythic_obsidian.webp',
      ArmSphereVisualSlot.adminCommand =>
        '${mythicAssetsDir}bg_arena_mythic_obsidian.webp',
      ArmSphereVisualSlot.organizationArena =>
        '${mythicAssetsDir}bg_arena_mythic_obsidian.webp',
    };
  }

  /// Complete ordered inventory of the mapped mythic slot filenames
  /// currently placed inside `apps/mobile/assets/mythic/`.
  static Map<ArmSphereVisualSlot, String> get forgedMythicPathMap =>
      <ArmSphereVisualSlot, String>{
        for (final slot in ArmSphereVisualSlot.values)
          slot: resolve(slot, ArmSphereVisualTheme.forgedMythic)!,
      };

  /// Complete ordered inventory of the preserved original Classic Arena paths.
  static Map<ArmSphereVisualSlot, String> get classicArenaPathMap =>
      <ArmSphereVisualSlot, String>{
        for (final slot in ArmSphereVisualSlot.values)
          slot: resolve(slot, ArmSphereVisualTheme.classicArena)!,
      };
}
