import 'dart:async';

import 'package:chirp_journal/screens/vault/vault_unlock_screen.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/widgets/vault/pin_pad.dart';
import 'package:chirp_journal/widgets/vault/recovery_code_view.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Syncs once, if any sync is on, so a vault made on another phone arrives
/// before this phone makes its own.
Future<void> syncBeforeVault() async {
  if (!Get.isRegistered<SyncService>()) return;
  final sync = SyncService.instance;
  if (!sync.enabled) return;
  Future<void> run() async {
    // * A run already going returns at once from syncNow: wait it out.
    if (sync.syncing.value) {
      await sync.syncing.stream.firstWhere((s) => !s);
    }
    await sync.syncNow();
  }

  await run().timeout(const Duration(seconds: 30), onTimeout: () {});
}

enum _Stage { checking, existing, intro, pin, making, code, done }

/// Sets up the vault: the warning, a PIN twice, the recovery code, done.
/// Pops true once a vault exists and is open.
class VaultSetupScreen extends StatefulWidget {
  const VaultSetupScreen({super.key, this.syncFirst = syncBeforeVault});

  final Future<void> Function() syncFirst;

  @override
  State<VaultSetupScreen> createState() => _VaultSetupScreenState();
}

class _VaultSetupScreenState extends State<VaultSetupScreen> {
  final _vault = VaultService.instance;
  _Stage _stage = _Stage.checking;
  String? _code;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    if (_vault.state.value == VaultState.none) {
      try {
        await widget.syncFirst();
      } catch (e) {
        debugPrint('Sync before the vault failed: $e');
      }
    }
    if (!mounted) return;
    if (_vault.isUnlocked) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(
      () => _stage = _vault.state.value == VaultState.none
          ? _Stage.intro
          : _Stage.existing,
    );
  }

  Future<void> _make(String pin) async {
    setState(() => _stage = _Stage.making);
    try {
      final code = await _vault.setUp(pin);
      if (!mounted) return;
      setState(() {
        _code = code;
        _stage = _Stage.code;
      });
    } catch (e) {
      // * A vault arrived from another phone meanwhile.
      debugPrint('Vault setup failed: $e');
      if (!mounted) return;
      setState(
        () => _stage = _vault.state.value == VaultState.none
            ? _Stage.pin
            : _Stage.existing,
      );
    }
  }

  Widget _centered(List<Widget> children) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    ),
  );

  Widget _body(ThemeData theme) {
    switch (_stage) {
      case _Stage.checking:
        return _centered(const [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Checking your other phones'),
        ]);
      case _Stage.existing:
        return const SizedBox.shrink();
      case _Stage.intro:
        return _centered([
          Icon(Icons.lock_outline, size: 40, color: theme.colorScheme.primary),
          const SizedBox(height: 16),
          Text('Your vault', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 16),
          const Text(
            'The vault keeps the entries you choose behind a PIN of your '
            "own, so someone who knows your phone's PIN still can't read "
            'them. They stay out of sight until you unlock it, and it locks '
            'again when you leave the app.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Text(
            'If you forget your vault PIN and lose your recovery code, the '
            'entries in your vault are gone for good. Nobody, not even us, '
            'can get them back.',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => setState(() => _stage = _Stage.pin),
            child: const Text('Choose a PIN'),
          ),
        ]);
      case _Stage.pin:
        return ChoosePin(onChosen: _make);
      case _Stage.making:
        return _centered(const [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Making your vault'),
        ]);
      case _Stage.code:
        return RecoveryCodeView(
          code: _code!,
          onConfirmed: () => setState(() => _stage = _Stage.done),
        );
      case _Stage.done:
        return _centered([
          Icon(
            Icons.check_circle_outline,
            size: 40,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: 16),
          Text('Your vault is ready', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 16),
          const Text(
            'Entries you made private are now in the vault',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Done'),
          ),
        ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_stage == _Stage.existing) {
      return const VaultUnlockScreen(
        note: 'Your vault is already set up on another phone',
      );
    }
    final theme = Theme.of(context);
    // * Once the vault exists the code must be seen through.
    final canLeave = switch (_stage) {
      _Stage.checking || _Stage.intro || _Stage.pin => true,
      _ => false,
    };
    return PopScope(
      canPop: canLeave,
      child: Scaffold(
        appBar: AppBar(automaticallyImplyLeading: canLeave),
        body: SafeArea(child: _body(theme)),
      ),
    );
  }
}
