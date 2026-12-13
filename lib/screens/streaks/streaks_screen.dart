import 'package:chirp_journal/screens/streaks/badge_grid.dart';
import 'package:chirp_journal/screens/streaks/streak_calendar.dart';
import 'package:chirp_journal/services/badges.dart';
import 'package:chirp_journal/services/streak_service.dart';
import 'package:chirp_journal/services/streaks.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Key of the big streak number.
const streakCountKey = ValueKey('streak-count');

/// The streak screen: current and longest streak, freezes held, this week,
/// a month calendar and the badges. Reads [StreakService]'s state and earned
/// badges as they change. Opening it works the streak out again, so a day
/// that ended while the app stayed open is counted.
class StreaksScreen extends StatefulWidget {
  const StreaksScreen({super.key});

  @override
  State<StreaksScreen> createState() => _StreaksScreenState();
}

class _StreaksScreenState extends State<StreaksScreen> {
  @override
  void initState() {
    super.initState();
    // * After the first frame: the new state rebuilds every widget that shows
    // * the streak (the drawer line too), which can't happen mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final service = StreakService.instance;
      // * With no account open there is nothing to work out from.
      if (mounted && service.uid != null) service.recompute();
    });
  }

  @override
  Widget build(BuildContext context) {
    final service = StreakService.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('Streak')),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Obx(() {
                final state = service.state.value;
                final today = DateUtils.dateOnly(service.clock());
                final counts = badgeCounts(allJournalEntries, state);
                final earned = Map<String, int>.of(service.earned);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (state.days.isEmpty)
                      const _Empty()
                    else ...[
                      _Header(state: state),
                      const SizedBox(height: 32),
                      StreakWeek(state: state, today: today),
                      const SizedBox(height: 32),
                      StreakMonthCalendar(state: state, today: today),
                    ],
                    const _Heading('Badges'),
                    BadgeGrid(counts: counts, earned: earned),
                  ],
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}

/// The flame and current streak, the longest, and freezes held.
class _Header extends StatelessWidget {
  const _Header({required this.state});

  final StreakState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final going = state.current > 0;
    final longest = state.longest;
    final freezes = state.freezes;
    final freezeText = switch (freezes) {
      0 => 'No freezes yet.',
      1 => '1 freeze.',
      _ => '$freezes freezes.',
    };
    return Column(
      children: [
        const SizedBox(height: 8),
        Semantics(
          label: '${state.current} day streak',
          excludeSemantics: true,
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    going
                        ? Icons.local_fire_department
                        : Icons.local_fire_department_outlined,
                    size: 48,
                    color: going ? _flame(theme.brightness) : scheme.outline,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${state.current}',
                    key: streakCountKey,
                    style: theme.textTheme.displayMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ],
              ),
              Text('day streak', style: theme.textTheme.titleMedium),
            ],
          ),
        ),
        if (!going) ...[
          const SizedBox(height: 4),
          Text(
            'Write today to start a new streak.',
            textAlign: TextAlign.center,
            style: muted,
          ),
        ],
        const SizedBox(height: 12),
        Text(
          'Longest: $longest ${longest == 1 ? 'day' : 'days'}',
          style: theme.textTheme.bodyLarge,
        ),
        const SizedBox(height: 12),
        Semantics(
          container: true,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < freezes; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: ExcludeSemantics(
                    child: Icon(
                      Icons.ac_unit,
                      size: 20,
                      color: freezeColor(theme.brightness),
                    ),
                  ),
                ),
              if (freezes > 0) const SizedBox(width: 4),
              Flexible(
                child: Text(
                  '$freezeText You earn one every 7 days in a row.',
                  style: muted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

Color _flame(Brightness brightness) => brightness == Brightness.dark
    ? const Color(0xFFF59A5B)
    : const Color(0xFFD9601A);

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 32, bottom: 12),
      child: Semantics(
        header: true,
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      ),
    );
  }
}

/// Nothing written yet.
class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 32, bottom: 8),
      child: Column(
        children: [
          const NibMascot(animation: NibAnimation.idle, size: 140),
          const SizedBox(height: 16),
          Text(
            'Write today to start a streak.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
