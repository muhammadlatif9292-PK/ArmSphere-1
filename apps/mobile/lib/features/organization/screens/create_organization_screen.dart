import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';

/// Streamlined Organization Creation & Provisioning Screen (`/organizations/create`).
///
/// Provisions a new sanctioning organization on ArmSphere with an organization name
/// and designated entrance access code. Once provisioned, the organization appears
/// immediately at the portal entrance (`/organization/portal`). On first-time entry
/// with the access code, the founder or staff completes official federation onboarding.
class CreateOrganizationScreen extends ConsumerStatefulWidget {
  const CreateOrganizationScreen({super.key});

  @override
  ConsumerState<CreateOrganizationScreen> createState() =>
      _CreateOrganizationScreenState();
}

class _CreateOrganizationScreenState
    extends ConsumerState<CreateOrganizationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  String _selectedProvince = 'Islamabad';
  bool _submitting = false;

  static const List<String> _kProvinces = [
    'Islamabad',
    'Punjab',
    'Sindh',
    'KPK',
    'Balochistan',
    'Gilgit-Baltistan',
    'Azad Kashmir',
    'National',
  ];

  @override
  void initState() {
    super.initState();
    _generateSuggestedCode();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _codeCtrl.dispose();
    _cityCtrl.dispose();
    super.dispose();
  }

  void _generateSuggestedCode() {
    final name = _nameCtrl.text.trim();
    final prefix = name.length >= 3
        ? name.substring(0, min(4, name.length)).replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase()
        : 'ORG';
    final randomSuffix = (Random().nextInt(9000) + 1000).toString();
    setState(() {
      _codeCtrl.text = '$prefix-2026-$randomSuffix';
    });
  }

  Future<void> _submitOrganization() async {
    if (!_formKey.currentState!.validate()) return;

    final orgName = _nameCtrl.text.trim();
    final customCode = _codeCtrl.text.trim().toUpperCase();

    if (orgName.length < 3) {
      CrystalToast.error(context, 'Please enter an official Organization Name (min 3 chars).');
      return;
    }

    if (customCode.length < 4) {
      CrystalToast.error(context, 'Access code must be at least 4 characters.');
      return;
    }

    setState(() => _submitting = true);
    HapticFeedback.mediumImpact();

    try {
      final orgRepo = ref.read(organizationRepositoryProvider);
      final authRepo = ref.read(authRepositoryProvider);

      final created = await orgRepo.createOrganization({
        'name': orgName,
        'accessCode': customCode,
        'country': 'PK',
        'province': _selectedProvince,
        'city': _cityCtrl.text.trim().isEmpty ? _selectedProvince : _cityCtrl.text.trim(),
        'sanctioningBody': 'ArmSphere Verified',
      });

      // Submit role application
      try {
        await authRepo.applyForRole(
          role: 'TOURNAMENT_OPERATOR',
          experienceDetails: 'Organization Provisioning: $orgName [Jurisdiction: $_selectedProvince]',
        );
      } catch (_) {}

      ref.invalidate(organizationsProvider);
      ref.invalidate(allOrganizationsProvider);

      if (!mounted) return;

      final newId = created['id']?.toString() ?? 'org_custom';
      final accessCode = (created['plainAccessCode'] ?? created['accessCode'] ?? customCode).toString();

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          final dTokens = ArmSphereThemeTokens.of(dialogContext);
          final onAccent = dTokens.isLight ? Colors.white : Colors.black;
          return AlertDialog(
            backgroundColor: dTokens.modalSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(
                color: dTokens.primaryAccent.withValues(alpha: 0.6),
                width: 1.4,
              ),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: dTokens.primaryAccent.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.verified_rounded,
                    color: dTokens.primaryAccent,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'ORGANIZATION CREATED',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: dTokens.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Congratulations! "$orgName" is now registered and visible at the Organization Entrance.',
                  style: TextStyle(
                    fontSize: 13,
                    color: dTokens.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'DESIGNATED ENTRANCE ACCESS CODE:',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: dTokens.primaryAccent,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: dTokens.recessedSurface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: dTokens.primaryAccent.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          accessCode,
                          style: TextStyle(
                            fontFamily: AppTheme.fontMono,
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: dTokens.primaryAccent,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.copy_rounded,
                          color: dTokens.primaryAccent,
                          size: 18,
                        ),
                        tooltip: 'Copy Code',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: accessCode));
                          CrystalToast.info(
                            dialogContext,
                            'Access code copied to clipboard!',
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Give this code to the organization founder/owner. When they enter the portal for the first time, they will be prompted to complete their official details.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: dTokens.textMuted,
                    height: 1.35,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  context.pushReplacement('/organizations/$newId');
                },
                child: Text(
                  'VIEW IN DIRECTORY',
                  style: TextStyle(color: dTokens.textSecondary),
                ),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: dTokens.primaryAccent,
                  foregroundColor: onAccent,
                ),
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  context.pushReplacement('/organization/portal');
                },
                icon: const Icon(Icons.login_rounded, size: 16),
                label: const Text(
                  'GO TO ENTRANCE PORTAL',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
                ),
              ),
            ],
          );
        },
      );
    } catch (e) {
      if (!mounted) return;
      CrystalToast.error(context, 'Could not create organization: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  InputDecoration _buildFieldDecoration(
    ArmSphereThemeTokens tokens, {
    String? hintText,
    required IconData prefixIcon,
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: TextStyle(color: tokens.textMuted, fontSize: 13),
      filled: true,
      fillColor: tokens.recessedSurface,
      prefixIcon: Icon(prefixIcon, color: tokens.primaryAccent, size: 20),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: tokens.cardBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: tokens.cardBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: tokens.primaryAccent, width: 1.5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final onAccent = tokens.isLight ? Colors.white : Colors.black;

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.organizationArena,
      backdropMode: MythicBackdropMode.ambient,
      enableEmberVignette: true,
      safeAreaTop: false,
      safeAreaBottom: false,
      appBar: const MythicAppBar(
        title: 'Create Organization',
        leading: CrystalBackButton(),
        actions: [
          CrystalHomeButton(),
          SizedBox(width: 8),
        ],
      ),
      body: CrystalVaporDissolve(
        bottomMargin: MediaQuery.paddingOf(context).bottom + 8.0,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              MediaQuery.paddingOf(context).bottom + 36,
            ),
            children: [
              // Info Card
              ElevatedActionCard(
                borderColor: tokens.primaryAccent.withValues(alpha: 0.4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: tokens.primaryAccent.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: tokens.primaryAccent.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Icon(
                        Icons.shield_outlined,
                        color: tokens.primaryAccent,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ORGANIZATION PROVISIONING',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                              color: tokens.primaryAccent,
                              letterSpacing: 0.8,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Create an organization with its official name and entrance access code. It will immediately show at the portal entrance for the founder to sign in and set up.',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.textSecondary,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              // 1. Organization Name
              Text(
                'ORGANIZATION NAME *',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: tokens.primaryAccent,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _nameCtrl,
                style: TextStyle(color: tokens.textPure, fontSize: 14),
                decoration: _buildFieldDecoration(
                  tokens,
                  hintText: 'e.g. Regional Armwrestling League',
                  prefixIcon: Icons.account_balance_rounded,
                ),
                onChanged: (val) {
                  if (_codeCtrl.text.isEmpty || _codeCtrl.text.startsWith('ORG-')) {
                    _generateSuggestedCode();
                  }
                },
                validator: (val) {
                  if (val == null || val.trim().length < 3) {
                    return 'Organization name must be at least 3 characters';
                  }
                  return null;
                },
              ),

              const SizedBox(height: 20),

              // 2. Entrance Access Code
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'ENTRANCE ACCESS CODE *',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: tokens.primaryAccent,
                      letterSpacing: 0.8,
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _generateSuggestedCode,
                    icon: Icon(
                      Icons.autorenew_rounded,
                      size: 14,
                      color: tokens.primaryAccent,
                    ),
                    label: Text(
                      'Generate',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: tokens.primaryAccent,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: _codeCtrl,
                textCapitalization: TextCapitalization.characters,
                style: TextStyle(
                  fontFamily: AppTheme.fontMono,
                  color: tokens.primaryAccent,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
                decoration: _buildFieldDecoration(
                  tokens,
                  hintText: 'e.g. ORG-2026 or CUSTOM_CODE',
                  prefixIcon: Icons.key_rounded,
                ),
                validator: (val) {
                  if (val == null || val.trim().length < 4) {
                    return 'Access code must be at least 4 characters';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 4),
              Text(
                'The founder will type this exact code to enter their Organization Workstation.',
                style: TextStyle(fontSize: 11, color: tokens.textMuted),
              ),

              const SizedBox(height: 20),

              // 3. Provincial Jurisdiction
              Text(
                'PROVINCE / JURISDICTION',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: tokens.primaryAccent,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: _selectedProvince,
                dropdownColor: tokens.modalSurface,
                style: TextStyle(color: tokens.textPure, fontSize: 14),
                decoration: _buildFieldDecoration(
                  tokens,
                  prefixIcon: Icons.map_outlined,
                ),
                items: _kProvinces.map((prov) {
                  return DropdownMenuItem(
                    value: prov,
                    child: Text(prov),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedProvince = val);
                },
              ),

              const SizedBox(height: 20),

              // 4. City (Optional)
              Text(
                'HEADQUARTERS CITY (OPTIONAL)',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: tokens.primaryAccent,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _cityCtrl,
                style: TextStyle(color: tokens.textPure, fontSize: 14),
                decoration: _buildFieldDecoration(
                  tokens,
                  hintText: 'e.g. Islamabad, Lahore, Peshawar',
                  prefixIcon: Icons.location_city_outlined,
                ),
              ),

              const SizedBox(height: 32),

              // Submit Button
              SizedBox(
                height: 52,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.primaryAccent,
                    foregroundColor: onAccent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _submitting ? null : _submitOrganization,
                  icon: _submitting
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: onAccent,
                          ),
                        )
                      : const Icon(Icons.add_business_rounded, size: 20),
                  label: Text(
                    _submitting ? 'CREATING...' : 'CREATE & PROVISION ORGANIZATION',
                    style: const TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.8,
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
