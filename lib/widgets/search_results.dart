import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:chirp_journal/widgets/nib/nib_empty_state.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/smart_search.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/mood/mood_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

/// Filter chips plus full-text results for [query]. Rebuilds when the
/// filters or the search index change.
class SearchResultsView extends StatelessWidget {
  const SearchResultsView({
    super.key,
    required this.query,
    required this.filters,
    required this.onOpen,
    this.maxResults = 200,
  });

  final String query;
  final Rx<SearchFilters> filters;
  final ValueChanged<String> onOpen;

  /// The list isn't lazy (it sits inside the search view's own list), so
  /// very broad searches are capped.
  final int maxResults;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final current = filters.value;
      final hits = searchDocuments(searchIndex, query, current);
      final showResults = query.trim().isNotEmpty || !current.isEmpty;
      // * Smart hits can't honour filters, so they join plain searches only.
      final smart = query.trim().isNotEmpty && current.isEmpty;
      final aiOn = AiSettings.enabled;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SearchFilterBar(filters: filters),
          if (showResults && hits.isEmpty && !smart)
            const NibEmptyState(
              motion: NibExpression.curious,
              title: 'No results found',
              size: 96,
            ),
          for (final hit in hits.take(maxResults))
            SearchHitTile(
              hit: hit,
              reason: aiOn ? 'Words' : null,
              onTap: () => onOpen(hit.document.id),
            ),
          if (smart)
            SmartSearchResults(
              query: query,
              wordHitIds: {for (final h in hits) h.document.id},
              noWordHits: hits.isEmpty,
              onOpen: onOpen,
            ),
          if (hits.length > maxResults)
            ListTile(
              title: Text(
                'Showing $maxResults of ${hits.length}. '
                'Add words or filters to narrow it down.',
              ),
            ),
        ],
      );
    });
  }
}

class SearchFilterBar extends StatelessWidget {
  const SearchFilterBar({super.key, required this.filters});

  final Rx<SearchFilters> filters;

  @override
  Widget build(BuildContext context) {
    final f = filters.value;
    final dateFormat = DateFormat.MMMd();
    final hasRange = f.from != null || f.to != null;
    final moodCount = f.moods.length + f.feelings.length;

    Widget toggle(
      String label,
      IconData icon,
      bool selected,
      SearchFilters Function(bool) update,
    ) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        avatar: Icon(icon, size: 18),
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (value) => filters.value = update(value),
      ),
    );

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InputChip(
              avatar: const Icon(Icons.date_range, size: 18),
              label: Text(
                hasRange
                    ? '${f.from != null ? dateFormat.format(f.from!) : '…'}'
                          ' – ${f.to != null ? dateFormat.format(f.to!) : '…'}'
                    : 'Dates',
              ),
              selected: hasRange,
              showCheckmark: false,
              onPressed: () => _pickRange(context),
              onDeleted: hasRange
                  ? () => filters.value = f.copyWith(
                      from: () => null,
                      to: () => null,
                    )
                  : null,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InputChip(
              avatar: const Icon(Icons.mood, size: 18),
              label: Text(moodCount > 0 ? 'Mood · $moodCount' : 'Mood'),
              selected: moodCount > 0,
              showCheckmark: false,
              onPressed: () => _pickMood(context),
              onDeleted: moodCount > 0
                  ? () => filters.value = f.copyWith(
                      moods: const {},
                      feelings: const {},
                    )
                  : null,
            ),
          ),
          toggle(
            'Rant',
            Icons.local_fire_department_outlined,
            f.kinds.contains('rant'),
            (v) => f.copyWith(kinds: _withKind(f.kinds, 'rant', v)),
          ),
          toggle(
            'Tea',
            Icons.emoji_food_beverage_outlined,
            f.kinds.contains('tea'),
            (v) => f.copyWith(kinds: _withKind(f.kinds, 'tea', v)),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InputChip(
              avatar: const Icon(Icons.people_outline, size: 18),
              label: Text(
                f.people.isNotEmpty ? 'People · ${f.people.length}' : 'People',
              ),
              selected: f.people.isNotEmpty,
              showCheckmark: false,
              onPressed: () => _pickPeople(context),
              onDeleted: f.people.isNotEmpty
                  ? () => filters.value = f.copyWith(people: const {})
                  : null,
            ),
          ),
          toggle(
            'Photo',
            Icons.photo,
            f.hasPhoto,
            (v) => f.copyWith(hasPhoto: v),
          ),
          toggle(
            'Video',
            Icons.videocam,
            f.hasVideo,
            (v) => f.copyWith(hasVideo: v),
          ),
          toggle(
            'Audio',
            Icons.mic,
            f.hasAudio,
            (v) => f.copyWith(hasAudio: v),
          ),
          toggle(
            'Favorite',
            Icons.favorite,
            f.favorite,
            (v) => f.copyWith(favorite: v),
          ),
          toggle(
            'Pinned',
            Icons.push_pin,
            f.pinned,
            (v) => f.copyWith(pinned: v),
          ),
          // * Locked vault entries aren't searchable, so no chip then,
          // * unless it is still on and needs turning off.
          if (VaultService.instance.isUnlocked || f.vaultOnly)
            toggle(
              'Vault',
              Icons.lock_outline,
              f.vaultOnly,
              (v) => f.copyWith(vaultOnly: v),
            ),
        ],
      ),
    );
  }

  static Set<String> _withKind(Set<String> kinds, String kind, bool on) => {
    for (final k in kinds)
      if (k != kind) k,
    if (on) kind,
  };

  Future<void> _pickPeople(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Obx(() {
          final f = filters.value;
          // * Chosen names first, so a chip keeps the spelling picked.
          final known = peopleChoices([
            ...f.people,
            for (final doc in searchIndex) ...doc.source.people,
          ]);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Filter by person',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: f.people.isEmpty
                        ? null
                        : () => filters.value = f.copyWith(people: const {}),
                    child: const Text('Clear'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (known.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('No names yet.'),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final name in known)
                      FilterChip(
                        label: Text(name),
                        selected: hasPerson(f.people, name),
                        onSelected: (on) => filters.value = f.copyWith(
                          people: {
                            for (final p in f.people)
                              if (!hasPerson([name], p)) p,
                            if (on) name,
                          },
                        ),
                      ),
                  ],
                ),
            ],
          );
        }),
      ),
    ),
  );

  Future<void> _pickMood(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Obx(() {
          final f = filters.value;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Filter by mood',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: f.moods.isEmpty && f.feelings.isEmpty
                        ? null
                        : () => filters.value = f.copyWith(
                            moods: const {},
                            feelings: const {},
                          ),
                    child: const Text('Clear'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              MoodPicker(
                multiScore: true,
                score: null,
                scores: f.moods,
                feelings: [...f.feelings],
                onScore: (_) {},
                onScores: (value) =>
                    filters.value = filters.value.copyWith(moods: value),
                onFeelings: (value) => filters.value = filters.value.copyWith(
                  feelings: value.toSet(),
                ),
              ),
            ],
          );
        }),
      ),
    ),
  );

  Future<void> _pickRange(BuildContext context) async {
    final f = filters.value;
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1970),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: f.from != null && f.to != null
          ? DateTimeRange(start: f.from!, end: f.to!)
          : null,
    );
    if (range == null) return;
    filters.value = f.copyWith(from: () => range.start, to: () => range.end);
  }
}

