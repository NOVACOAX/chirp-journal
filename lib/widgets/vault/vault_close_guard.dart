import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Wraps a sheet or page built from a list of [entries] it captured when it
/// opened. If any of them is in the vault, the route closes when the vault
/// locks, so nothing from the vault stays on screen.
class VaultCloseGuard extends StatefulWidget {
  const VaultCloseGuard({
    super.key,
    required this.entries,
    required this.child,
  });

  final Iterable<JournalModel> entries;
  final Widget child;

  @override
  State<VaultCloseGuard> createState() => _VaultCloseGuardState();
}

class _VaultCloseGuardState extends State<VaultCloseGuard> {
  Worker? _watch;

  @override
  void initState() {
    super.initState();
    if (widget.entries.any((e) => e.inVault)) {
      _watch = ever(VaultService.instance.state, (state) {
        if (state != VaultState.unlocked) _close();
      });
    }
  }

  @override
  void dispose() {
    _watch?.dispose();
    super.dispose();
  }

  void _close() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    Navigator.of(context).removeRoute(route);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
