import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/admin_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_modal_sheet.dart';
import '../../../core/widgets/crystal_toast.dart';

/// Read-only `SYSTEM_ADMIN` modal sheet for reviewing pre-launch interest
/// submissions (`GET /api/v1/admin/launch-interest`) and copying the
/// formula-safe CSV export (`GET /api/v1/admin/launch-interest/export`).
class AdminLaunchInterestSheet extends ConsumerStatefulWidget {
  const AdminLaunchInterestSheet({super.key});

  @override
  ConsumerState<AdminLaunchInterestSheet> createState() =>
      _AdminLaunchInterestSheetState();
}

class _AdminLaunchInterestSheetState
    extends ConsumerState<AdminLaunchInterestSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  bool _isExporting = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _formatTimestamp(dynamic raw) {
    final text = raw?.toString() ?? '';
    if (text.isEmpty) return '—';
    final parsed = DateTime.tryParse(text);
    if (parsed == null) return text;
    final utc = parsed.toUtc();
    final y = utc.year.toString().padLeft(4, '0');
    final m = utc.month.toString().padLeft(2, '0');
    final d = utc.day.toString().padLeft(2, '0');
    final hh = utc.hour.toString().padLeft(2, '0');
    final mm = utc.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm UTC';
  }

  Future<void> _copyCsvExport() async {
    if (_isExporting) return;
    final tokens = ArmSphereThemeTokens.of(context);
    setState(() => _isExporting = true);
    try {
      final csv =
          await ref.read(adminRepositoryProvider).exportLaunchInterestCsv();
      await Clipboard.setData(ClipboardData(text: csv));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text('Launch interest CSV copied to clipboard.'),
          backgroundColor: tokens.semanticEmerald,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text('CSV export failed: $e'),
          backgroundColor: tokens.combatCrimson,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final submissionsAsync =
        ref.watch(adminLaunchInterestProvider(_searchQuery));

    final exactTotal = (submissionsAsync.valueOrNull?['total'] as num?)?.toInt();
    final subtitle = exactTotal != null
        ? 'Owner-only · $exactTotal exact ${exactTotal == 1 ? "submission" : "submissions"}'
        : 'Owner-only · Private pre-launch email list';

    return CrystalModalSheet(
      title: 'LAUNCH INTEREST LIST',
      subtitle: subtitle,
      headerIcon: Icons.mark_email_read_rounded,
      primaryActionLabel: 'Copy CSV',
      primaryActionIcon: Icons.copy_rounded,
      primaryActionKey: const ValueKey('admin_launch_interest_copy_csv'),
      isPrimaryLoading: _isExporting,
      secondaryActionLabel: 'Close',
      onPrimaryAction: _copyCsvExport,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('admin_launch_interest_search'),
            controller: _searchController,
            onChanged: (value) {
              setState(() => _searchQuery = value.trim());
            },
            style: TextStyle(
              color: tokens.textPure,
              fontSize: 13.5,
            ),
            decoration: CrystalModalSheet.inputDecoration(
              labelText: 'Filter by email',
              hintText: 'Search submitted emails...',
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 18,
                color: tokens.primaryAccent,
              ),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                      },
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 12),
          submissionsAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: CircularProgressIndicator(),
              ),
            ),
            error: (err, _) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Column(
                children: [
                  Text(
                    'Unable to load launch interest list: $err',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: tokens.combatCrimson,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextButton.icon(
                    onPressed: () => ref.invalidate(
                      adminLaunchInterestProvider(_searchQuery),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Retry'),
                  ),
                ],
              ),
            ),
            data: (payload) {
              final rawItems = payload['items'];
              final items = rawItems is List
                  ? rawItems
                      .whereType<Map>()
                      .map((e) => Map<String, dynamic>.from(e))
                      .toList()
                  : const <Map<String, dynamic>>[];

              if (items.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Text(
                    _searchQuery.isEmpty
                        ? 'No interest submissions yet.'
                        : 'No submissions match "$_searchQuery".',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: tokens.textPure.withValues(alpha: 0.72),
                      fontSize: 13,
                    ),
                  ),
                );
              }

              return ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: items.length,
                separatorBuilder: (_, __) => Divider(
                  height: 1,
                  color: Colors.white.withValues(alpha: 0.1),
                ),
                itemBuilder: (_, index) {
                  final row = items[index];
                  final email = row['email']?.toString() ?? '—';
                  final submittedAt = _formatTimestamp(row['createdAt']);
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          email,
                          style: TextStyle(
                            color: tokens.textPure,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          submittedAt,
                          style: TextStyle(
                            color: tokens.textPure.withValues(alpha: 0.65),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}
