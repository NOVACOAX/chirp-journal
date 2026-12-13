import 'package:chirp_journal/screens/vault/vault_flows.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// The lock at the top of the main screen, for everyone: closed while
/// locked or not set up (the same icon, so it gives nothing away), open
/// while unlocked. Sets up, unlocks or locks.
class VaultButton extends StatelessWidget {
  const VaultButton({super.key});

  @override
  Widget build(BuildContext context) {
    final vault = VaultService.instance;
    return Obx(() {
      final open = vault.state.value == VaultState.unlocked;
      return IconButton(
        tooltip: 'Vault',
        icon: Icon(open ? Icons.lock_open : Icons.lock_outline),
        onPressed: () => open ? vault.lock() : ensureVaultUnlocked(),
      );
    });
  }
}
