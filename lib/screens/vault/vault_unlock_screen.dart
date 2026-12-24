import 'dart:async';

import 'package:chirp_journal/services/vault/vault_crypto.dart' as vc;
import 'package:chirp_journal/services/vault/vault_entries.dart';
import 'package:chirp_journal/services/vault/vault_biometric.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/widgets/vault/pin_pad.dart';
import 'package:flutter/material.dart';

enum _Stage { pin, recovery, newPin, move }

/// Unlocks the vault: PIN, fingerprint when on, or the recovery code and a
/// new PIN. Then, if entries from a retired vault are on this phone, asks
/// for that vault's PIN. Pops true once open.
class VaultUnlockScreen extends StatefulWidget {
  const VaultUnlockScreen({super.key, this.note});

  /// A line above the PIN pad.
  final String? note;

  @override
  State<VaultUnlockScreen> createState() => _VaultUnlockScreenState();
}

class _VaultUnlockScreenState extends State<VaultUnlockScreen> {
  final _vault = VaultService.instance;
  final _code = TextEditingController();
  _Stage _stage = _Stage.pin;
  String? _error;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _watchWait();
    if (_vault.fingerprintOn.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fingerprint());
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _code.dispose();
    super.dispose();
  }

  bool get _waiting => _vault.waitLeft > Duration.zero;

  /// Ticks the "Try again in" line down while a wait runs.
  void _watchWait() {
    _ticker?.cancel();
    if (!_waiting) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (!_waiting) t.cancel();
      setState(() {});
    });
  }

  void _opened() {
    if (!mounted) return;
    if (_vault.hasRetired && VaultEntries.otherVaultStubs.isNotEmpty) {
      setState(() {
        _stage = _Stage.move;
        _error = null;
      });
      return;
    }
    Navigator.of(context).pop(true);
  }

  Future<void> _pin(String pin) async {
    final result = await _vault.unlockWithPin(pin);
    if (!mounted) return;
    if (result == UnlockResult.ok) return _opened();
    setState(() => _error = _waiting ? null : 'Wrong PIN');
    _watchWait();
  }

  Future<void> _fingerprint() async {
    final result = await _vault.unlockWithFingerprint();
    if (!mounted) return;
    if (result == UnlockResult.ok) return _opened();
    if (!_vault.fingerprintOn.value) {
      setState(
        () => _error =
            '${VaultBiometric.kind.labelCapital} unlock is off because '
            '${VaultBiometric.kind.changed}. Use your PIN.',
      );
    }
  }

  Future<void> _newPin(String pin) async {
    final result = await _vault.unlockWithRecovery(_code.text, pin);
    if (!mounted) return;
    if (result == UnlockResult.ok) return _opened();
    setState(() {
      _stage = _Stage.recovery;
      _error = "That recovery code didn't work";
    });
  }

  Future<void> _move(String pin) async {
    final moved = await _vault.moveRetired(pin);
    if (!mounted) return;
    if (moved) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() => _error = "That PIN didn't open them");
  }

  Widget _recovery(ThemeData theme) => SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: Column(
      children: [
        Text(
          'Type your recovery code',
          style: theme.textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        const Text(
          'The code you wrote down when you set up the vault.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _code,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(
            hintText: 'XXXX-XXXX-XXXX-XXXX-XXXX-XXXX',
            errorText: _error,
          ),
          onChanged: (_) => setState(() => _error = null),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: vc.parseRecoveryCode(_code.text) == null
              ? null
              : () => setState(() {
                  _stage = _Stage.newPin;
                  _error = null;
                }),
          child: const Text('Continue'),
        ),
      ],
    ),
  );

  Widget _body(ThemeData theme) {
    switch (_stage) {
      case _Stage.pin:
        final waiting = _waiting;
        return PinPrompt(
          title: 'Unlock your vault',
          message: widget.note,
          error: waiting
              ? 'Try again in ${formatWait(_vault.waitLeft)}'
              : _error,
          enabled: !waiting,
          onDone: _pin,
          below: [
            const SizedBox(height: 8),
            if (_vault.fingerprintOn.value)
              TextButton.icon(
                onPressed: _fingerprint,
                icon: Icon(VaultBiometric.kind.icon),
                label: Text('Use ${VaultBiometric.kind.label}'),
              ),
            TextButton(
              onPressed: () => setState(() {
                _stage = _Stage.recovery;
                _error = null;
              }),
              child: const Text('Forgot PIN?'),
            ),
          ],
        );
      case _Stage.recovery:
        return _recovery(theme);
      case _Stage.newPin:
        return ChoosePin(title: 'Choose a new vault PIN', onChosen: _newPin);
      case _Stage.move:
        return PinPrompt(
          title: 'Entries from another vault',
          message:
              'Some entries on this phone are from another vault. Enter '
              "that vault's PIN to move them in.",
          error: _error,
          onDone: _move,
          below: [
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Not now'),
            ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      // * Back from the recovery steps returns to the PIN pad.
      canPop: _stage == _Stage.pin || _stage == _Stage.move,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() {
          _stage = _Stage.pin;
          _error = null;
        });
      },
      child: Scaffold(
        appBar: AppBar(),
        body: SafeArea(child: _body(theme)),
      ),
    );
  }
}
