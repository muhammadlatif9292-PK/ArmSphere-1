import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile/core/theme/app_theme.dart';
import '../../../core/utils/reduced_motion.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/forged_surface_card.dart';

class RulebookAccordionWidget extends StatefulWidget {
  final Map<String, dynamic> tournament;

  const RulebookAccordionWidget({
    super.key,
    required this.tournament,
  });

  @override
  State<RulebookAccordionWidget> createState() =>
      _RulebookAccordionWidgetState();
}

class _RulebookAccordionWidgetState extends State<RulebookAccordionWidget> {
  final Map<int, bool> _expandedState = {
    0: false, // Competition Rules
    1: false, // Equipment
    2: false, // Scoring
    3: false, // Fouls
    4: false, // Conduct
    5: false, // Anti-Doping
    6: false, // Disputes
  };

  final List<Map<String, dynamic>> _ruleSections = [
    {
      'title': '1. Eligibility & Athlete Verification',
      'icon': Icons.verified_user_rounded,
      'badge': 'TIER GATE',
      'accentColor': AppTheme.emerald,
      'content': [
        '• Athletes must pass Tier 2 identity verification before sanctioned entry.',
        '• Official weigh-in and arm classification conducted at the venue.',
        '• One verified athlete identity per registration; entries are non-transferable.',
        '• Entry may be gated by payment verification for paid events.',
      ],
    },
    {
      'title': '2. Competition Rules',
      'icon': Icons.gavel_rounded,
      'badge': 'PRO STANDARDS',
      'accentColor': AppTheme.goldPrimary,
      'content': [
        '• Standard double-elimination bracket format applied to all weight classes.',
        '• Matches are best-of-3 pins for Finals; single pin for preliminary qualifiers.',
        '• Competitors must line up wrists in center position with thumb knuckle visible.',
        '• Ready-Go signal by referee must be met without pre-pressure or false starts.',
        '• Strap match enforced automatically if competitors slip out without a foul.',
      ],
    },
    {
      'title': '3. Equipment Specifications',
      'icon': Icons.straighten_rounded,
      'badge': 'PRO SPEC',
      'accentColor': const Color(0xFF38BDF8),
      'content': [
        '• Official Competition Tables: 28-inch pin lines, 7x7 inch elbow pads.',
        '• Touch pad height 4 inches above table level; standard 1-inch diameter hand pegs.',
        '• Official competition wrist straps provided by referee at table.',
        '• Magnesium carbonate liquid chalk provided at athlete prep stations.',
      ],
    },
    {
      'title': '4. Scoring System',
      'icon': Icons.scoreboard_rounded,
      'badge': 'PIN LINE VALIDATION',
      'accentColor': AppTheme.emerald,
      'content': [
        '• A pin occurs when any part of competitor\'s wrist or fingers breaks the pin pad plane.',
        '• Referee call is final; instant video replay panel available for contested finals.',
        '• Slipping under tension results in immediate strap application without foul.',
        '• Two warnings equal one official foul; two fouls equal loss of match.',
      ],
    },
    {
      'title': '5. Fouls & Penalties',
      'icon': Icons.warning_amber_rounded,
      'badge': 'PENALTY CODES',
      'accentColor': AppTheme.crimson,
      'content': [
        '• Elbow Foul: Lifting elbow completely off pad during match progression.',
        '• Intentional Slip: Deliberately breaking grip when in losing position.',
        '• Early Start: Moving before referee utters "GO" in Ready-Go command.',
        '• Dangerous Position: Turning head away from arm or dipping shoulder below table level.',
      ],
    },
    {
      'title': '6. Dispute Resolution',
      'icon': Icons.policy_rounded,
      'badge': 'APPEALS COMMITTEE',
      'accentColor': AppTheme.goldPrimary,
      'content': [
        '• Formal protest must be lodged within 15 minutes of match conclusion.',
        '• Protest Fee: PKR 5,000 refundable if appeal is upheld by jury panel.',
        '• Jury consists of Head Referee, Technical Delegate, and Neutral Official.',
      ],
    },
    {
      'title': '7. Code of Conduct & Anti-Doping',
      'icon': Icons.health_and_safety_rounded,
      'badge': 'WADA COMPLIANT',
      'accentColor': AppTheme.cyanLight,
      'content': [
        '• Respect for referees, table marshals, and opposing competitors is mandatory.',
        '• Unsportsmanlike conduct or aggressive verbal abuse leads to instant disqualification.',
        '• Uniform Code: Official team jersey or plain compression wear; athletic shoes mandatory.',
        '• Strict compliance with WADA Prohibited List for competitive armwrestling.',
        '• Random urine sample testing conducted on podium medalists post-event.',
        '• Refusal to submit to testing leads to automatic 2-year competition suspension.',
      ],
    },
  ];

