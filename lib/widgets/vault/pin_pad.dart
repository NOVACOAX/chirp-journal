import 'package:chirp_journal/services/vault/vault_crypto.dart' as vc;
import 'package:flutter/material.dart';

/// A wait as "0:30", or "1:00:00" from an hour.
String formatWait(Duration d) {
  final total = (d.inMilliseconds / 1000).ceil();
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = (total % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

/// Digits typed on the app's own keys, so no keyboard app sees or learns
/// the PIN. Clears itself once [onDone] finishes.
class PinPad extends StatefulWidget {
  const PinPad({
    super.key,
    required this.onDone,
    this.enabled = true,
    this.minLength = 6,
    this.maxLength = 16,
  });

  final Future<void> Function(String pin) onDone;
  final bool enabled;
  final int minLength;
  final int maxLength;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _digits = '';
  bool _busy = false;

  bool get _active => widget.enabled && !_busy;

  void _add(String d) {
    if (!_active || _digits.length >= widget.maxLength) return;
    setState(() => _digits += d);
  }

  void _back() {
    if (!_active || _digits.isEmpty) return;
    setState(() => _digits = _digits.substring(0, _digits.length - 1));
  }

  Future<void> _done() async {
    setState(() => _busy = true);
    try {
      await widget.onDone(_digits);
    } finally {
      if (mounted) {
        setState(() {
          _digits = '';
          _busy = false;
        });
      }
    }
  }

  Widget _key(String id, Widget child, VoidCallback? onPressed, {String? tip}) {
    final button = SizedBox(
      width: 72,
      height: 60,
      child: TextButton(
        key: ValueKey('pin-$id'),
        onPressed: onPressed,
        child: child,
      ),
    );
    return tip == null ? button : Tooltip(message: tip, child: button);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shown = _digits.length < widget.minLength
        ? widget.minLength
        : _digits.length;
    Widget digit(String d) => _key(
      d,
      Text(d, style: theme.textTheme.headlineSmall),
      _active ? () => _add(d) : null,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 28,
          child: _busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Semantics(
                  label: '${_digits.length} digits typed',
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < shown; i++)
                        Container(
                          width: 12,
                          height: 12,
                          margin: const EdgeInsets.symmetric(horizontal: 5),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i < _digits.length
                                ? theme.colorScheme.primary
                                : null,
                            border: Border.all(
                              color: theme.colorScheme.outline,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
        const SizedBox(height: 12),
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [for (final d in row) digit(d)],
          ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _key(
              'back',
              const Icon(Icons.backspace_outlined),
              _active && _digits.isNotEmpty ? _back : null,
              tip: 'Delete',
            ),
            digit('0'),
            _key(
              'ok',
              const Icon(Icons.check),
              _active && _digits.length >= widget.minLength ? _done : null,
              tip: 'Done',
            ),
          ],
        ),
      ],
    );
  }
}

/// A title, a line or two, an error and a [PinPad], scrolling on small
/// screens.
class PinPrompt extends StatelessWidget {
  const PinPrompt({
    super.key,
    required this.title,
    required this.onDone,
    this.message,
    this.error,
    this.enabled = true,
    this.below = const [],
  });

  final String title;
  final String? message;
  final String? error;
  final bool enabled;
  final Future<void> Function(String pin) onDone;
  final List<Widget> below;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        children: [
          Icon(Icons.lock_outline, size: 32, color: theme.colorScheme.primary),
          const SizedBox(height: 12),
          Text(
            title,
            style: theme.textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          if (message != null) ...[
            const SizedBox(height: 8),
            Text(message!, textAlign: TextAlign.center),
          ],
          SizedBox(
            height: 40,
            child: Center(
              child: error == null
                  ? null
                  : Text(
                      error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
            ),
          ),
          PinPad(onDone: onDone, enabled: enabled),
          ...below,
        ],
      ),
    );
  }
}

/// Choose a PIN, then type it again. [onChosen] gets it once both match.
class ChoosePin extends StatefulWidget {
  const ChoosePin({
    super.key,
    required this.onChosen,
    this.title = 'Choose a vault PIN',
  });

  final Future<void> Function(String pin) onChosen;
  final String title;

  @override
  State<ChoosePin> createState() => _ChoosePinState();
}

class _ChoosePinState extends State<ChoosePin> {
  String? _first;
  String? _error;

  Future<void> _done(String pin) async {
    final first = _first;
    if (first == null) {
      if (!vc.isValidPin(pin)) return;
      setState(() {
        _first = pin;
        _error = null;
      });
      return;
    }
    if (pin != first) {
      setState(() {
        _first = null;
        _error = "Those PINs didn't match. Try again.";
      });
      return;
    }
    await widget.onChosen(pin);
  }

  @override
  Widget build(BuildContext context) => PinPrompt(
    title: _first == null ? widget.title : 'Type your PIN again',
    message: _first == null
        ? "6 or more digits. Don't use your phone's PIN."
        : null,
    error: _error,
    onDone: _done,
  );
}

/// Asks for the vault PIN on a page of its own. Null when the writer
/// goes back.
Future<String?> askForPin(
  BuildContext context, {
  String title = 'Enter your vault PIN',
  String? message,
}) => Navigator.of(context).push<String>(
  MaterialPageRoute(
    builder: (context) => Scaffold(
      appBar: AppBar(),
      body: PinPrompt(
        title: title,
        message: message,
        onDone: (pin) async => Navigator.of(context).pop(pin),
      ),
    ),
  ),
);

/// Asks for a new PIN twice on a page of its own. Null when the writer
/// goes back.
Future<String?> askForNewPin(
  BuildContext context, {
  String title = 'Choose a new vault PIN',
}) => Navigator.of(context).push<String>(
  MaterialPageRoute(
    builder: (context) => Scaffold(
      appBar: AppBar(),
      body: ChoosePin(
        title: title,
        onChosen: (pin) async => Navigator.of(context).pop(pin),
      ),
    ),
  ),
);
