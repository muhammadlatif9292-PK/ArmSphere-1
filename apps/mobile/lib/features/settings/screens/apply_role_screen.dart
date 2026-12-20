import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/widgets/crystal_modal_sheet.dart';
import '../../../core/widgets/crystal_stage_scaffold.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/organization_crest_avatar.dart';
import '../../../core/widgets/sticky_form_scaffold.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../auth/providers/auth_provider.dart';
import '../../../core/widgets/crystal_toast.dart';

class ApplyRoleScreen extends ConsumerStatefulWidget {
  const ApplyRoleScreen({super.key});

  @override
  ConsumerState<ApplyRoleScreen> createState() => _ApplyRoleScreenState();
}

class _ApplyRoleScreenState extends ConsumerState<ApplyRoleScreen> {
  final _formKey = GlobalKey<FormState>();
  String _selectedRole = 'REFEREE';
  String _selectedIssuerType = 'ORGANIZATION'; // ARMSPHERE | ORGANIZATION | TEAM
  String? _selectedOrgId;
  String? _selectedOrgName;
  String? _selectedOrgLogoUrl;
  String? _selectedOrgAbbr;
  String? _selectedTeamId;
  String? _selectedTeamName;
  List<Map<String, dynamic>> _eligibleTeams = const [];
  bool _loadingEligibleTeams = false;
  String? _eligibleTeamsError;
  final _experienceController = TextEditingController();
  final _certificationController = TextEditingController();
  bool _isSubmitting = false;