class SearchHitTile extends StatelessWidget {
  const SearchHitTile({
    super.key,
    required this.hit,
    required this.onTap,
    this.reason,
  });

  final SearchHit hit;
  final VoidCallback onTap;

  /// Why it matched ("Words", "Similar meaning", "Photo: beach"), when
  /// smart search is on.
  final String? reason;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final source = hit.document.source;
    final details = [
      if (source.timestamp != null)
        DateFormat.yMMMEd().format(source.timestamp!),
      if (hit.matchedAddress && source.address != null) source.address!,
      for (final label in hit.matchedLabels) '#$label',
      ?reason,
    ].join(' · ');

    return ListTile(
      onTap: onTap,
      leading: Icon(
        source.hasVideo
            ? Icons.videocam_outlined
            : source.hasPhoto
            ? Icons.photo_outlined
            : source.hasAudio
            ? Icons.mic_none
            : Icons.notes,
      ),
      title: Text(details, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: hit.snippet.trim().isEmpty
          ? null
          : HighlightedText(
              text: hit.snippet,
              highlights: hit.highlights,
              style: theme.textTheme.bodyMedium,
              highlightStyle: TextStyle(
                backgroundColor: theme.colorScheme.primaryContainer,
                color: theme.colorScheme.onPrimaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
    );
  }
}

/// [text] with the [highlights] ranges drawn in [highlightStyle].
class HighlightedText extends StatelessWidget {
  const HighlightedText({
    super.key,
    required this.text,
    required this.highlights,
    this.style,
    this.highlightStyle,
    this.maxLines = 3,
  });

  final String text;
  final List<(int, int)> highlights;
  final TextStyle? style;
  final TextStyle? highlightStyle;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final spans = <TextSpan>[];
    var position = 0;
    for (final (start, end) in highlights) {
      if (start < position || end > text.length) continue;
      if (start > position) {
        spans.add(TextSpan(text: text.substring(position, start)));
      }
      spans.add(
        TextSpan(text: text.substring(start, end), style: highlightStyle),
      );
      position = end;
    }
    if (position < text.length) {
      spans.add(TextSpan(text: text.substring(position)));
    }
    return Text.rich(
      TextSpan(style: style, children: spans),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}
