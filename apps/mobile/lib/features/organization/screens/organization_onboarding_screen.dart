import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../../core/providers/organization_session_provider.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/utils/image_upload_helper.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_stage_scaffold.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/organization_crest_avatar.dart';
import '../../../core/widgets/sticky_form_scaffold.dart';

const List<String> _kProvinces = [
  'Punjab',
  'Sindh',
  'KPK',
  'Balochistan',
  'Islamabad',
  'Gilgit-Baltistan',
  'Azad Kashmir',
  'International',
];

const int _kMaxLogoBytes = 2 * 1024 * 1024; // 2 MB server upload cap

/// Detects real image MIME type from magic bytes (matching backend validation).
String? detectOrganizationLogoMime(Uint8List bytes, String fileName) {
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'image/png';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'image/webp';
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return 'image/jpeg';
  }
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  return null;
}

String _extractFriendlyError(Object err, String fallback) {
  if (err is DioException) {
    final data = err.response?.data;
    if (data is Map) {
      final msg = data['detail'] ?? data['message'] ?? data['error'];
      if (msg != null && msg.toString().trim().isNotEmpty) {
        return msg.toString().trim();
      }
    }
    if (err.message != null && err.message!.trim().isNotEmpty) {
      return err.message!.trim();
    }
  }
  final text = err.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
  return text.isNotEmpty ? text : fallback;
}

/// Normalizes an optional organization social link/handle into a strict `https://`
/// URL or returns `null` when invalid / using a disallowed scheme.
String? normalizeOrganizationSocialInput(String platform, String rawInput) {
  final trimmed = rawInput.trim();
  if (trimmed.isEmpty) return '';
  final lower = trimmed.toLowerCase();
  if (lower.startsWith('javascript:') ||
      lower.startsWith('data:') ||
      lower.startsWith('vbscript:') ||
      lower.startsWith('file:') ||
      lower.startsWith('http://')) {
    return null;
  }
  String candidate;
  if (lower.startsWith('https://')) {
    candidate = trimmed;
  } else if (trimmed.contains('://')) {
    return null;
  } else if (trimmed.contains('.') && !trimmed.startsWith('@')) {
    candidate = 'https://$trimmed';
  } else {
    final handle = trimmed.replaceFirst(RegExp(r'^@+'), '');
    if (handle.isEmpty || handle.contains(' ')) return null;
    candidate = switch (platform) {
      'tiktok' => 'https://www.tiktok.com/@$handle',
      'youtube' => 'https://www.youtube.com/@$handle',
      'instagram' => 'https://www.instagram.com/$handle',
      'facebook' => 'https://www.facebook.com/$handle',
      'x' => 'https://x.com/$handle',
      'whatsapp' => 'https://wa.me/${handle.replaceAll(RegExp(r'[^0-9+]'), '')}',
      _ => 'https://$trimmed',
    };
  }
  final uri = Uri.tryParse(candidate);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      !uri.host.contains('.')) {
    return null;
  }
  return uri.toString();
}

/// Reusable dual-theme Organization Onboarding & Edit Profile screen.
///
/// - When `isEditMode == false`: First-time setup after access-code unlock
///   (`Complete Setup & Enter Deck`).
/// - When `isEditMode == true`: Edit Organization Profile opened from the
///   Executive Deck header (`Save Profile Changes`).
class OrganizationOnboardingScreen extends ConsumerStatefulWidget {
  final bool isEditMode;

  const OrganizationOnboardingScreen({
    super.key,
    this.isEditMode = false,
  });

  @override
  ConsumerState<OrganizationOnboardingScreen> createState() =>
      _OrganizationOnboardingScreenState();
}

