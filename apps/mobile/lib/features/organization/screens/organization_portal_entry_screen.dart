import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/providers/organization_session_provider.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/utils/reduced_motion.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_typography.dart';

class OrganizationPortalEntryScreen extends ConsumerStatefulWidget {
  const OrganizationPortalEntryScreen({super.key});

  @override
  ConsumerState<OrganizationPortalEntryScreen> createState() =>
      _OrganizationPortalEntryScreenState();
}

class _OrganizationPortalEntryScreenState
    extends ConsumerState<OrganizationPortalEntryScreen> {
  final TextEditingController _codeController = TextEditingController();
  final FocusNode _codeFocusNode = FocusNode();

  List<Map<String, dynamic>> _organizations = <Map<String, dynamic>>[];
  Map<String, dynamic>? _selectedOrganization;
  bool _isLoadingOrganizations = true;
  bool _isSubmitting = false;
  bool _obscureCode = true;
  bool _isCodeFocused = false;

  @override
  void initState() {
    super.initState();
    _codeFocusNode.addListener(_onFocusChange);
    _loadApprovedOrganizations();
  }

  void _onFocusChange() {
    if (mounted) {
      setState(() {
        _isCodeFocused = _codeFocusNode.hasFocus;
      });
    }
  }

  @override
  void dispose() {
    _codeFocusNode.removeListener(_onFocusChange);
    _codeFocusNode.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _loadApprovedOrganizations() async {
    setState(() => _isLoadingOrganizations = true);
    try {
      final repo = ref.read(organizationRepositoryProvider);
      final list = await repo.getOrganizations();
      if (mounted) {
        setState(() {
          _organizations = list;
          _selectedOrganization = list.isNotEmpty ? list.first : null;
          _isLoadingOrganizations = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _organizations = const [];
          _selectedOrganization = null;
          _isLoadingOrganizations = false;
        });
      }
    }
  }

  Future<void> _openOrganizationPickerSheet() async {
    HapticFeedback.selectionClick();
    final tokens = ArmSphereThemeTokens.of(context);
    final selected = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      backgroundColor: tokens.modalSurface,
      barrierColor: const Color(0xBD000000),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) {
        final sheetTokens = ArmSphereThemeTokens.of(sheetContext);
        return SafeArea(
          child: Container(
            key: const ValueKey<String>('portal_federation_picker_sheet'),
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.68,
            ),
            decoration: BoxDecoration(
              color: sheetTokens.modalSurface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(22)),
              border: Border(
                top: BorderSide(
                  color: sheetTokens.primaryAccent,
                  width: 1.2,
                ),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppTheme.forgedCardBorder,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      width: 3.5,
                      height: 16,
                      decoration: BoxDecoration(
                        color: AppTheme.mythicGold,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'SELECT SANCTIONING FEDERATION',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          letterSpacing: 0.8,
                          color: AppTheme.mythicGoldLight,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close federation picker',
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: AppTheme.textSecondary,
                        size: 20,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_organizations.isEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        const Icon(
                          Icons.shield_outlined,
                          size: 40,
                          color: AppTheme.textSecondary,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'No Organizations Found',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPure,
                          ),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.mythicGold,
                            foregroundColor: Colors.black,
                          ),
                          onPressed: () {
                            Navigator.of(sheetContext).pop();
                            context.push('/organizations/create');
                          },
                          icon: const Icon(
                            Icons.add_circle_outline_rounded,
                            size: 16,
                          ),
                          label: const Text(
                            'REGISTER NEW FEDERATION',
                            style: TextStyle(fontWeight: FontWeight.w900),
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      physics: const BouncingScrollPhysics(),
                      itemCount: _organizations.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final org = _organizations[index];
                        final orgId = org['id']?.toString() ?? '';
                        final isSelected =
                            _selectedOrganization?['id']?.toString() == orgId;
                        final name = ArmSphereFormatters.formatOrganizationName(
                          org['name']?.toString(),
                          fallback: 'Sanctioning Organization',
                        );
                        final locationLabel =
                            ArmSphereFormatters.formatCleanAddress([
                          org['city']?.toString(),
                          org['province']?.toString(),
                        ]);

                        return Semantics(
                          selected: isSelected,
                          button: true,
                          label: locationLabel.isNotEmpty
                              ? '$name, $locationLabel'
                              : name,
                          child: ForgedSurfaceCard(
                            backgroundColor: isSelected
                                ? const Color(0xFF232630)
                                : AppTheme.forgedCard,
                            borderColor: isSelected
                                ? AppTheme.forgedNavActiveBorder
                                : AppTheme.forgedCardBorder,
                            edgeAccentColor:
                                isSelected ? AppTheme.mythicGold : null,
                            borderRadius: 14,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 13,
                            ),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              Navigator.of(sheetContext).pop(org);
                            },
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(9),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? AppTheme.forgedNavActiveFill
                                        : AppTheme.mythicCanvas,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: isSelected
                                          ? AppTheme.forgedNavActiveBorder
                                          : AppTheme.forgedCardBorder,
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.shield_outlined,
                                    size: 19,
                                    color: isSelected
                                        ? AppTheme.mythicGoldLight
                                        : AppTheme.textSecondary,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      StaticSafeNameText(
                                        name,
                                        maxLines: 2,
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13.5,
                                          color: isSelected
                                              ? AppTheme.mythicGoldLight
                                              : AppTheme.textPure,
                                        ),
                                      ),
                                      if (locationLabel.isNotEmpty) ...[
                                        const SizedBox(height: 3),
                                        Text(
                                          locationLabel,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(
                                  isSelected
                                      ? Icons.check_circle_rounded
                                      : Icons.radio_button_off_rounded,
                                  color: isSelected
                                      ? AppTheme.mythicGold
                                      : AppTheme.forgedCardBorder,
                                  size: 20,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );

    if (selected != null && mounted) {
      setState(() {
        _selectedOrganization = selected;
      });
    }
  }

  Future<void> _submitAccessCode() async {
    final selectedOrg = _selectedOrganization;
    final code = _codeController.text.trim().toUpperCase();

    if (selectedOrg == null) {
      HapticFeedback.heavyImpact();
      CrystalToast.error(context, 'Please select a sanctioning organization.');
      return;
    }

    if (code.length < 4) {
      HapticFeedback.heavyImpact();
      CrystalToast.error(
        context,
        'Enter a valid cryptographic organization access code.',
      );
      return;
    }

    HapticFeedback.selectionClick();
    setState(() => _isSubmitting = true);

    try {
      final orgId = (selectedOrg['id'] ?? '').toString();
      await ref.read(organizationSessionProvider.notifier).loginWithCode(
            organizationId: orgId,
            accessCode: code,
          );

      if (!mounted) return;
      final sessionState = ref.read(organizationSessionProvider);
      HapticFeedback.selectionClick();
      if (!sessionState.isOnboarded) {
        context.go('/organization/onboarding');
      } else {
        context.go('/organization/deck');
      }
    } catch (_) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      CrystalToast.error(context, 'Invalid access code for this organization.');
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final orgName = ArmSphereFormatters.formatOrganizationName(
      _selectedOrganization?['name']?.toString(),
      fallback: 'Select Approved Federation',
    );
    final orgSanction = ArmSphereFormatters.formatOrganizationName(
      _selectedOrganization?['sanctioningBody']?.toString(),
      fallback: 'Approved Federation',
    );
    final locationSubtitle = ArmSphereFormatters.formatCleanAddress([
      _selectedOrganization?['city']?.toString(),
      _selectedOrganization?['province']?.toString(),
    ]);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go('/welcome');
          }
        }
      },
      child: MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.arenaBackdrop,
      classicAssetOverride: ArmSphereAssets.stageAuthWalkout,
      enableEmberVignette: true,
      backdropDimming: 0.24,
      resizeToAvoidBottomInset: true,
      extendBodyBehindAppBar: false,
      body: SafeArea(
        child: Column(
          children: [
            // ── Top Forged Mythic Slate Header ────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Row(
                children: [
                  Semantics(
                    button: true,
                    label: 'Back',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        if (context.canPop()) {
                          context.pop();
                        } else {
                          context.go('/welcome');
                        }
                      },
                      child: Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: AppTheme.forgedCard,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppTheme.forgedCardBorder,
                            width: 1.0,
                          ),
                        ),
                        child: const Icon(
                          Icons.arrow_back_ios_new_rounded,
                          size: 18,
                          color: AppTheme.textPure,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.forgedNavActiveFill,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppTheme.forgedNavActiveBorder,
                        width: 1.1,
                      ),
                    ),
                    child: const Icon(
                      Icons.shield_outlined,
                      color: AppTheme.mythicGoldLight,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ORGANIZATION PORTAL',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w900,
                            fontSize: 16,
                            letterSpacing: 0.9,
                            color: AppTheme.mythicGoldLight,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'SANCTIONING BODIES & EXECUTIVE CONTROL DECK',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w700,
                            fontSize: 10,
                            letterSpacing: 0.6,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const Divider(
              height: 1,
              thickness: 1,
              color: AppTheme.forgedCardBorder,
            ),

            Expanded(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // ── Step 1: Approved Sanctioning Federation ────────
                        const _PortalStepHeader(
                          stepNumber: 1,
                          title: 'APPROVED SANCTIONING FEDERATION',
                        ),
                        const SizedBox(height: 10),
                        ForgedSurfaceCard(
                          key: const ValueKey<String>(
                            'portal_federation_selector_card',
                          ),
                          backgroundColor: AppTheme.forgedCard,
                          borderColor: AppTheme.forgedNavActiveBorder,
                          borderRadius: 16,
                          padding: const EdgeInsets.all(15),
                          semanticLabel:
                              'Selected federation: $orgName. Tap to change federation.',
                          onTap: _isLoadingOrganizations
                              ? null
                              : _openOrganizationPickerSheet,
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: AppTheme.forgedNavActiveFill,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: AppTheme.forgedNavActiveBorder,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.verified_user_outlined,
                                  color: AppTheme.mythicGoldLight,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _isLoadingOrganizations
                                    ? const Text(
                                        'Loading verified federations...',
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontSize: 13,
                                          color: AppTheme.textSecondary,
                                        ),
                                      )
                                    : Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          StaticSafeNameText(
                                            orgName,
                                            maxLines: 2,
                                            style: const TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontWeight: FontWeight.w800,
                                              fontSize: 14.5,
                                              color: AppTheme.textPure,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            locationSubtitle.isNotEmpty
                                                ? '$locationSubtitle • $orgSanction'
                                                : orgSanction,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              color: AppTheme.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.forgedNavActiveFill,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: AppTheme.forgedNavActiveBorder,
                                  ),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'CHANGE',
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.6,
                                        color: AppTheme.mythicGoldLight,
                                      ),
                                    ),
                                    SizedBox(width: 3),
                                    Icon(
                                      Icons.expand_more_rounded,
                                      size: 15,
                                      color: AppTheme.mythicGoldLight,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 22),

                        // ── Step 2: Cryptographic Access Code ──────────────
                        const _PortalStepHeader(
                          stepNumber: 2,
                          title: 'CRYPTOGRAPHIC ACCESS CODE',
                        ),
                        const SizedBox(height: 10),
                        AnimatedContainer(
                          duration: ReducedMotion.duration(
                            context,
                            const Duration(milliseconds: 140),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.forgedCard,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: _isCodeFocused
                                  ? AppTheme.mythicGold
                                  : AppTheme.forgedCardBorder,
                              width: _isCodeFocused ? 1.5 : 1.1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.key_rounded,
                                color: _isCodeFocused
                                    ? AppTheme.mythicGoldLight
                                    : AppTheme.textSecondary,
                                size: 20,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextField(
                                  controller: _codeController,
                                  focusNode: _codeFocusNode,
                                  obscureText: _obscureCode,
                                  textCapitalization:
                                      TextCapitalization.characters,
                                  textInputAction: TextInputAction.done,
                                  autocorrect: false,
                                  enableSuggestions: false,
                                  onSubmitted: (_) => _submitAccessCode(),
                                  style: const TextStyle(
                                    fontFamily: 'JetBrains Mono',
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                    letterSpacing: 1.6,
                                    color: AppTheme.mythicGoldLight,
                                  ),
                                  decoration: const InputDecoration(
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    filled: false,
                                    hintText: 'ORG-2026-XXXX',
                                    hintStyle: TextStyle(
                                      fontFamily: 'JetBrains Mono',
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                      letterSpacing: 1.4,
                                      color: AppTheme.textMuted,
                                    ),
                                  ),
                                  inputFormatters: [
                                    TextInputFormatter.withFunction(
                                      (oldValue, newValue) => newValue.copyWith(
                                        text: newValue.text.toUpperCase(),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: () {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    _obscureCode = !_obscureCode;
                                  });
                                },
                                tooltip: _obscureCode
                                    ? 'Reveal Access Code'
                                    : 'Hide Access Code',
                                icon: Icon(
                                  _obscureCode
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  color: AppTheme.mythicGold,
                                  size: 20,
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 26),

                        // ── Unlock Executive Deck CTA Button ───────────────
                        Semantics(
                          button: true,
                          label: 'Unlock Executive Deck',
                          child: Container(
                            height: 54,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  AppTheme.warmEmber,
                                  Color(0xFF1F160E),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: AppTheme.mythicGold,
                                width: 1.35,
                              ),
                            ),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap:
                                    _isSubmitting ? null : _submitAccessCode,
                                child: Center(
                                  child: _isSubmitting
                                      ? const SizedBox(
                                          width: 22,
                                          height: 22,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.3,
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                              AppTheme.mythicGoldLight,
                                            ),
                                          ),
                                        )
                                      // Scale the CTA down instead of overflowing
                                      // at narrow widths / large text scales.
                                      : const FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                            Icon(
                                              Icons.lock_open_rounded,
                                              size: 19,
                                              color: AppTheme.mythicGoldLight,
                                            ),
                                            SizedBox(width: 10),
                                            Text(
                                              'UNLOCK EXECUTIVE DECK',
                                              style: TextStyle(
                                                fontFamily:
                                                    AppTheme.fontDisplay,
                                                fontSize: 14.5,
                                                fontWeight: FontWeight.w900,
                                                letterSpacing: 1.0,
                                                color: AppTheme.mythicGoldLight,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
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

/// Non-overlapping step header separating the vertical gold accent rail,
/// tabular step numeral (`1.`, `2.`), and multi-line title cleanly across all
/// viewport widths and accessibility text scales.
class _PortalStepHeader extends StatelessWidget {
  final int stepNumber;
  final String title;

  const _PortalStepHeader({
    required this.stepNumber,
    required this.title,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1.5),
          child: Container(
            key: ValueKey<String>('portal_step_${stepNumber}_bar'),
            width: 3.5,
            height: 15,
            decoration: BoxDecoration(
              color: AppTheme.mythicGold,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        const SizedBox(width: 12),
        TabularMetricText(
          '$stepNumber.',
          key: ValueKey<String>('portal_step_${stepNumber}_numeral'),
          style: const TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 12,
            fontWeight: FontWeight.w900,
            color: AppTheme.mythicGoldLight,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.7,
              color: AppTheme.textPure,
            ),
          ),
        ),
      ],
    );
  }
}