  final List<Map<String, String>> _availableRoles = const [
    {
      'key': 'REFEREE',
      'label': 'Certified Referee',
      'description':
          'Apply to ArmSphere Admin, a registered organization, or an eligible team for referee certification.',
    },
    {
      'key': 'TOURNAMENT_OPERATOR',
      'label': 'Tournament / Club Operator',
      'description':
          'Manage weigh-ins, table assignments, bracket operations, and club rosters.',
    },
    {
      'key': 'ORGANIZATION_LEADER',
      'label': 'Organization / Club Leader',
      'description':
          'Register official clubs, lead team rosters, and coordinate inter-team sparring invites.',
    },
    {
      'key': 'SUPPORT_AGENT',
      'label': 'Support Agent',
      'description':
          'Assist athletes and officials via the ArmSphere Helpdesk ticket system.',
    },
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadEligibleTeams();
    });
  }

  @override
  void dispose() {
    _experienceController.dispose();
    _certificationController.dispose();
    super.dispose();
  }

  Future<void> _loadEligibleTeams() async {
    if (!mounted) return;
    setState(() {
      _loadingEligibleTeams = true;
      _eligibleTeamsError = null;
    });
    try {
      final teams = await ref.read(socialRepositoryProvider).getEligibleIssuerTeams();
      if (mounted) {
        setState(() {
          _eligibleTeams = teams;
          _loadingEligibleTeams = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingEligibleTeams = false;
          _eligibleTeamsError = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
        });
      }
    }
  }

  Future<void> _openTeamPicker() async {
    HapticFeedback.selectionClick();
    final picked = await CrystalModalSheet.show<Map<String, dynamic>>(
      context: context,
      title: 'SELECT ELIGIBLE TEAM / CLUB',
      subtitle:
          'Only active teams meeting ArmSphere eligibility criteria can certify referees.',
      icon: Icons.groups_rounded,
      accentColor: AppTheme.goldPrimary,
      builder: (sheetCtx) {
        if (_eligibleTeams.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text(
              'No teams currently meet referee certification eligibility (5+ members, 3+ verified, 2+ completed team matches, 30+ days active). You can still apply to ArmSphere Admin or a registered Organization.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 13, height: 1.4),
            ),
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: _eligibleTeams.map((team) {
            final id = (team['id'] ?? '').toString();
            final name = (team['name'] ?? 'Eligible Team').toString();
            final city = (team['city'] ?? '').toString();
            final members = team['totalMembers'] ?? team['memberCount'];
            final matches = team['completedTeamMatches'];
            final subtitleParts = <String>[
              if (city.isNotEmpty) city,
              if (members != null) '$members members',
              if (matches != null) '$matches matches',
            ];
            final isSelected = _selectedTeamId == id;

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.of(sheetCtx).pop(team),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? AppTheme.goldPrimary.withValues(alpha: 0.14)
                        : AppTheme.obsidianGlassWell,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected ? AppTheme.goldPrimary : const Color(0x28FFFFFF),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.groups_rounded, color: AppTheme.goldPrimary, size: 22),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                                color: AppTheme.textPure,
                              ),
                            ),
                            if (subtitleParts.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                subtitleParts.join(' • '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (isSelected)
                        const Icon(
                          Icons.check_circle_rounded,
                          color: AppTheme.goldPrimary,
                          size: 20,
                        ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );

    if (picked != null && mounted) {
      setState(() {
        _selectedTeamId = picked['id']?.toString();
        _selectedTeamName = (picked['name'] ?? 'Selected Team').toString();
      });
    }
  }

  Future<void> _openOrganizationPicker(
      List<Map<String, dynamic>> organizations) async {
    HapticFeedback.selectionClick();
    final picked = await CrystalModalSheet.show<Map<String, dynamic>>(
      context: context,
      title: 'SELECT CERTIFYING ORGANIZATION',
      subtitle:
          'Your referee certification request will be routed directly to this organization.',
      icon: Icons.account_balance_rounded,
      accentColor: AppTheme.goldPrimary,
      builder: (sheetCtx) {
        if (organizations.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text(
              'No registered organizations are currently available. Please check back soon.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
            ),
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: organizations.map((org) {
            final id = (org['id'] ?? '').toString();
            final name = ArmSphereFormatters.formatOrganizationName(
              org['name']?.toString(),
              fallback: 'Organization',
            );
            final loc = ArmSphereFormatters.formatCleanAddress([
              org['city']?.toString(),
              org['province']?.toString(),
            ]);
            final isSelected = _selectedOrgId == id;

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.of(sheetCtx).pop(org),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? AppTheme.goldPrimary.withValues(alpha: 0.14)
                        : AppTheme.obsidianGlassWell,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected
                          ? AppTheme.goldPrimary
                          : const Color(0x28FFFFFF),
                    ),
                  ),
                  child: Row(
                    children: [
                      OrganizationCrestAvatar(
                        logoUrl: org['logoUrl']?.toString(),
                        organizationName: name,
                        abbreviation: (org['abbreviation'] ?? org['shortCode'])?.toString(),
                        size: 32,
                        borderColor: isSelected
                            ? AppTheme.goldPrimary
                            : const Color(0x44FFFFFF),
                        borderWidth: 1.2,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                                color: AppTheme.textPure,
                              ),
                            ),
                            if (loc.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                loc,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (isSelected)
                        const Icon(
                          Icons.check_circle_rounded,
                          color: AppTheme.goldPrimary,
                          size: 20,
                        ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );

    if (picked != null && mounted) {
      setState(() {
        _selectedOrgId = picked['id']?.toString();
        _selectedOrgName = ArmSphereFormatters.formatOrganizationName(
          picked['name']?.toString(),
          fallback: 'Selected Organization',
        );
        _selectedOrgLogoUrl = picked['logoUrl']?.toString();
        _selectedOrgAbbr = (picked['abbreviation'] ?? picked['shortCode'])?.toString();
      });
    }
  }

  Future<void> _handleSubmit() async {
    if (!_formKey.currentState!.validate()) return;

    if (_selectedRole == 'REFEREE') {
      if (_selectedIssuerType == 'ORGANIZATION' &&
          (_selectedOrgId == null || _selectedOrgId!.isEmpty)) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: const Text(
              'Please select a registered ArmSphere organization to apply for Referee certification.',
            ),
            backgroundColor: AppTheme.error,
          ),
        );
        return;
      }
      if (_selectedIssuerType == 'TEAM' &&
          (_selectedTeamId == null || _selectedTeamId!.isEmpty)) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: const Text(
              'Please select an eligible team to apply for Referee certification.',
            ),
            backgroundColor: AppTheme.error,
          ),
        );
        return;
      }
    }

    HapticFeedback.lightImpact();
    setState(() => _isSubmitting = true);

    try {
      final repo = ref.read(authRepositoryProvider);
      await repo.applyForRole(
        role: _selectedRole,
        targetIssuerType: _selectedRole == 'REFEREE' ? _selectedIssuerType : null,
        targetOrganizationId: _selectedRole == 'REFEREE' &&
                _selectedIssuerType == 'ORGANIZATION'
            ? _selectedOrgId
            : null,
        targetTeamId:
            _selectedRole == 'REFEREE' && _selectedIssuerType == 'TEAM'
                ? _selectedTeamId
                : null,
        experienceDetails: _experienceController.text.trim(),
        certificationNumber: _certificationController.text.trim().isNotEmpty
            ? _certificationController.text.trim()
            : null,
      );

      await ref.read(authProvider.notifier).refreshUserRoles();

      if (mounted) {
        String msg = 'Application submitted successfully for review.';
        if (_selectedRole == 'REFEREE') {
          if (_selectedIssuerType == 'ARMSPHERE') {
            msg = 'Referee certification request sent to ArmSphere Administration.';
          } else if (_selectedIssuerType == 'TEAM' && _selectedTeamName != null) {
            msg = 'Referee certification request sent to $_selectedTeamName.';
          } else if (_selectedOrgName != null) {
            msg = 'Referee certification request sent to $_selectedOrgName.';
          }
        }
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(msg),
            backgroundColor: AppTheme.success,
          ),
        );
        context.pop();
      }
    } catch (e) {
      if (mounted) {
        final rawError = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
        final needsVerification = rawError.toUpperCase().contains('VERIFICATION_REQUIRED') ||
            rawError.toLowerCase().contains('identity verification') ||
            rawError.toLowerCase().contains('phone verification') ||
            rawError.toLowerCase().contains('verify your phone');
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(
              needsVerification
                  ? 'Verification Required: Complete Tier 1 (Phone) & Tier 2 (Identity) verification to apply as a Referee. $rawError'
                  : rawError,
            ),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final orgsAsync = ref.watch(organizationsProvider);

    return StickyFormScaffold(
      stageDomain: ArmSphereStageDomain.passport,
      appBar: AppBar(
        leading: const CrystalBackButton(fallbackRoute: '/settings/roles'),
        title: const Text('Role Application'),
      ),
      primaryActionLabel: 'Submit Application',
      primaryActionIcon: Icons.badge_outlined,
      isLoading: _isSubmitting,
      onPrimaryAction: _isSubmitting ? null : _handleSubmit,
      formKey: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Notice Card
          ElevatedActionCard(
            padding: const EdgeInsets.all(AppTheme.space14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.info_outline,
                    color: AppTheme.goldPrimary, size: 22),
                const SizedBox(width: AppTheme.space12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Verified Organization & Role Review',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppTheme.space4),
                      Text(
                        _selectedRole == 'REFEREE'
                            ? 'Choose who you want to apply to: ArmSphere Administration, a registered organization, or an eligible team. Tier 1 (Phone) & Tier 2 (Identity) verification is required.'
                            : 'Applying for a role does not grant permissions immediately. All roles require verification and review by authorized leadership.',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTheme.space20),

          // Role Selection Radio Cards
          const Text(
            'SELECT ROLE',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.1,
              color: AppTheme.textSecondary,
            ),
          ),
          const SizedBox(height: AppTheme.space10),

          ElevatedActionCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: _availableRoles.map((roleInfo) {
                final isSelected = _selectedRole == roleInfo['key'];
                return RadioListTile<String>(
                  title: Text(
                    roleInfo['label']!,
                    style: TextStyle(
                      fontWeight:
                          isSelected ? FontWeight.bold : FontWeight.w600,
                      color: isSelected
                          ? AppTheme.textPrimary
                          : AppTheme.textSecondary,
                    ),
                  ),
                  subtitle: Text(
                    roleInfo['description']!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  value: roleInfo['key']!,
                  groupValue: _selectedRole,
                  activeColor: AppTheme.goldPrimary,
                  onChanged: (val) {
                    if (val != null) setState(() => _selectedRole = val);
                  },
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: AppTheme.space20),

          // Issuer Selection & Target Picker for REFEREE
          if (_selectedRole == 'REFEREE') ...[
            const Text(
              'CERTIFYING ISSUER *',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.1,
                color: AppTheme.goldPrimary,
              ),
            ),
            const SizedBox(height: AppTheme.space8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('ArmSphere (Admin)'),
                  selected: _selectedIssuerType == 'ARMSPHERE',
                  selectedColor: AppTheme.goldPrimary,
                  labelStyle: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: _selectedIssuerType == 'ARMSPHERE'
                        ? Colors.black
                        : AppTheme.textPrimary,
                  ),
                  onSelected: (_) =>
                      setState(() => _selectedIssuerType = 'ARMSPHERE'),
                ),
                ChoiceChip(
                  label: const Text('Organization'),
                  selected: _selectedIssuerType == 'ORGANIZATION',
                  selectedColor: AppTheme.goldPrimary,
                  labelStyle: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: _selectedIssuerType == 'ORGANIZATION'
                        ? Colors.black
                        : AppTheme.textPrimary,
                  ),
                  onSelected: (_) =>
                      setState(() => _selectedIssuerType = 'ORGANIZATION'),
                ),
                ChoiceChip(
                  label: const Text('Eligible Team / Club'),
                  selected: _selectedIssuerType == 'TEAM',
                  selectedColor: AppTheme.goldPrimary,
                  labelStyle: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: _selectedIssuerType == 'TEAM'
                        ? Colors.black
                        : AppTheme.textPrimary,
                  ),
                  onSelected: (_) {
                    setState(() => _selectedIssuerType = 'TEAM');
                    if (_eligibleTeams.isEmpty && !_loadingEligibleTeams) {
                      _loadEligibleTeams();
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: AppTheme.space14),
            if (_selectedIssuerType == 'ARMSPHERE')
              const ElevatedActionCard(
                padding: EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(Icons.shield_rounded, color: AppTheme.goldPrimary, size: 20),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Your request will be reviewed directly by ArmSphere Administration. Approved credentials display "Certified by ArmSphere".',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.textSecondary,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else if (_selectedIssuerType == 'TEAM') ...[
              if (_loadingEligibleTeams)
                const ElevatedActionCard(
                  padding: EdgeInsets.all(14),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppTheme.goldPrimary,
                        ),
                      ),
                      SizedBox(width: 12),
                      Text(
                        'Loading eligible teams...',
                        style: TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                )
              else if (_eligibleTeamsError != null)
                ElevatedActionCard(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline,
                          color: AppTheme.crimson, size: 18),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Unable to load eligible teams. Tap to retry.',
                          style: TextStyle(
                            color: AppTheme.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _loadEligibleTeams,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              else
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: _openTeamPicker,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 14),
                    decoration: BoxDecoration(
                      color: const Color(0x990D121D),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _selectedTeamId != null
                            ? AppTheme.goldPrimary
                            : const Color(0x38FFFFFF),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.groups_rounded,
                          color: AppTheme.goldPrimary,
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _selectedTeamName ??
                                (_eligibleTeams.isEmpty
                                    ? 'No eligible teams available yet'
                                    : 'Choose an eligible team / club'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: _selectedTeamName != null
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: _selectedTeamName != null
                                  ? AppTheme.textPure
                                  : AppTheme.textMuted,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: AppTheme.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
            ] else ...[
              orgsAsync.when(
                loading: () => const ElevatedActionCard(
                  padding: EdgeInsets.all(14),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppTheme.goldPrimary,
                        ),
                      ),
                      SizedBox(width: 12),
                      Text(
                        'Loading registered organizations...',
                        style: TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                error: (_, __) => ElevatedActionCard(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline,
                          color: AppTheme.crimson, size: 18),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Unable to load organizations. Tap to retry.',
                          style: TextStyle(
                            color: AppTheme.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => ref.invalidate(organizationsProvider),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
                data: (organizations) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _openOrganizationPicker(organizations),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 14),
                      decoration: BoxDecoration(
                        color: const Color(0x990D121D),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: _selectedOrgId != null
                              ? AppTheme.goldPrimary
                              : const Color(0x38FFFFFF),
                        ),
                      ),
                      child: Row(
                        children: [
                          if (_selectedOrgId != null)
                            OrganizationCrestAvatar(
                              logoUrl: _selectedOrgLogoUrl,
                              organizationName: _selectedOrgName,
                              abbreviation: _selectedOrgAbbr,
                              size: 28,
                              borderColor: AppTheme.goldPrimary,
                              borderWidth: 1.2,
                            )
                          else
                            const Icon(
                              Icons.account_balance_rounded,
                              color: AppTheme.goldPrimary,
                              size: 20,
                            ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              _selectedOrgName ??
                                  'Choose a registered ArmSphere organization',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: _selectedOrgName != null
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: _selectedOrgName != null
                                    ? AppTheme.textPure
                                    : AppTheme.textMuted,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: AppTheme.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
            const SizedBox(height: AppTheme.space20),
          ],

          // Certification Number (Optional)
          const Text(
            'EXISTING LICENSE OR REFERENCE NUMBER (OPTIONAL)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.1,
              color: AppTheme.textSecondary,
            ),
          ),
          const SizedBox(height: AppTheme.space8),
          TextFormField(
            controller: _certificationController,
            scrollPadding: const EdgeInsets.only(bottom: 140),
            decoration: const InputDecoration(
              hintText: 'e.g. ORG-REF-2026-081',
            ),
          ),
          const SizedBox(height: AppTheme.space20),

          // Experience Details
          const Text(
            'EXPERIENCE & QUALIFICATIONS',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.1,
              color: AppTheme.textSecondary,
            ),
          ),
          const SizedBox(height: AppTheme.space8),
          TextFormField(
            controller: _experienceController,
            maxLines: 4,
            scrollPadding: const EdgeInsets.only(bottom: 140),
            decoration: const InputDecoration(
              hintText:
                  'Describe your armwrestling officiating, organizing, or club background...',
            ),
            validator: (value) {
              if (value == null || value.trim().length < 10) {
                return 'Please provide at least 10 characters detailing your experience.';
              }
              return null;
            },
          ),
        ],
      ),
    );
  }
}