class _OrganizationOnboardingScreenState
    extends ConsumerState<OrganizationOnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _shortCodeCtrl = TextEditingController();
  final _presidentNameCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _bioCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _tiktokCtrl = TextEditingController();
  final _youtubeCtrl = TextEditingController();
  final _instagramCtrl = TextEditingController();
  final _facebookCtrl = TextEditingController();
  final _xCtrl = TextEditingController();
  final _whatsappCtrl = TextEditingController();
  final _websiteCtrl = TextEditingController();

  DateTime? _foundationDate;
  String? _selectedProvince;
  String? _currentLogoUrl;
  Uint8List? _localLogoPreviewBytes;
  String? _logoError;
  bool _isUploadingLogo = false;
  bool _isRemovingLogo = false;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    final session = ref.read(organizationSessionProvider);
    _hydrateFromSession(session);
  }

  void _hydrateFromSession(OrganizationSessionState session) {
    final prov = session.province?.trim();
    if (prov != null && _kProvinces.contains(prov)) {
      _selectedProvince = prov;
    } else {
      // Truthful blank default — never fabricate a city or province.
      _selectedProvince = null;
    }
    _shortCodeCtrl.text = session.abbreviation?.trim().toUpperCase() ?? '';
    _cityCtrl.text = session.city?.trim() ?? '';
    _presidentNameCtrl.text = session.presidentName?.trim() ?? '';
    _bioCtrl.text = session.bio?.trim() ?? '';
    _emailCtrl.text = session.contactEmail?.trim() ?? '';
    _phoneCtrl.text = session.contactPhone?.trim() ?? '';
    final links = session.socialLinks;
    _tiktokCtrl.text = links['tiktok'] ?? '';
    _youtubeCtrl.text = links['youtube'] ?? '';
    _instagramCtrl.text = links['instagram'] ?? session.socialHandle?.trim() ?? '';
    _facebookCtrl.text = links['facebook'] ?? '';
    _xCtrl.text = links['x'] ?? '';
    _whatsappCtrl.text = links['whatsapp'] ?? '';
    _websiteCtrl.text = links['website'] ?? session.websiteUrl?.trim() ?? '';
    _currentLogoUrl = session.logoUrl?.trim();
    if (session.foundationDate != null && session.foundationDate!.isNotEmpty) {
      _foundationDate = DateTime.tryParse(session.foundationDate!);
    }
  }

  @override
  void dispose() {
    _shortCodeCtrl.dispose();
    _presidentNameCtrl.dispose();
    _cityCtrl.dispose();
    _bioCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _tiktokCtrl.dispose();
    _youtubeCtrl.dispose();
    _instagramCtrl.dispose();
    _facebookCtrl.dispose();
    _xCtrl.dispose();
    _whatsappCtrl.dispose();
    _websiteCtrl.dispose();
    super.dispose();
  }

  void _invalidateOrgCaches(String orgId) {
    ref.invalidate(organizationsProvider);
    ref.invalidate(allOrganizationsProvider);
    if (orgId.isNotEmpty) {
      ref.invalidate(organizationDetailProvider(orgId));
    }
    ref.invalidate(tournamentProvider);
  }

  Future<void> _showLogoSourcePicker() async {
    if (_isUploadingLogo || _isRemovingLogo || _isSubmitting) return;
    HapticFeedback.selectionClick();
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final tokens = ArmSphereThemeTokens.of(sheetCtx);
        return SafeArea(
          child: Container(
            key: const ValueKey('org_logo_source_sheet'),
            margin: const EdgeInsets.all(14),
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
            decoration: BoxDecoration(
              color: tokens.modalSurface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: tokens.primaryAccent.withValues(alpha: 0.45),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'SELECT ORGANIZATION LOGO',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.9,
                    color: tokens.primaryAccent,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Square JPEG, PNG, or WebP emblem up to 2 MB.',
                  style: TextStyle(
                    fontSize: 12,
                    color: tokens.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  key: const ValueKey('org_logo_pick_gallery'),
                  leading: Icon(Icons.photo_library_outlined, color: tokens.primaryAccent),
                  title: Text('Choose from Gallery', style: TextStyle(color: tokens.textPure, fontWeight: FontWeight.w700)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  onTap: () => Navigator.of(sheetCtx).pop(ImageSource.gallery),
                ),
                ListTile(
                  key: const ValueKey('org_logo_pick_camera'),
                  leading: Icon(Icons.photo_camera_outlined, color: tokens.primaryAccent),
                  title: Text('Take a Photo', style: TextStyle(color: tokens.textPure, fontWeight: FontWeight.w700)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  onTap: () => Navigator.of(sheetCtx).pop(ImageSource.camera),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (source != null && mounted) {
      await _pickAndUploadLogo(source);
    }
  }

  Future<void> _pickAndUploadLogo(ImageSource source) async {
    setState(() {
      _isUploadingLogo = true;
      _logoError = null;
    });

    final session = ref.read(organizationSessionProvider);
    final orgId = session.orgId ?? '';
    final token = session.token;

    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: source,
        maxWidth: 960,
        maxHeight: 960,
        imageQuality: 80,
      );
      if (picked == null) {
        if (mounted) setState(() => _isUploadingLogo = false);
        return;
      }

      final rawBytes = await picked.readAsBytes();
      final prepared = await prepareImageForUpload(
        bytes: rawBytes,
        fileName: picked.name,
        fallbackStem: 'organization_logo',
        maxBytes: _kMaxLogoBytes,
      );
      if (!prepared.success ||
          prepared.bytes == null ||
          prepared.mimeType == null ||
          prepared.fileName == null) {
        if (mounted) {
          setState(() {
            _isUploadingLogo = false;
            _logoError = prepared.errorMessage ??
                'Only JPEG, PNG, or WebP images are supported.';
          });
        }
        return;
      }

      final bytes = prepared.bytes!;
      final mimeType = prepared.mimeType!;
      final fileName = prepared.fileName!;

      if (mounted) {
        setState(() {
          _localLogoPreviewBytes = bytes;
        });
      }

      final updatedOrg = await ref.read(organizationRepositoryProvider).uploadOrganizationLogo(
            organizationId: orgId,
            fileName: fileName,
            mimeType: mimeType,
            bytes: bytes,
            token: token,
          );

      await ref.read(organizationSessionProvider.notifier).applyOrganizationUpdate(updatedOrg);
      _invalidateOrgCaches(orgId);

      if (mounted) {
        setState(() {
          _isUploadingLogo = false;
          _currentLogoUrl = updatedOrg['logoUrl']?.toString().trim();
          _localLogoPreviewBytes = null;
          _logoError = null;
        });
        CrystalToast.success(context, 'Organization logo uploaded!');
      }
    } on PlatformException catch (err) {
      if (mounted) {
        setState(() {
          _isUploadingLogo = false;
          _localLogoPreviewBytes = null;
          _logoError = formatImagePickerError(err);
        });
        CrystalToast.error(context, _logoError!);
      }
    } catch (err) {
      if (mounted) {
        setState(() {
          _isUploadingLogo = false;
          _localLogoPreviewBytes = null;
          _logoError = _extractFriendlyError(err, 'Failed to upload logo. Please try again.');
        });
        CrystalToast.error(context, _logoError!);
      }
    }
  }

  Future<void> _removeLogo() async {
    if (_isUploadingLogo || _isRemovingLogo || _isSubmitting) return;
    HapticFeedback.selectionClick();
    setState(() {
      _isRemovingLogo = true;
      _logoError = null;
    });

    final session = ref.read(organizationSessionProvider);
    final orgId = session.orgId ?? '';
    final token = session.token;

    try {
      final updatedOrg = await ref.read(organizationRepositoryProvider).removeOrganizationLogo(
            organizationId: orgId,
            token: token,
          );
      await ref.read(organizationSessionProvider.notifier).applyOrganizationUpdate(updatedOrg);
      _invalidateOrgCaches(orgId);
      if (mounted) {
        setState(() {
          _isRemovingLogo = false;
          _currentLogoUrl = null;
          _localLogoPreviewBytes = null;
        });
        CrystalToast.info(context, 'Organization logo removed.');
      }
    } catch (err) {
      if (mounted) {
        setState(() {
          _isRemovingLogo = false;
          _logoError = _extractFriendlyError(err, 'Could not remove logo.');
        });
        CrystalToast.error(context, _logoError!);
      }
    }
  }

  Future<void> _pickFoundationDate() async {
    HapticFeedback.selectionClick();
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _foundationDate ?? DateTime(2018, 1, 1),
      firstDate: DateTime(1950),
      lastDate: now,
      builder: (dialogContext, child) {
        final dTokens = ArmSphereThemeTokens.of(dialogContext);
        final baseTheme = dTokens.isLight ? ThemeData.light() : ThemeData.dark();
        final onAccent = dTokens.isLight ? Colors.white : Colors.black;
        return Theme(
          data: baseTheme.copyWith(
            colorScheme: baseTheme.colorScheme.copyWith(
              primary: dTokens.primaryAccent,
              onPrimary: onAccent,
              surface: dTokens.modalSurface,
              onSurface: dTokens.textPure,
            ),
            dialogTheme: DialogThemeData(
              backgroundColor: dTokens.modalSurface,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null && mounted) {
      setState(() {
        _foundationDate = picked;
      });
    }
  }

  Future<void> _submitForm() async {
    if (!_formKey.currentState!.validate()) return;
    if (!widget.isEditMode && _foundationDate == null) {
      CrystalToast.error(context, 'Please select your organization foundation date.');
      return;
    }
    if (_selectedProvince == null || _selectedProvince!.trim().isEmpty) {
      CrystalToast.error(context, 'Please select your provincial jurisdiction.');
      return;
    }

    setState(() => _isSubmitting = true);
    HapticFeedback.mediumImpact();

    final session = ref.read(organizationSessionProvider);
    final orgId = session.orgId ?? '';
    final token = session.token;
    final repo = ref.read(organizationRepositoryProvider);

    final rawSocialEntries = <String, String>{
      'tiktok': _tiktokCtrl.text,
      'youtube': _youtubeCtrl.text,
      'instagram': _instagramCtrl.text,
      'facebook': _facebookCtrl.text,
      'x': _xCtrl.text,
      'whatsapp': _whatsappCtrl.text,
      'website': _websiteCtrl.text,
    };
    final normalizedSocialLinks = <String, String>{};
    for (final entry in rawSocialEntries.entries) {
      final raw = entry.value.trim();
      if (raw.isEmpty) continue;
      final normalized = normalizeOrganizationSocialInput(entry.key, raw);
      if (normalized == null || normalized.isEmpty) {
        setState(() => _isSubmitting = false);
        CrystalToast.error(
          context,
          'Please enter a valid https:// link or handle for ${entry.key.toUpperCase()}.',
        );
        return;
      }
      normalizedSocialLinks[entry.key] = normalized;
    }

    final shortCode = _shortCodeCtrl.text.trim().toUpperCase();
    final payload = <String, dynamic>{
      'presidentName': _presidentNameCtrl.text.trim(),
      if (_foundationDate != null)
        'foundationDate': _foundationDate!.toIso8601String(),
      'province': _selectedProvince!.trim(),
      'city': _cityCtrl.text.trim(),
      'abbreviation': shortCode,
      'shortCode': shortCode,
      'bio': _bioCtrl.text.trim(),
      'contactEmail': _emailCtrl.text.trim(),
      'contactPhone': _phoneCtrl.text.trim(),
      'socialHandle': normalizedSocialLinks['instagram'] ??
          normalizedSocialLinks['tiktok'] ??
          normalizedSocialLinks['facebook'] ??
          '',
      'websiteUrl': normalizedSocialLinks['website'] ?? '',
      'socialLinks': normalizedSocialLinks,
    };

    try {
      final updatedOrg = widget.isEditMode
          ? await repo.updateOrganizationProfile(
              organizationId: orgId,
              token: token,
              data: payload,
            )
          : await repo.completeOnboarding(
              organizationId: orgId,
              token: token,
              data: payload,
            );

      if (widget.isEditMode && orgId.isNotEmpty) {
        try {
          final hive = ref.read(hiveStorageProvider);
          final staleItems = hive
              .getQueueItems()
              .where(
                (item) =>
                    item['actionType']?.toString() ==
                        'UPDATE_ORGANIZATION_PROFILE' &&
                    item['endpoint']?.toString() == '/organizations/$orgId',
              )
              .toList();
          for (final stale in staleItems) {
            final staleId = stale['id']?.toString() ?? '';
            if (staleId.isNotEmpty) {
              await hive.removeQueueItem(staleId);
            }
          }
        } catch (_) {}
      }

      await ref.read(organizationSessionProvider.notifier).applyOrganizationUpdate(
            {
              ...updatedOrg,
              if (!widget.isEditMode) 'isOnboarded': true,
            },
            preserveLogoIfMissing: true,
          );
      _invalidateOrgCaches(orgId);

      if (!mounted) return;
      if (widget.isEditMode) {
        CrystalToast.success(context, 'Organization profile updated!');
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/organization/deck');
        }
      } else {
        CrystalToast.success(context, 'Organization setup complete!');
        context.go('/organization/deck');
      }
    } on DioException catch (e) {
      final isOfflineError = e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.sendTimeout ||
          e.type == DioExceptionType.receiveTimeout;
      if (widget.isEditMode && isOfflineError && orgId.isNotEmpty) {
        try {
          final hive = ref.read(hiveStorageProvider);
          final existingPending = hive
              .getQueueItems()
              .where(
                (item) =>
                    item['actionType']?.toString() ==
                        'UPDATE_ORGANIZATION_PROFILE' &&
                    item['endpoint']?.toString() == '/organizations/$orgId',
              )
              .firstOrNull;
          final keyToUse = existingPending?['idempotencyKey']
                  ?.toString()
                  .trim()
                  .isNotEmpty ==
              true
              ? existingPending!['idempotencyKey'].toString()
              : 'idem_org_profile_${orgId}_${DateTime.now().millisecondsSinceEpoch}';
          await hive.enqueueAction(
            actionType: 'UPDATE_ORGANIZATION_PROFILE',
            endpoint: '/organizations/$orgId',
            method: 'PATCH',
            payload: payload,
            idempotencyKey: keyToUse,
            ownerId: orgId,
          );
          await ref
              .read(organizationSessionProvider.notifier)
              .applyOrganizationUpdate(
                payload,
                preserveLogoIfMissing: true,
              );
          _invalidateOrgCaches(orgId);
          if (!mounted) return;
          CrystalToast.info(
            context,
            'Saved offline — will sync automatically when online.',
          );
          if (context.canPop()) {
            context.pop();
          } else {
            context.go('/organization/deck');
          }
          return;
        } catch (_) {}
      }
      if (mounted) {
        CrystalToast.error(
          context,
          _extractFriendlyError(
            e,
            widget.isEditMode
                ? 'Failed to save organization profile.'
                : 'Failed to complete onboarding.',
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        CrystalToast.error(
          context,
          _extractFriendlyError(
            e,
            widget.isEditMode
                ? 'Failed to save organization profile.'
                : 'Failed to complete onboarding.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final session = ref.watch(organizationSessionProvider);
    final orgName = ArmSphereFormatters.formatOrganizationName(
      session.orgName,
      fallback: 'Sanctioning Organization',
    );
    final previewAbbr = _shortCodeCtrl.text.trim().isNotEmpty
        ? _shortCodeCtrl.text.trim().toUpperCase()
        : session.abbreviation;
    final hasRemoteLogo =
        _currentLogoUrl != null && _currentLogoUrl!.trim().isNotEmpty;

    return StickyFormScaffold(
      stageDomain: ArmSphereStageDomain.governance,
      appBar: MythicAppBar(
        title: widget.isEditMode
            ? 'EDIT ORGANIZATION'
            : 'SETUP YOUR ORGANIZATION',
        leading: const CrystalBackButton(),
        actions: widget.isEditMode
            ? const [SizedBox(width: 8)]
            : const [
                CrystalHomeButton(),
                SizedBox(width: 8),
              ],
      ),
      primaryActionLabel: widget.isEditMode
          ? 'SAVE PROFILE CHANGES'
          : 'COMPLETE SETUP & ENTER DECK',
      primaryActionIcon: widget.isEditMode
          ? Icons.save_outlined
          : Icons.verified_outlined,
      isLoading: _isSubmitting,
      onPrimaryAction: _submitForm,
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Organization Logo Crest Picker (Champagne Gold framed preview)
            ElevatedActionCard(
              borderColor: tokens.primaryAccent.withValues(alpha: 0.45),
              child: Column(
                children: [
                  Row(
                    children: [
                      GestureDetector(
                        key: const ValueKey('org_logo_picker_avatar'),
                        onTap: _showLogoSourcePicker,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if (_localLogoPreviewBytes != null)
                              Container(
                                width: 80,
                                height: 80,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: tokens.primaryAccent,
                                    width: 2.0,
                                  ),
                                ),
                                child: ClipOval(
                                  child: Image.memory(
                                    _localLogoPreviewBytes!,
                                    fit: BoxFit.cover,
                                    width: 76,
                                    height: 76,
                                  ),
                                ),
                              )
                            else
                              OrganizationCrestAvatar(
                                logoUrl: _currentLogoUrl,
                                organizationName: orgName,
                                abbreviation: previewAbbr,
                                size: 80,
                                borderColor: tokens.primaryAccent,
                                borderWidth: 2.0,
                                showGlow: true,
                                enableFullScreenViewer: true,
                              ),
                            if (_isUploadingLogo || _isRemovingLogo)
                              Container(
                                width: 80,
                                height: 80,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.black.withValues(alpha: 0.56),
                                ),
                                child: Center(
                                  child: SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                      color: tokens.primaryAccent,
                                    ),
                                  ),
                                ),
                              )
                            else
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: tokens.primaryAccent,
                                    border: Border.all(
                                      color: tokens.canvas,
                                      width: 2,
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.camera_alt_rounded,
                                    size: 13,
                                    color: tokens.isLight
                                        ? Colors.white
                                        : Colors.black,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              orgName.toUpperCase(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w900,
                                fontSize: 13.5,
                                color: tokens.isLight
                                    ? tokens.primaryAccent
                                    : tokens.primaryAccentLight,
                                letterSpacing: 0.4,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              widget.isEditMode
                                  ? 'Update crest, short code, and official contact details.'
                                  : 'Upload your real crest and complete your official profile.',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.3,
                                color: tokens.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                OutlinedButton.icon(
                                  key: const ValueKey('org_logo_upload_btn'),
                                  onPressed: (_isUploadingLogo || _isRemovingLogo)
                                      ? null
                                      : _showLogoSourcePicker,
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: tokens.primaryAccent,
                                    side: BorderSide(
                                      color: tokens.primaryAccent
                                          .withValues(alpha: 0.65),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    minimumSize: const Size(0, 32),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  icon: Icon(
                                    hasRemoteLogo
                                        ? Icons.edit_outlined
                                        : Icons.upload_rounded,
                                    size: 14,
                                  ),
                                  label: Text(
                                    _isUploadingLogo
                                        ? 'Uploading...'
                                        : (hasRemoteLogo
                                            ? 'Change Logo'
                                            : 'Upload Logo'),
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (hasRemoteLogo)
                                  TextButton.icon(
                                    key: const ValueKey('org_logo_remove_btn'),
                                    onPressed:
                                        (_isUploadingLogo || _isRemovingLogo)
                                            ? null
                                            : _removeLogo,
                                    style: TextButton.styleFrom(
                                      foregroundColor: tokens.combatCrimson,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 6,
                                      ),
                                      minimumSize: const Size(0, 32),
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                      size: 14,
                                    ),
                                    label: Text(
                                      _isRemovingLogo ? 'Removing...' : 'Remove',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (_logoError != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.combatCrimson.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: tokens.combatCrimson.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            size: 15,
                            color: tokens.combatCrimson,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _logoError!,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: tokens.combatCrimson,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 22),

            // 2. Identity & Short Code
            _buildSectionHeader(tokens, 'IDENTITY & SHORT CODE', Icons.badge_outlined),
            const SizedBox(height: 12),

            TextFormField(
              key: const ValueKey('org_short_code_field'),
              controller: _shortCodeCtrl,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [
                LengthLimitingTextInputFormatter(8),
                FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
              ],
              onChanged: (_) => setState(() {}),
              style: TextStyle(
                color: tokens.textPure,
                fontSize: 14,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
              ),
              decoration: _buildInputDecoration(
                tokens: tokens,
                label: 'Short Code / Abbreviation',
                hint: 'e.g. PAL (2–8 chars)',
                icon: Icons.short_text_rounded,
              ),
              validator: (val) {
                final trimmed = (val ?? '').trim();
                if (trimmed.isEmpty) return null; // Optional if monogram derived
                if (trimmed.length < 2 || trimmed.length > 8) {
                  return 'Short code must be between 2 and 8 characters';
                }
                return null;
              },
            ),

            const SizedBox(height: 16),

            TextFormField(
              key: const ValueKey('org_bio_field'),
              controller: _bioCtrl,
              maxLines: 3,
              maxLength: 500,
              style: TextStyle(color: tokens.textPure, fontSize: 13.5),
              decoration: _buildInputDecoration(
                tokens: tokens,
                label: 'Bio / Description',
                hint: 'Mission, league format, and sanctioned divisions',
                icon: Icons.description_outlined,
              ),
            ),

            const SizedBox(height: 20),

            // 3. Executive Leadership
            _buildSectionHeader(tokens, 'EXECUTIVE LEADERSHIP', Icons.person_outline),
            const SizedBox(height: 12),

            TextFormField(
              key: const ValueKey('org_president_field'),
              controller: _presidentNameCtrl,
              style: TextStyle(color: tokens.textPure, fontSize: 14),
              decoration: _buildInputDecoration(
                tokens: tokens,
                label: widget.isEditMode
                    ? 'President / Director Full Name'
                    : 'President / Director Full Name *',
                hint: 'Enter full name',
                icon: Icons.person_outline,
              ),
              validator: (val) {
                if (val == null || val.trim().length < 2) {
                  return 'Please enter president / director full name';
                }
                return null;
              },
            ),

            const SizedBox(height: 16),

            InkWell(
              onTap: _pickFoundationDate,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
                decoration: BoxDecoration(
                  color: tokens.recessedSurface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _foundationDate != null
                        ? tokens.primaryAccent.withValues(alpha: 0.6)
                        : tokens.cardBorder,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.calendar_today_outlined,
                      color: tokens.primaryAccent,
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _foundationDate == null
                            ? (widget.isEditMode
                                ? 'Date of Foundation (Optional)'
                                : 'Select Date of Foundation *')
                            : 'Founded: ${DateFormat('MMMM d, yyyy').format(_foundationDate!)}',
                        style: TextStyle(
                          color: _foundationDate == null
                              ? tokens.textSecondary
                              : tokens.textPure,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.edit_calendar_outlined,
                      color: tokens.primaryAccent,
                      size: 18,
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 24),

            // 4. Jurisdiction & Headquarters
            _buildSectionHeader(
              tokens,
              'JURISDICTION & HEADQUARTERS',
              Icons.location_on_outlined,
            ),
            const SizedBox(height: 12),

            DropdownButtonFormField<String>(
              key: const ValueKey('org_province_dropdown'),
              initialValue: _selectedProvince,
              hint: Text(
                'Select Province',
                style: TextStyle(
                  color: tokens.textMuted,
                  fontSize: 13.5,
                ),
              ),
              dropdownColor: tokens.modalSurface,
              borderRadius: BorderRadius.circular(14),
              elevation: 16,
              iconEnabledColor: tokens.primaryAccent,
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
              decoration: _buildInputDecoration(
                tokens: tokens,
                label: 'Province *',
                hint: 'Select Province',
                icon: Icons.map_outlined,
              ).copyWith(
                fillColor: tokens.recessedSurface,
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: tokens.primaryAccent.withValues(alpha: 0.35),
                    width: 1.1,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: tokens.primaryAccent,
                    width: 1.6,
                  ),
                ),
              ),
              items: [
                for (int idx = 0; idx < _kProvinces.length; idx++)
                  DropdownMenuItem(
                    value: _kProvinces[idx],
                    child: Text(
                      _kProvinces[idx],
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
              validator: (val) {
                if (val == null || val.trim().isEmpty) {
                  return 'Province is required';
                }
                return null;
              },
              onChanged: (val) {
                setState(() => _selectedProvince = val);
              },
            ),

            const SizedBox(height: 16),

            TextFormField(
              key: const ValueKey('org_city_field'),
              controller: _cityCtrl,
              style: TextStyle(color: tokens.textPure, fontSize: 14),
              decoration: _buildInputDecoration(
                tokens: tokens,
                label: 'Headquarters City *',
                hint: 'Enter City',
                icon: Icons.location_city_outlined,
              ),
              validator: (val) {
                if (val == null || val.trim().length < 2) {
                  return 'Headquarters city is required';
                }
                return null;
              },
            ),

            const SizedBox(height: 24),

            // 5. Official Communications
            _buildSectionHeader(
              tokens,
              'OFFICIAL COMMUNICATIONS',
              Icons.contact_mail_outlined,
            ),
            const SizedBox(height: 12),

            TextFormField(
              key: const ValueKey('org_email_field'),
              controller: _emailCtrl,
              scrollPadding: const EdgeInsets.only(bottom: 110),
              keyboardType: TextInputType.emailAddress,
              style: TextStyle(color: tokens.textPure, fontSize: 14),
              decoration: _buildInputDecoration(
                tokens: tokens,
                label: 'Official Contact Email',
                hint: 'contact@yourorganization.org',
                icon: Icons.email_outlined,
              ),
              validator: (val) {
                final trimmed = (val ?? '').trim();
                if (trimmed.isEmpty) return null;
                if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(trimmed)) {
                  return 'Please enter a valid email address';
                }
                return null;
              },
            ),

            const SizedBox(height: 16),

            TextFormField(
              key: const ValueKey('org_phone_field'),
              controller: _phoneCtrl,
              scrollPadding: const EdgeInsets.only(bottom: 110),
              keyboardType: TextInputType.phone,
              style: TextStyle(color: tokens.textPure, fontSize: 14),
              decoration: _buildInputDecoration(
                tokens: tokens,
                label: 'Official Contact Phone',
                hint: '+92 300 0000000',
                icon: Icons.phone_outlined,
              ),
            ),

            const SizedBox(height: 24),

            // 6. Optional Social & Web Links (strict https:// normalized)
            _buildSectionHeader(
              tokens,
              'SOCIAL & WEB LINKS (OPTIONAL)',
              Icons.public_rounded,
            ),
            const SizedBox(height: 6),
            Text(
              'Only filled links appear as clickable badges on your public profile.',
              style: TextStyle(
                fontSize: 11.5,
                color: tokens.textMuted,
              ),
            ),
            const SizedBox(height: 12),

            for (final field in <(String, String, String, String, IconData, TextEditingController)>[
              ('tiktok', 'TikTok', '@yourleague or https://tiktok.com/@...', 'org_social_tiktok_field', Icons.music_note_rounded, _tiktokCtrl),
              ('youtube', 'YouTube', '@yourleague or https://youtube.com/@...', 'org_social_youtube_field', Icons.play_circle_outline_rounded, _youtubeCtrl),
              ('instagram', 'Instagram', '@yourleague or https://instagram.com/...', 'org_social_instagram_field', Icons.camera_alt_outlined, _instagramCtrl),
              ('facebook', 'Facebook', 'https://facebook.com/yourleague', 'org_social_facebook_field', Icons.thumb_up_outlined, _facebookCtrl),
              ('x', 'X / Twitter', '@yourleague or https://x.com/...', 'org_social_x_field', Icons.alternate_email_rounded, _xCtrl),
              ('whatsapp', 'WhatsApp Channel', 'https://whatsapp.com/channel/...', 'org_social_whatsapp_field', Icons.chat_outlined, _whatsappCtrl),
              ('website', 'Official Website', 'https://yourorganization.org', 'org_social_website_field', Icons.language_rounded, _websiteCtrl),
            ]) ...[
              TextFormField(
                key: ValueKey(field.$4),
                controller: field.$6,
                scrollPadding: const EdgeInsets.only(bottom: 110),
                keyboardType: TextInputType.url,
                autocorrect: false,
                style: TextStyle(color: tokens.textPure, fontSize: 13.5),
                decoration: _buildInputDecoration(
                  tokens: tokens,
                  label: field.$2,
                  hint: field.$3,
                  icon: field.$5,
                ),
                validator: (val) {
                  final trimmed = (val ?? '').trim();
                  if (trimmed.isEmpty) return null;
                  if (normalizeOrganizationSocialInput(field.$1, trimmed) == null) {
                    return 'Enter a valid https:// link or handle';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
            ],

            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(
    ArmSphereThemeTokens tokens,
    String title,
    IconData icon,
  ) {
    return Row(
      children: [
        Icon(icon, color: tokens.primaryAccent, size: 16),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
              color: tokens.primaryAccent,
            ),
          ),
        ),
      ],
    );
  }

  InputDecoration _buildInputDecoration({
    required ArmSphereThemeTokens tokens,
    required String label,
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: TextStyle(color: tokens.textSecondary, fontSize: 13),
      hintStyle: TextStyle(color: tokens.textMuted, fontSize: 12),
      prefixIcon: Icon(icon, color: tokens.primaryAccent, size: 20),
      filled: true,
      fillColor: tokens.recessedSurface,
      contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      isDense: false,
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
}
