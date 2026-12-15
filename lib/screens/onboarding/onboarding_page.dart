// Onboarding copy in Nib's voice. Licensed like Nib under CC BY-NC-SA 4.0.

import 'package:chirp_journal/services/ai/ai_models.dart';
import 'package:chirp_journal/widgets/ai/ai_opt_in_sheet.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

/// Whether the first-run cards were shown (GetStorage `onboardingSeen`).
abstract final class Onboarding {
  static const _key = 'onboardingSeen';
  static Map<String, Object?>? _memory;

  @visibleForTesting
  static void useMemoryStore() => _memory = {};

  static bool get seen =>
      (_memory != null ? _memory![_key] : GetStorage().read(_key)) == true;

  static void markSeen() {
    if (_memory != null) {
      _memory![_key] = true;
    } else {
      GetStorage().write(_key, true);
    }
  }

  /// Once, for a new journal (one with no entries yet).
  static bool shouldShow({required int entries}) => !seen && entries == 0;

  /// Shows the cards over the app when [shouldShow] says so.
  static Future<void> maybeShow({required int entries}) async {
    if (!shouldShow(entries: entries)) return;
    await Get.to<void>(() => const OnboardingPage(), fullscreenDialog: true);
  }
}

class _Card {
  const _Card(this.motion, this.title, this.body);
  final NibMotion motion;
  final String title, body;
}

const _cards = [
  _Card(
    NibAnimation.writing,
    'Write a little, often',
    "Hi, I'm Nib. A few lines a day is plenty. I keep the shiny bits safe on "
        'this phone.',
  ),
  _Card(
    NibExpression.determined,
    'Need to vent? Rant',
    "Pick Rant behind the + button. Nothing is saved unless you choose to "
        'keep it, and you can let it go.',
  ),
  _Card(
    NibExpression.curious,
    'Talk to me',
    "I'm a good listener. I run on your phone, so nothing you say leaves it, "
        'and setting me up downloads about 1.2 GB on Wi-Fi. Too much for '
        'your phone? Your own Chirp server can help, if you say so.',
  ),
];

/// Three cards after the first sign-in: write, rant, talk to Nib. The last
/// offers to set Nib up; Not now is fine.
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({
    super.key,
    this.setUpNib,
    this.onDone,
    this.showNib = true,
  });

  /// Defaults to `ensureAi(context, AiTier.nib)`.
  final Future<bool> Function(BuildContext context)? setUpNib;

  /// Defaults to closing the page.
  final VoidCallback? onDone;

  /// Tests turn off Nib's looping animation.
  final bool showNib;

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final _pages = PageController();
  int _at = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _finish() {
    Onboarding.markSeen();
    final done = widget.onDone;
    if (done != null) {
      done();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _setUp() async {
    await (widget.setUpNib ?? (c) => ensureAi(c, AiTier.nib))(context);
    if (mounted) _finish();
  }

  void _next() => _pages.nextPage(
    duration: const Duration(milliseconds: 250),
    curve: Curves.easeOut,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final last = _at == _cards.length - 1;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: (i) => setState(() => _at = i),
                children: [
                  for (final card in _cards)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (widget.showNib)
                            card.motion is NibExpression
                                ? NibMascot.expression(
                                    card.motion as NibExpression,
                                    size: 160,
                                  )
                                : NibMascot(
                                    animation: card.motion as NibAnimation,
                                    size: 160,
                                  ),
                          const SizedBox(height: 24),
                          Text(
                            card.title,
                            style: theme.textTheme.headlineSmall,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            card.body,
                            style: theme.textTheme.bodyLarge,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: Row(
                children: [
                  TextButton(
                    onPressed: _finish,
                    child: Text(last ? 'Not now' : 'Skip'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: last ? _setUp : _next,
                    child: Text(last ? 'Set up Nib' : 'Next'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
