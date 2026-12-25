import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/admin_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_modal_sheet.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../auth/providers/auth_provider.dart';

/// Read-only `SYSTEM_ADMIN` modal sheet for reviewing pre-launch interest
/// submissions (`GET /api/v1/admin/launch-interest`) and copying the
/// formula-safe CSV export (`GET /api/v1/admin/launch-interest/export`).
///
/// Privacy & reliability invariants:
/// - Never writes email addresses or timestamps to Hive or any persistent storage.
/// - Holds rows strictly in transient widget memory while this sheet is open.
/// - Clears all loaded data immediately on dispose or authenticated user change.
/// - Uses `(created_at, id)` keyset cursor pagination with server-authoritative
///   `hasMore` so new signups arriving mid-browse never strand Load More or shift pages.
class AdminLaunchInterestSheet extends ConsumerStatefulWidget {
  final int pageSize;

  const AdminLaunchInterestSheet({
    super.key,
    this.pageSize = 200,
  });

  @override
  ConsumerState<AdminLaunchInterestSheet> createState() =>
      _AdminLaunchInterestSheetState();
}

class _AdminLaunchInterestSheetState
    extends ConsumerState<AdminLaunchInterestSheet> {
  final TextEditingController _searchController = TextEditingController();
  final List<Map<String, dynamic>> _items = <Map<String, dynamic>>[];
  final Set<String> _seenKeys = <String>{};

  String _searchQuery = '';
  int _total = 0;
  String? _nextCursor;
  bool _hasMore = false;
  bool _isLoadingInitial = true;
  bool _isLoadingMore = false;
  bool _isExporting = false;
  String? _error;
  int _requestGeneration = 0;
  CancelToken? _activeCancelToken;

  @override
  void initState() {
    super.initState();
    _loadPage(reset: true);
  }

  @override
  void dispose() {
    _requestGeneration++;
    _activeCancelToken?.cancel('sheet_disposed');
    _items.clear();
    _seenKeys.clear();
    _nextCursor = null;
    _hasMore = false;
    _searchController.dispose();
    super.dispose();
  }

  void _clearInMemoryState() {
    _requestGeneration++;
    _activeCancelToken?.cancel('session_changed');
    _items.clear();
    _seenKeys.clear();
    _total = 0;
    _nextCursor = null;
    _hasMore = false;
    _error = null;
    _isLoadingInitial = false;
    _isLoadingMore = false;
  }

  String _rowKey(Map<String, dynamic> row) {
    final id = row['id']?.toString().trim() ?? '';
    if (id.isNotEmpty) return 'id:$id';
    final email = row['email']?.toString().trim().toLowerCase() ?? '';
    return 'email:$email';
  }

  Future<void> _loadPage({required bool reset}) async {
    if (!reset &&
        (_isLoadingMore ||
            _isLoadingInitial ||
            !_hasMore ||
            _nextCursor == null ||
            _nextCursor!.isEmpty)) {
      return;
    }

    final String? requestCursor = reset ? null : _nextCursor;
    final String query = _searchQuery;
    final int generation = ++_requestGeneration;

    _activeCancelToken?.cancel('superseded');
    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    setState(() {
      if (reset) {
        _items.clear();
        _seenKeys.clear();
        _total = 0;
        _nextCursor = null;
        _hasMore = false;
        _isLoadingInitial = true;
      } else {
        _isLoadingMore = true;
      }
      _error = null;
    });

    try {
      final payload =
          await ref.read(adminRepositoryProvider).getLaunchInterestSubmissions(
                search: query,
                limit: widget.pageSize,
                cursor: requestCursor,
                cancelToken: cancelToken,
              );

      if (!mounted || generation != _requestGeneration) return;

      final rawItems = payload['items'];
      final incoming = rawItems is List
          ? rawItems
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : const <Map<String, dynamic>>[];

      final parsedTotal = (payload['total'] as num?)?.toInt();
      final serverNextCursor = payload['nextCursor']?.toString().trim();
      final serverHasMore = payload['hasMore'] == true &&
          serverNextCursor != null &&
          serverNextCursor.isNotEmpty;

      setState(() {
        for (final row in incoming) {
          final key = _rowKey(row);
          if (_seenKeys.add(key)) {
            _items.add(row);
          }
        }
        _nextCursor = serverHasMore ? serverNextCursor : null;
        _hasMore = serverHasMore;
        _total = parsedTotal ?? _items.length;
        _isLoadingInitial = false;
        _isLoadingMore = false;
      });
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) return;
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _error = e.message ?? e.toString();
        _isLoadingInitial = false;
        _isLoadingMore = false;
      });
    } catch (e) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _error = e.toString();
        _isLoadingInitial = false;
        _isLoadingMore = false;
      });
    }
  }

  void _onSearchChanged(String raw) {
    final next = raw.trim();
    if (next == _searchQuery) return;
    _searchQuery = next;
    _loadPage(reset: true);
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
    // Discard sensitive in-memory emails immediately if the authenticated user changes.
    ref.listen<String?>(
      authProvider.select((s) => s.userProfile?['id']?.toString()),
      (prev, next) {
        if (prev != next) {
          setState(_clearInMemoryState);
          if (next != null && next.isNotEmpty) {
            _loadPage(reset: true);
          }
        }
      },
    );

    final tokens = ArmSphereThemeTokens.of(context);
    final bool hasNewSinceOpen =
        !_isLoadingInitial && _error == null && _total > _items.length && !_hasMore;

    final String subtitle = (!_isLoadingInitial && _error == null)
        ? 'Owner-only · $_total exact ${_total == 1 ? "submission" : "submissions"} · Showing ${_items.length} of $_total'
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
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('admin_launch_interest_search'),
                  controller: _searchController,
                  onChanged: _onSearchChanged,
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
                              _onSearchChanged('');
                            },
                          )
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                key: const ValueKey('admin_launch_interest_refresh'),
                tooltip: 'Refresh list',
                onPressed: _isLoadingInitial
                    ? null
                    : () => _loadPage(reset: true),
                icon: Icon(
                  Icons.refresh_rounded,
                  color: tokens.primaryAccent,
                ),
              ),
            ],
          ),
          if (hasNewSinceOpen) ...[
            const SizedBox(height: 8),
            Text(
              'New submissions arrived during browsing. Tap Refresh to include them.',
              style: TextStyle(
                color: tokens.primaryAccent,
                fontSize: 12,
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (_isLoadingInitial)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: CircularProgressIndicator(),
              ),
            )
          else if (_error != null && _items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Column(
                children: [
                  Text(
                    'Unable to load launch interest list: $_error',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: tokens.combatCrimson,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextButton.icon(
                    onPressed: () => _loadPage(reset: true),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Retry'),
                  ),
                ],
              ),
            )
          else if (_items.isEmpty)
            Padding(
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
            )
          else ...[
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _items.length,
              separatorBuilder: (_, __) => Divider(
                height: 1,
                color: Colors.white.withValues(alpha: 0.1),
              ),
              itemBuilder: (_, index) {
                final row = _items[index];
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
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                'Failed to load more records: $_error',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: tokens.combatCrimson,
                  fontSize: 12,
                ),
              ),
            ],
            if (_hasMore) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                key: const ValueKey('admin_launch_interest_load_more'),
                onPressed: _isLoadingMore ? null : () => _loadPage(reset: false),
                child: _isLoadingMore
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        'Load More (${_items.length} of $_total)',
                      ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
