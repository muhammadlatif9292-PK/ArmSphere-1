import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/event_status_badge.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../../core/widgets/official_qr_pass_sheet.dart';
import '../../../core/widgets/status_chip.dart';
import '../widgets/pkr_payment_widgets.dart';
import 'tournament_screens.dart';

/// Athlete "My Competitions" Hub (`/athlete/competitions`).
///
/// Displays all tournaments the athlete is registered for, live status
/// progression (`REGISTERED` -> `WEIGH-IN` -> `IN BRACKET` -> `PODIUM`),
/// and links to their permanent Profile QR Code in Settings for venue
/// entrance, weigh-in, and referee table check-in.
class MyCompetitionsScreen extends ConsumerWidget {
  const MyCompetitionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = ArmSphereThemeTokens.of(context);
    final regsAsync = ref.watch(myRegistrationsProvider);
    final tournamentsAsync = ref.watch(tournamentProvider);

    final bool insideRootShell = MainShellScope.isInsideShell(context);
    final double bottomDockGap =
        insideRootShell ? MainShellScope.dockTopBoundary(context) : 0.0;
    final double listBottomPadding = insideRootShell
        ? MainShellScope.dockedScrollBottomPadding(context, restingGap: 20.0)
        : (MediaQuery.paddingOf(context).bottom + 24.0);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.championshipBelt,
      enableEmberVignette: true,
      extendBodyBehindAppBar: false,
      safeAreaTop: true,
      safeAreaBottom: false,
      appBar: const MythicAppBar(
        title: 'My Competitions',
        subtitle: 'Registered Brackets & Weigh-In Passes',
        leading: CrystalBackButton(),
        actions: [
          CrystalHomeButton(),
          SizedBox(width: 8),
        ],
      ),
      body: CrystalVaporDissolve(
        bottomMargin: bottomDockGap,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 12, 16, listBottomPadding),
          children: [
          ForgedSurfaceCard(
            borderColor: tokens.primaryAccent.withValues(alpha: 0.45),
            edgeAccentColor: tokens.primaryAccent,
            onTap: () => OfficialQrPassSheet.show(context: context, ref: ref),
            child: Row(
              children: [
                Icon(
                  Icons.qr_code_2_rounded,
                  color: tokens.primaryAccent,
                  size: 28,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PERMANENT PROFILE QR VERIFICATION',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: tokens.primaryAccent,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Present your Profile QR Code at weigh-in, venue entrance, and your assigned table.',
                        style: TextStyle(
                          fontSize: 12,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  color: tokens.primaryAccent,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          regsAsync.when(
            loading: () => Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: CircularProgressIndicator(color: tokens.primaryAccent),
              ),
            ),
            error: (e, _) => Text(
              'Could not load registrations: $e',
              style: TextStyle(color: tokens.textSecondary),
            ),
            data: (regs) {
              final allEvents = tournamentsAsync.valueOrNull ??
                  const <Map<String, dynamic>>[];

              final items = regs;

              if (items.isEmpty) {
                return ForgedSurfaceCard(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      Icon(
                        Icons.emoji_events_outlined,
                        size: 36,
                        color: tokens.textMuted,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'No Active Tournament Registrations',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w800,
                          color: tokens.textPure,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Browse upcoming sanctioned tournaments to register your division. Present your Profile QR Code at weigh-in, venue entrance, and your assigned table.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: tokens.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: tokens.primaryAccent,
                          foregroundColor: tokens.canvas,
                        ),
                        onPressed: () => context.go('/tournaments'),
                        icon: const Icon(Icons.explore_outlined, size: 16),
                        label: const Text(
                          'EXPLORE UPCOMING TOURNAMENTS',
                          style: TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  ),
                );
              }

              return Column(
                children: items.map((reg) {
                  final regId = (reg['id'] ?? reg['registrationId'] ?? 'reg_1')
                      .toString();
                  final eventId = (reg['eventId'] ?? 'tourney_1').toString();
                  final eventMatch = allEvents.firstWhere(
                    (e) => e['id']?.toString() == eventId,
                    orElse: () => <String, dynamic>{},
                  );
                  final eventName = (reg['eventName'] ??
                          eventMatch['name'] ??
                          'Sanctioned Tournament #$eventId')
                      .toString();
                  final eventStatus =
                      (eventMatch['status'] ?? reg['eventStatus'])?.toString();
                  final div = (reg['division'] ?? 'SENIOR').toString();
                  final wt = (reg['weightClass'] ??
                          reg['weightCategory'] ??
                          reg['registeredWeightLabel'] ??
                          '')
                      .toString();
                  final arm = (reg['arm'] ?? 'RIGHT').toString();
                  final status =
                      (reg['status'] ?? 'CONFIRMED').toString().toUpperCase();
                  final canWithdraw = !status.contains('WEIGHED') &&
                      !status.contains('PASSED') &&
                      !status.contains('COMPLETED') &&
                      !status.contains('CANCEL') &&
                      !status.contains('WITHDRAW');
                  final paymentState = resolveRegistrationPaymentState(
                    reg,
                    event: eventMatch.isNotEmpty ? eventMatch : null,
                  );
                  final bool qrEligible = paymentState.isWeighInCleared &&
                      (eventMatch.isNotEmpty
                          ? isEligibleForWeighInQr(eventMatch, reg)
                          : (!status.contains('CANCEL') &&
                              !status.contains('WITHDRAW') &&
                              !status.contains('REJECT') &&
                              !status.contains('COMPLETED')));

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: ForgedSurfaceCard(
                      borderColor: tokens.primaryAccent.withValues(alpha: 0.4),
                      edgeAccentColor: !paymentState.isWeighInCleared
                          ? paymentState.resolveColor(tokens)
                          : (qrEligible
                              ? tokens.semanticEmerald
                              : tokens.primaryAccent),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (paymentState.status != PkrPaymentUiStatus.free)
                                PkrPaymentStatusChip(
                                  paymentState: paymentState,
                                  compact: true,
                                )
                              else
                                StatusChip(
                                  label: status.replaceAll('_', ' '),
                                  color: status.contains('PASSED') ||
                                          status.contains('WEIGHED') ||
                                          status.contains('CONFIRMED')
                                      ? tokens.semanticEmerald
                                      : tokens.primaryAccent,
                                  icon: Icons.verified_user_rounded,
                                ),
                              if (eventStatus != null &&
                                  eventStatus.trim().isNotEmpty)
                                EventStatusBadge(
                                  status: eventStatus,
                                  registrationOpen:
                                      eventMatch['registrationOpen'] as bool?,
                                  compact: true,
                                ),
                              TabularMetricText(
                                '$div • $wt • $arm',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontMono,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.combatSteelBlue,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          StaticSafeNameText(
                            eventName,
                            maxLines: 2,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                              color: tokens.textPure,
                            ),
                          ),
                          if (paymentState.status ==
                                  PkrPaymentUiStatus.rejected &&
                              paymentState.rejectionReason != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Rejected: ${paymentState.rejectionReason}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: AppTheme.fontBody,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: tokens.combatCrimson,
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Text(
                            paymentState.status ==
                                    PkrPaymentUiStatus.pendingVerification
                                ? 'Payment proof submitted — waiting for organizer verification before weigh-in clearance.'
                                : paymentState.status ==
                                        PkrPaymentUiStatus.rejected
                                    ? 'Your payment proof was rejected. Tap Resubmit Proof to upload valid transfer details.'
                                    : paymentState.status ==
                                            PkrPaymentUiStatus
                                                .awaitingSubmission
                                        ? 'Submit your manual PKR transfer receipt or choose Cash at Venue to complete entry.'
                                        : paymentState.status ==
                                                PkrPaymentUiStatus
                                                    .cashDueAtVenue
                                            ? 'Cash due at venue check-in desk. Present your Profile QR Code when paying at check-in.'
                                            : (qrEligible
                                                ? 'Present your Profile QR Code at weigh-in, venue entrance, and your assigned table.'
                                                : 'Weigh-In QR activates within 14 days of event start for active registrations.'),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: tokens.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.canvas.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: tokens.cardBorder),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: Text(
                                    '1. REGISTERED',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      color: tokens.semanticEmerald,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 12,
                                  color: tokens.textMuted,
                                ),
                                Flexible(
                                  child: Text(
                                    '2. PROFILE QR',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      color: qrEligible
                                          ? tokens.primaryAccentLight
                                          : tokens.textMuted,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 12,
                                  color: tokens.textMuted,
                                ),
                                Flexible(
                                  child: Text(
                                    '3. IN BRACKET',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 12,
                                  color: tokens.textMuted,
                                ),
                                Flexible(
                                  child: Text(
                                    '4. PODIUM',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final bool stackVertically =
                                  constraints.maxWidth < 310 ||
                                      MediaQuery.textScalerOf(context).scale(13) >
                                          16.5;

                              final Widget dossierBtn = OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: tokens.textPure,
                                  side: BorderSide(color: tokens.cardBorder),
                                  minimumSize: const Size(0, 44),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 10,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onPressed: () =>
                                    context.push('/tournament/$eventId'),
                                icon: const Icon(
                                  Icons.visibility_outlined,
                                  size: 16,
                                ),
                                label: const Text(
                                  'EVENT DOSSIER',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );

                              final bool needsPaymentAction =
                                  !paymentState.isWeighInCleared;
                              final Widget qrBtn = needsPaymentAction
                                  ? ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: paymentState
                                            .resolveColor(tokens),
                                        foregroundColor: paymentState.tone ==
                                                PkrPaymentStatusTone.crimson
                                            ? Colors.white
                                            : tokens.canvas,
                                        minimumSize: const Size(0, 44),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 10,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                      ),
                                      onPressed: () => context.push(
                                        '/tournament/$eventId/register',
                                      ),
                                      icon: const Icon(
                                        Icons.account_balance_wallet_outlined,
                                        size: 18,
                                      ),
                                      label: Text(
                                        paymentState.shortActionLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    )
                                  : ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: qrEligible
                                            ? tokens.primaryAccent
                                            : tokens.cardSurface,
                                        foregroundColor: qrEligible
                                            ? tokens.canvas
                                            : tokens.textMuted,
                                        disabledBackgroundColor:
                                            tokens.cardSurface,
                                        disabledForegroundColor:
                                            tokens.textMuted,
                                        side: qrEligible
                                            ? null
                                            : BorderSide(
                                                color: tokens.cardBorder,
                                              ),
                                        minimumSize: const Size(0, 44),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 10,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                      ),
                                      onPressed: qrEligible
                                          ? () {
                                              OfficialQrPassSheet.show(
                                                context: context,
                                                ref: ref,
                                                preferredEventId: eventId,
                                                preferredRegistrationId: regId,
                                              );
                                            }
                                          : null,
                                      icon: Icon(
                                        qrEligible
                                            ? Icons.qr_code_2_rounded
                                            : Icons.lock_clock_outlined,
                                        size: 18,
                                      ),
                                      label: Text(
                                        qrEligible
                                            ? 'PROFILE QR'
                                            : 'QR LOCKED',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    );

                              if (stackVertically) {
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    dossierBtn,
                                    const SizedBox(height: 8),
                                    qrBtn,
                                  ],
                                );
                              }

                              return Row(
                                children: [
                                  Expanded(child: dossierBtn),
                                  const SizedBox(width: 10),
                                  Expanded(child: qrBtn),
                                ],
                              );
                            },
                          ),
                          if (canWithdraw) ...[
                            const SizedBox(height: 6),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed: () async {
                                  HapticFeedback.selectionClick();
                                  final ok = await ref
                                      .read(tournamentProvider.notifier)
                                      .withdrawRegistration(
                                        eventId: eventId,
                                        registrationId: regId,
                                      );
                                  if (context.mounted && ok) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      CrystalSnackBar(
                                        content: Text(
                                          'Entry withdrawn for $eventName ($div · $wt · $arm).',
                                        ),
                                        backgroundColor: tokens.semanticAmber,
                                      ),
                                    );
                                  }
                                },
                                icon: Icon(
                                  Icons.cancel_outlined,
                                  size: 14,
                                  color: tokens.combatCrimson,
                                ),
                                label: Text(
                                  'WITHDRAW ENTRY',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 10.5,
                                    color: tokens.combatCrimson,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
          ],
        ),
      ),
    );
  }
}

