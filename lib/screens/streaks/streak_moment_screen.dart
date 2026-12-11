import 'dart:async';

import 'package:chirp_journal/screens/streaks/badge_grid.dart';
import 'package:chirp_journal/services/app_actions.dart';
import 'package:chirp_journal/services/badges.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/services/streak_moments.dart';
import 'package:chirp_journal/services/streak_service.dart';
import 'package:chirp_journal/widgets/badges/badge_art.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// One full-screen streak moment: Nib, a title, one line and a button or
/// two. Pops with `true` when a button opened an editor, so the moments
/// after it wait.
class StreakMomentScreen extends StatelessWidget {
  const StreakMomentScreen({super.key, required this.moment});

  final StreakMoment moment;

  String get _dayName {
    final day = moment.day;
    return day == null ? 'that day' : _weekdays[day.weekday - 1];
  }

  /// Every missed day to fill, as "Monday" or "Monday and Tuesday".
  String get _missedDays {
    final days = moment.days;
    if (days.length < 2) return _dayName;
    final names = [for (final d in days) _weekdays[d.weekday - 1]];
    return '${names.sublist(0, names.length - 1).join(', ')} '
        'and ${names.last}';
  }

  /// How many freezes the moment is about.
  int get _freezes => moment.days.length < 2 ? 1 : moment.days.length;

  Widget _nib(double size) => switch (moment.kind) {
    MomentKind.freezeUsed => NibMascot.expression(
      NibExpression.proud,
      size: size,
    ),
    MomentKind.repairOffer => NibMascot.expression(
      NibExpression.sad,
      size: size,
    ),
    MomentKind.restored || MomentKind.milestone => NibMascot(
      animation: NibAnimation.celebrate,
      size: size,
    ),
    MomentKind.aboutToEnd => NibMascot.expression(
      NibExpression.sleepy,
      size: size,
    ),
    MomentKind.badges => NibMascot.expression(
      NibExpression.starstruck,
      size: size,
    ),
  };

  String get _title => switch (moment.kind) {
    MomentKind.freezeUsed => 'Your streak is safe',
    MomentKind.repairOffer => 'Your streak paused',
    MomentKind.restored => 'You picked it back up',
    MomentKind.aboutToEnd => 'Nib saved you a seat',
    MomentKind.milestone => '${moment.count} days in a row',
    MomentKind.badges =>
      moment.badgeIds.length == 1
          ? 'Nib found something shiny'
          : 'Nib found some shiny things',
  };

  String get _line => switch (moment.kind) {
    MomentKind.freezeUsed =>
      '${_freezes == 1 ? 'A freeze' : '$_freezes freezes'} kept your '
          '${moment.count}-day streak safe.',
    MomentKind.repairOffer =>
      'Your ${moment.count}-day streak paused on $_dayName. '
          'Write about $_missedDays to pick it back up.',
    MomentKind.restored => 'Your streak is back: ${moment.count} days.',
    MomentKind.aboutToEnd =>
      'Write today to keep your ${moment.count}-day streak.'
          '${moment.freezes > 0 ? " A freeze will cover today if you don't." : ''}',
    MomentKind.milestone => 'Nib is doing a little dance for you.',
    MomentKind.badges =>
      moment.badgeIds.length == 1
          ? 'A new badge for your nest.'
          : 'New badges for your nest.',
  };

  DateTime get _today => StreakService.instance.clock();

  /// Closes this screen and starts an entry dated [day].
  void _write(BuildContext context, DateTime day) {
    Navigator.of(context).pop(true);
    unawaited(AppActions.newEntryOn(day));
  }

  List<Widget> _buttons(BuildContext context) {
    void close() => Navigator.of(context).pop(false);
    return switch (moment.kind) {
      MomentKind.freezeUsed => [
        FilledButton(onPressed: close, child: const Text('Nice')),
      ],
      MomentKind.repairOffer => [
        FilledButton(
          onPressed: () => _write(context, moment.day ?? _today),
          child: Text('Write about $_dayName'),
        ),
        TextButton(onPressed: close, child: const Text('Not now')),
      ],
      MomentKind.restored || MomentKind.milestone => [
        FilledButton(onPressed: close, child: const Text('Keep going')),
      ],
      MomentKind.aboutToEnd => [
        FilledButton(
          onPressed: () => _write(context, _today),
          child: const Text('Write now'),
        ),
        TextButton(onPressed: close, child: const Text('Later')),
      ],
      MomentKind.badges => [
        FilledButton(
          onPressed: () {
            close();
            Get.toNamed(RouteClass.streaks);
          },
          child: const Text('See badges'),
        ),
        TextButton(onPressed: close, child: const Text('Close')),
      ],
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badges = moment.kind == MomentKind.badges;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight - 32,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(child: _nib(badges ? 120 : 180)),
                      const SizedBox(height: 24),
                      Semantics(
                        header: true,
                        child: Text(
                          _title,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineSmall,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _line,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (badges) ...[
                        const SizedBox(height: 24),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 16,
                          runSpacing: 16,
                          children: [
                            for (final (i, id) in moment.badgeIds.indexed)
                              _NewBadge(id: id, phase: i),
                          ],
                        ),
                      ],
                      const SizedBox(height: 32),
                      for (final button in _buttons(context))
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: button,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A badge just earned: its art, name and what it's for.
class _NewBadge extends StatelessWidget {
  const _NewBadge({required this.id, required this.phase});

  final String id;
  final int phase;

  @override
  Widget build(BuildContext context) {
    final badge = parseBadgeId(id);
    if (badge == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return SizedBox(
      width: 180,
      child: Column(
        children: [
          BadgeArt(
            kind: badge.kind,
            tier: badge.tier,
            size: 160,
            // * Out of step, so several never glint together.
            phase: Duration(milliseconds: 700 * phase),
          ),
          const SizedBox(height: 8),
          Text(
            '${tierName(badge.tier)} ${badgeTitle(badge.kind)}',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          Text(
            badgeDescription(badge.kind, badge.tier),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
