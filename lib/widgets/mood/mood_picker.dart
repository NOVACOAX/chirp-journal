import 'package:chirp_journal/services/moods.dart';
import 'package:chirp_journal/widgets/mood/mood_face.dart';
import 'package:flutter/material.dart';

/// Every feeling in spec order. Aliased because [MoodPicker.feelings] is the
/// picked ids.
const List<Feeling> _allFeelings = feelings;

/// Five Nib faces (awful to great, left to right) and the feeling chips.
///
/// Stateless: the caller holds the values and passes them back in. Tapping
/// the picked face clears it. With [multiScore] (search filters) the faces
/// toggle a set of [scores] through [onScores] and [onScore] isn't used.
class MoodPicker extends StatelessWidget {
  const MoodPicker({
    super.key,
    required this.score,
    required this.feelings,
    required this.onScore,
    required this.onFeelings,
    this.multiScore = false,
    this.scores = const {},
    this.onScores,
    this.surface,
  });

  final int? score;

  /// Picked feeling ids.
  final List<String> feelings;
  final ValueChanged<int?> onScore;

  /// Gets the new list of ids, in spec order.
  final ValueChanged<List<String>> onFeelings;
  final bool multiScore;
  final Set<int> scores;
  final ValueChanged<Set<int>>? onScores;

  /// What the picker sits on, for the tints. Defaults to `colorScheme.surface`.
  final Color? surface;

  static const double _faceSize = 44;

  bool _isPicked(int value) =>
      multiScore ? scores.contains(value) : score == value;

  void _tapFace(int value) {
    if (multiScore) {
      final next = {...scores};
      if (!next.remove(value)) next.add(value);
      onScores?.call(next);
    } else {
      onScore(score == value ? null : value);
    }
  }

  void _toggleFeeling(String id, bool selected) {
    final picked = {...feelings};
    selected ? picked.add(id) : picked.remove(id);
    onFeelings([
      for (final f in _allFeelings)
        if (picked.contains(f.id)) f.id,
      // * Ids this build doesn't know stay, at the end.
      for (final id in feelings)
        if (feelingById(id) == null) id,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = surface ?? theme.colorScheme.surface;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            // * moodScores runs 5 down to 1; the row reads 1 to 5.
            for (final s in moodScores.reversed)
              Expanded(child: _face(context, s, base)),
          ],
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text('Feelings', style: theme.textTheme.titleSmall),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [for (final f in _allFeelings) _chip(context, f, base)],
        ),
      ],
    );
  }

  Widget _face(BuildContext context, MoodScore s, Color base) {
    final theme = Theme.of(context);
    final picked = _isPicked(s.value);
    return Semantics(
      button: true,
      selected: picked,
      label: s.word,
      excludeSemantics: true,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => _tapFace(s.value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedScale(
                scale: picked ? 1.2 : 1,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutBack,
                child: MoodFace(
                  score: s.value,
                  size: _faceSize,
                  selected: picked,
                  animate: picked,
                  surface: base,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                s.word,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: picked ? FontWeight.w700 : null,
                  color: picked
                      ? theme.colorScheme.onSurface
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(BuildContext context, Feeling f, Color base) {
    final theme = Theme.of(context);
    final color = moodScore(f.score)!.color(theme.brightness);
    final picked = feelings.contains(f.id);
    return FilterChip(
      label: Text(f.label),
      selected: picked,
      showCheckmark: false,
      onSelected: (value) => _toggleFeeling(f.id, value),
      selectedColor: moodTint(color, base),
      labelStyle: theme.textTheme.labelLarge?.copyWith(
        color: theme.colorScheme.onSurface,
      ),
      side: picked
          ? BorderSide(color: color)
          : BorderSide(color: theme.colorScheme.outlineVariant),
    );
  }
}
