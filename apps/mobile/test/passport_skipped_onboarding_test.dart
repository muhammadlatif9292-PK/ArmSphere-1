import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/social_provider.dart';
import 'package:mobile/core/widgets/main_shell_screen.dart';
import 'package:mobile/features/athlete/models/arena_athlete_summary.dart';
import 'package:mobile/features/athlete/screens/athlete_screens.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/verification/models/verification_models.dart';
import 'package:mobile/features/verification/providers/verification_provider.dart';

class _ErrorAthleteProfileNotifier extends AthleteProfileNotifier {
  @override
  Future<Map<String, dynamic>> build() async {
    throw Exception('Athlete profile not found');
  }
}

class _EmptyTeamsNotifier extends MyTeamsNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => const [];
}

class _StaticAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _StaticAuthNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'Passport renders safely with fallback name and finish-profile card when onboarding was skipped (404 profile)',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final auth = _StaticAuthNotifier(
        AuthState(
          status: AuthStatus.authenticated,
          userProfile: const <String, dynamic>{
            'id': 'user_skipped_1',
            'email': 'newpuller@armsphere.test',
            'fullName': '',
            'displayName': '',
            'role': 'ATHLETE',
            'isOnboarded': true,
          },
          activeRole: 'ATHLETE',
          verifiedRoles: const <String>['ATHLETE'],
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith((ref) => auth),
            athleteProfileProvider.overrideWith(_ErrorAthleteProfileNotifier.new),
            myTeamsProvider.overrideWith(_EmptyTeamsNotifier.new),
            verificationStatusProvider.overrideWith(
              (ref) async => VerificationStatusSummary.unverified(),
            ),
          ],
          child: const MaterialApp(
            home: MainShellScope(
              child: AthleteProfileScreen(),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('newpuller'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('passport_complete_profile_card')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('passport_edit_profile_btn')),
        findsNothing,
      );
    },
  );

  testWidgets('ArmSwitchEloCard safely parses string ELO and weight values',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ArmSwitchEloCard(
            profileData: <String, dynamic>{
              'rightArmElo': '1250',
              'leftArmElo': '1180',
              'weightKg': '82.5',
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('1250'), findsOneWidget);
    expect(find.text('1180 pts'), findsOneWidget);
  });

  test('resolveArenaAthleteSummary hides misleading 0.0% win rate when 0W - 0L',
      () {
    final zeroMatches = resolveArenaAthleteSummary(
      authProfile: const {'id': 'u1', 'fullName': 'Fresh Puller'},
      athleteProfile: const {
        'id': 'p1',
        'wins': 0,
        'losses': 0,
        'winRate': 0,
      },
      myTeams: const [],
    );
    expect(zeroMatches.recordLabel, equals('0W - 0L'));
    expect(zeroMatches.winRateLabel, isNull);

    final oneLoss = resolveArenaAthleteSummary(
      authProfile: const {'id': 'u1', 'fullName': 'Puller'},
      athleteProfile: const {
        'id': 'p1',
        'wins': 0,
        'losses': 1,
        'winRate': 0,
      },
      myTeams: const [],
    );
    expect(oneLoss.recordLabel, equals('0W - 1L'));
    expect(oneLoss.winRateLabel, equals('0.0%'));

    final split = resolveArenaAthleteSummary(
      authProfile: const {'id': 'u1', 'fullName': 'Puller'},
      athleteProfile: const {
        'id': 'p1',
        'wins': 1,
        'losses': 1,
        'winRate': 50,
      },
      myTeams: const [],
    );
    expect(split.recordLabel, equals('1W - 1L'));
    expect(split.winRateLabel, equals('50.0%'));
  });
}
