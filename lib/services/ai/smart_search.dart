import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:chirp_journal/widgets/nib/nib_empty_state.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/ai/ai_downloads.dart';
import 'package:chirp_journal/services/ai/ai_index.dart';
import 'package:chirp_journal/services/ai/ai_models.dart';
import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/server_ai.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/ai/ai_opt_in_sheet.dart';
import 'package:chirp_journal/widgets/search_results.dart';
import 'package:flutter/material.dart';

enum MatchReason { words, meaning, photo, place }

/// An entry smart search found, with why.
class SmartHit {
  const SmartHit({
    required this.entryId,
    required this.score,
    required this.reason,
    this.detail = '',
  });

  final String entryId;
  final double score;
  final MatchReason reason;

  /// The objects in the photo, or the place's name.
  final String detail;
}

String reasonText(SmartHit hit) => switch (hit.reason) {
  MatchReason.words => 'Words',
  MatchReason.meaning => 'Similar meaning',
  MatchReason.photo => 'Photo: ${hit.detail}',
  MatchReason.place => 'Place: ${hit.detail}',
};

/// Cosine similarity cut-off. multilingual-e5-small's scores bunch high:
/// related texts scored about 0.84, unrelated ones about 0.76 on the
/// spike (Task 1), so 0.78 sits between them.
const smartSearchMinScore = 0.78;

final _placeVectors = <String, Float32List>{};

@visibleForTesting
void clearPlaceVectors() => _placeVectors.clear();

double _cosine(Float32List a, Float32List b) {
  final n = min(a.length, b.length);
  var dot = 0.0, na = 0.0, nb = 0.0;
  for (var i = 0; i < n; i++) {
    dot += a[i] * b[i];
    na += a[i] * a[i];
    nb += b[i] * b[i];
  }
  return na == 0 || nb == 0 ? 0 : dot / sqrt(na * nb);
}

/// Whether search by meaning can run: AI on, and the embedding model here or
/// on the writer's server.
Future<bool> smartSearchReady() async =>
    AiSettings.enabled &&
    (ServerAi.instance.allowed(ServerAiUse.search) ||
        await AiDownloads.instance.downloader.isReady(aiModel('embed')));

/// Entries that match [query] by meaning, by what's in their photos, or
/// by their place, best first, one per entry with its best reason. Leaves
/// out [wordHitIds] (shown first by word search) and anything not in
/// [visibleIds].
Future<List<SmartHit>> smartSearch(
  String query, {
  required Set<String> wordHitIds,
  required Set<String> visibleIds,
  double minScore = smartSearchMinScore,
  AiService? ai,
  AiIndex? index,
  List<JournalModel> Function()? entries,
}) async {
  final q = query.trim();
  ai ??= AiService.instance;
  index ??= AiIndex.instance;
  if (q.isEmpty || !ai.enabled || !index.isOpen) return const [];
  final qv = await ai.embed('query: $q');
  if (qv == null) return const [];

  final best = <String, SmartHit>{};
  void offer(String id, double score, MatchReason reason, String detail) {
    if (score < minScore ||
        wordHitIds.contains(id) ||
        !visibleIds.contains(id)) {
      return;
    }
    final had = best[id];
    if (had == null || score > had.score) {
      best[id] = SmartHit(
        entryId: id,
        score: score,
        reason: reason,
        detail: detail,
      );
    }
  }

  for (final e in index.entries) {
    var score = 0.0;
    for (final c in e.chunks) {
      score = max(score, _cosine(qv, c));
    }
    offer(e.entryId, score, MatchReason.meaning, '');
  }

  final media = {for (final m in index.media) m.fileName: m};
  final list = (entries ?? () => journalEntriesList)().where(
    (e) => visibleIds.contains(e.id) && !wordHitIds.contains(e.id),
  );
  var newPlaces = 0;
  for (final e in list) {
    for (final name in [...?e.images, ...?e.videos]) {
      final m = media[name];
      if (m == null) continue;
      final detail = m.objects.isEmpty
          ? m.caption
          : m.objects.take(3).join(', ');
      offer(e.id!, _cosine(qv, m.vector), MatchReason.photo, detail);
    }
    final place = e.address?.trim() ?? '';
    if (place.isEmpty) continue;
    var pv = _placeVectors[place];
    // * Embedding a place takes ~20 ms; new ones are capped per search.
    if (pv == null && newPlaces < 50) {
      newPlaces++;
      pv = await ai.embed('passage: $place', private: e.isPrivate);
      if (pv != null) _placeVectors[place] = pv;
    }
    if (pv != null) offer(e.id!, _cosine(qv, pv), MatchReason.place, place);
  }
  return best.values.toList()..sort((a, b) => b.score.compareTo(a.score));
}

/// The smart results under the word results: searches a moment after
/// typing stops. When search by meaning isn't set up, a "Search by
/// meaning" chip opens the opt-in.
class SmartSearchResults extends StatefulWidget {
  const SmartSearchResults({
    super.key,
    required this.query,
    required this.wordHitIds,
    required this.onOpen,
    this.noWordHits = false,
    this.ready = smartSearchReady,
  });

  final String query;
  final Set<String> wordHitIds;
  final ValueChanged<String> onOpen;

  /// Word search found nothing: say "No results found" if this doesn't.
  final bool noWordHits;
  final Future<bool> Function() ready;

  @override
  State<SmartSearchResults> createState() => _SmartSearchResultsState();
}

class _SmartSearchResultsState extends State<SmartSearchResults> {
  bool? _ready;
  bool _searching = false;
  List<SmartHit> _hits = const [];
  Timer? _debounce;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void didUpdateWidget(SmartSearchResults old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query ||
        old.wordHitIds.length != widget.wordHitIds.length) {
      _schedule();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    final ready = await widget.ready();
    if (!mounted) return;
    setState(() => _ready = ready);
    if (ready) _schedule();
  }

  void _schedule() {
    _debounce?.cancel();
    if (_ready != true) return;
    final generation = ++_generation;
    setState(() => _searching = widget.query.trim().isNotEmpty);
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final hits = await smartSearch(
        widget.query,
        wordHitIds: widget.wordHitIds,
        visibleIds: {for (final e in journalEntriesList) ?e.id},
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _hits = hits;
        _searching = false;
      });
    });
  }

  Future<void> _optIn() async {
    if (await ensureAi(context, AiTier.light)) await _check();
  }

  @override
  Widget build(BuildContext context) {
    const noResults = NibEmptyState(
      motion: NibExpression.curious,
      title: 'No results found',
      size: 96,
    );
    if (_ready == false) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.noWordHits) noResults,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: ActionChip(
                avatar: const Icon(Icons.auto_awesome_outlined, size: 18),
                label: const Text('Search by meaning'),
                onPressed: _optIn,
              ),
            ),
          ),
        ],
      );
    }
    if (_ready == null || _searching) {
      return widget.noWordHits
          ? const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            )
          : const SizedBox.shrink();
    }
    final docs = {for (final d in searchIndex) d.source.id: d};
    final tiles = [
      for (final hit in _hits)
        if (docs[hit.entryId] case final doc?)
          SearchHitTile(
            hit: SearchHit(
              document: doc,
              snippet: doc.text.length > 140
                  ? doc.text.substring(0, 140)
                  : doc.text,
              highlights: const [],
              matchedLabels: const [],
              matchedAddress: false,
            ),
            reason: reasonText(hit),
            onTap: () => widget.onOpen(hit.entryId),
          ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [if (tiles.isEmpty && widget.noWordHits) noResults, ...tiles],
    );
  }
}