  String? _resolveRulebookPdfUrl() {
    final raw = (widget.tournament['rulebookPdfUrl'] ??
            widget.tournament['rulebookUrl'] ??
            widget.tournament['pdfUrl'])
        ?.toString()
        .trim();
    if (raw == null || raw.isEmpty) return null;
    final lower = raw.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      return raw;
    }
    return null;
  }

  bool get _allExpanded =>
      _expandedState.values.isNotEmpty && _expandedState.values.every((v) => v);

  void _toggleExpandAll() {
    final target = !_allExpanded;
    setState(() {
      for (int i = 0; i < _ruleSections.length; i++) {
        _expandedState[i] = target;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final animDuration = ReducedMotion.duration(
      context,
      const Duration(milliseconds: 220),
    );
    final rulebookUrl = _resolveRulebookPdfUrl();
    final hasRulebookUrl = rulebookUrl != null;

    return ForgedSurfaceCard(
      dense: true,
      padding: const EdgeInsets.all(16.0),
      borderRadius: 20,
      borderColor: tokens.primaryAccent.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Title
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: tokens.primaryAccent.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: tokens.primaryAccent.withValues(alpha: 0.45),
                  ),
                ),
                child: Icon(
                  Icons.menu_book_rounded,
                  color: tokens.primaryAccent,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'OFFICIAL RULEBOOK & GOVERNANCE',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        color: tokens.textPure,
                        letterSpacing: 0.6,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '7 Interactive Regulations & Standards',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontBody,
                        fontSize: 11,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: tokens.primaryAccent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: tokens.primaryAccent.withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  '2026 RULES',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    color: tokens.primaryAccent,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // Accordion Cards List
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _ruleSections.length,
            separatorBuilder: (context, index) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final section = _ruleSections[index];
              final bool isExpanded = _expandedState[index] ?? false;
              final Color accent = section['accentColor'] as Color;

              return Container(
                decoration: BoxDecoration(
                  color: tokens.recessedSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isExpanded ? accent : tokens.cardBorder,
                    width: isExpanded ? 1.2 : 1.0,
                  ),
                ),
                child: Column(
                  children: [
                    InkWell(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _expandedState[index] = !isExpanded;
                        });
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              section['icon'] as IconData,
                              size: 18,
                              color: accent,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                section['title'] as String,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.textPure,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: accent.withValues(alpha: 0.4),
                                ),
                              ),
                              child: Text(
                                section['badge'] as String,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 8,
                                  fontWeight: FontWeight.w800,
                                  color: accent,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            AnimatedRotation(
                              turns: isExpanded ? 0.5 : 0.0,
                              duration: animDuration,
                              child: Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: tokens.textSecondary,
                                size: 20,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    AnimatedCrossFade(
                      firstChild: const SizedBox(width: double.infinity),
                      secondChild: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Divider(color: tokens.cardBorder, height: 1),
                            const SizedBox(height: 8),
                            ...(section['content'] as List<String>).map(
                              (line) => Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Text(
                                  line,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontBody,
                                    fontSize: 12,
                                    color: tokens.textSecondary,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      crossFadeState: isExpanded
                          ? CrossFadeState.showSecond
                          : CrossFadeState.showFirst,
                      duration: animDuration,
                    ),
                  ],
                ),
              );
            },
          ),

          const SizedBox(height: 16),

          // Truthful Action: copy verified Rulebook URL if provided, else toggle expand/collapse all
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: ValueKey<String>(
                hasRulebookUrl
                    ? 'rulebook_copy_url_btn'
                    : 'rulebook_expand_all_btn',
              ),
              onPressed: hasRulebookUrl
                  ? () async {
                      HapticFeedback.selectionClick();
                      await Clipboard.setData(ClipboardData(text: rulebookUrl));
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        CrystalSnackBar(
                          content: Text(
                            'Official rulebook link copied to clipboard.',
                          ),
                          backgroundColor: tokens.semanticEmerald,
                        ),
                      );
                    }
                  : () {
                      HapticFeedback.selectionClick();
                      _toggleExpandAll();
                    },
              style: OutlinedButton.styleFrom(
                foregroundColor: tokens.primaryAccentLight,
                backgroundColor: tokens.primaryAccent.withValues(alpha: 0.12),
                side: BorderSide(
                  color: tokens.primaryAccent.withValues(alpha: 0.5),
                ),
                minimumSize: const Size(double.infinity, 46),
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 14,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: Icon(
                hasRulebookUrl
                    ? Icons.link_rounded
                    : (_allExpanded
                        ? Icons.unfold_less_rounded
                        : Icons.unfold_more_rounded),
                size: 18,
                color: tokens.primaryAccentLight,
              ),
              label: Text(
                hasRulebookUrl
                    ? 'COPY OFFICIAL RULEBOOK PDF LINK'
                    : (_allExpanded
                        ? 'COLLAPSE ALL SECTIONS'
                        : 'EXPAND ALL 7 SECTIONS'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: tokens.textPure,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
