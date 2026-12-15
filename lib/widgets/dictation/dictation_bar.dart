import 'dart:async';

import 'package:chirp_journal/services/external_activity.dart';
import 'package:chirp_journal/services/dictation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:permission_handler/permission_handler.dart';

/// One editor's dictation: listens, types finished phrases at the cursor,
/// and stops on tap, after 5 s of silence, or when the editor closes.
class DictationSession extends ChangeNotifier {
  DictationSession({
    Dictation? dictation,
    required this.controller,
    Future<bool> Function()? micAllowed,
    String Function()? phoneLocale,
  }) : _dictation = dictation,
       _micAllowed = micAllowed ?? _askForMic,
       _phoneLocale = phoneLocale ?? phoneLanguage;

  static const silence = Duration(seconds: 5);

  final Dictation? _dictation;
  final QuillController controller;
  final Future<bool> Function() _micAllowed;
  final String Function() _phoneLocale;

  Dictation get _d => _dictation ?? dictation;

  bool _listening = false;
  bool _busy = false;
  bool _stopping = false;
  bool _disposed = false;
  String _partial = '';
  Timer? _silence;
  final _subs = <StreamSubscription<Object?>>[];

  bool get listening => _listening;

  /// The words heard so far in the phrase being said.
  String get partial => _partial;

  /// The chosen language, else the phone's.
  String get locale => DictationSettings.locale ?? _phoneLocale();

  /// The mic button: starts listening, or stops.
  Future<void> toggle(BuildContext context) async {
    if (_listening) return stop();
    if (_busy) return;
    _busy = true;
    try {
      final lang = locale;
      var why = await _d.check(lang);
      if (why == null && !await _micAllowed()) {
        why = DictationUnavailable.noPermission;
      }
      if (why != null) {
        if (context.mounted) await _explain(context, why, lang);
        return;
      }
      if (_disposed) return;
      _subs
        ..add(_d.partial.listen(_onPartial))
        ..add(_d.finals.listen(_onFinal))
        ..add(_d.ended.listen((_) => _finish()));
      _listening = true;
      _restartSilence();
      notifyListeners();
      await _d.start(lang);
    } catch (e) {
      debugPrint('Dictation failed to start: $e');
      _finish();
    } finally {
      _busy = false;
    }
  }

  /// Stops listening. Words heard but not yet final are typed in, so a
  /// tap (or the silence stop) mid-phrase doesn't lose them.
  Future<void> stop() async {
    if (!_listening || _stopping) return;
    if (_d.finishesPhrase) {
      _stopping = true;
      _silence?.cancel();
      try {
        // * The last words arrive as a final, then `ended` finishes.
        await _d.stop();
        await Future<void>.delayed(Duration.zero);
      } finally {
        _stopping = false;
        _finish();
      }
      return;
    }
    final heard = _partial.trim();
    if (heard.isNotEmpty) _type(heard);
    _finish();
    await _d.stop();
  }

  void _onPartial(String text) {
    _partial = text;
    _restartSilence();
    notifyListeners();
  }

  void _onFinal(String text) {
    _partial = '';
    _restartSilence();
    _type(text);
    notifyListeners();
  }

  /// Types [text] at the cursor (over any selection), with a space between
  /// it and a word on either side.
  void _type(String text) {
    final sel = controller.selection;
    final doc = controller.document;
    final at = sel.isValid ? sel.start : doc.length - 1;
    final len = sel.isValid ? sel.end - sel.start : 0;
    final before = at > 0 ? doc.getPlainText(at - 1, 1) : '';
    final end = at + len;
    final after = end < doc.length - 1 ? doc.getPlainText(end, 1) : '';
    final spaced =
        '${before.trim().isEmpty ? '' : ' '}$text'
        '${RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(after) ? ' ' : ''}';
    controller.replaceText(
      at,
      len,
      spaced,
      TextSelection.collapsed(offset: at + spaced.length),
    );
  }

  void _restartSilence() {
    _silence?.cancel();
    if (_stopping) return;
    _silence = Timer(silence, () => stop());
  }

  void _finish() {
    _silence?.cancel();
    _silence = null;
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    final was = _listening;
    _listening = false;
    _partial = '';
    if (was && !_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    final was = _listening;
    _finish();
    _disposed = true;
    if (was) unawaited(_d.stop());
    super.dispose();
  }

  Future<void> _explain(
    BuildContext context,
    DictationUnavailable why,
    String lang,
  ) async {
    final canDownload =
        why == DictationUnavailable.noOfflineModel &&
        await _d.canDownloadModel(lang);
    if (!context.mounted) return;
    final name = languageLabel(lang);
    final body = switch (why) {
      DictationUnavailable.oldAndroid =>
        'Dictation needs Android 12 or newer, or Chirp\'s own recognizer: '
            'turn on On-device AI in Settings to download it. Nothing you '
            'say leaves the phone either way.',
      DictationUnavailable.noOfflineModel when canDownload =>
        'This phone has no offline speech model for $name yet. Download it, '
            'then tap the mic again.',
      DictationUnavailable.noOfflineModel =>
        'This phone has no offline speech model for $name. You can pick '
            'another language in Settings › Dictation.',
      DictationUnavailable.noPermission =>
        'Chirp needs the microphone to hear you. You can allow it in your '
            "phone's settings.",
      DictationUnavailable.notSupported =>
        "This phone can't turn speech into text offline, and Chirp never "
            'sends your voice anywhere.',
    };
    final download = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Dictation isn't available"),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(canDownload ? 'Not now' : 'OK'),
          ),
          if (canDownload)
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Download'),
            ),
        ],
      ),
    );
    if (download != true) return;
    await _d.downloadModel(lang);
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text('Downloading. Tap the mic again when it has finished.'),
      ),
    );
  }

  static Future<bool> _askForMic() async {
    final status = await ExternalActivity.run(Permission.microphone.request);
    return status.isGranted;
  }
}

/// The editor toolbar's mic. Pulses while listening.
class DictationMicButton extends StatelessWidget {
  const DictationMicButton({super.key, required this.session, this.size});

  final DictationSession session;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final on = session.listening;
        Widget icon = Icon(
          on ? Icons.mic : Icons.mic_none,
          size: size,
          color: on ? scheme.primary : null,
        );
        if (on) {
          icon = icon
              .animate(onPlay: (c) => c.repeat(reverse: true))
              .scaleXY(begin: 1, end: 1.18, duration: 600.ms);
        }
        return IconButton(
          tooltip: on ? 'Stop dictation' : 'Dictate',
          isSelected: on,
          onPressed: () => session.toggle(context),
          icon: icon,
        );
      },
    );
  }
}

/// Shows the words as they're heard, above the keyboard. Hidden when the
/// mic is off.
class DictationBar extends StatelessWidget {
  const DictationBar({super.key, required this.session});

  final DictationSession session;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        if (!session.listening) return const SizedBox.shrink();
        final heard = session.partial;
        return Material(
          color: theme.colorScheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Icon(
                  Icons.graphic_eq,
                  size: 20,
                  color: theme.colorScheme.onSecondaryContainer,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    heard.isEmpty ? 'Listening…' : heard,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                      fontStyle: heard.isEmpty ? FontStyle.italic : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
