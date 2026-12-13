import 'package:chirp_journal/screens/vault/vault_setup_screen.dart';
import 'package:chirp_journal/screens/vault/vault_unlock_screen.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Opens setup when there is no vault yet. True when a vault exists
/// afterwards (it may be locked: another phone's vault arrived by sync and
/// the writer went back from unlocking it).
Future<bool> ensureVaultSetUp() async {
  final vault = VaultService.instance;
  if (vault.state.value != VaultState.none) return true;
  await Get.to<bool>(() => const VaultSetupScreen());
  return vault.state.value != VaultState.none;
}

/// Sets up or unlocks as needed. True when the vault is open afterwards.
Future<bool> ensureVaultUnlocked() async {
  final vault = VaultService.instance;
  switch (vault.state.value) {
    case VaultState.unlocked:
      return true;
    case VaultState.none:
      await Get.to<bool>(() => const VaultSetupScreen());
    case VaultState.locked:
      await Get.to<bool>(() => const VaultUnlockScreen());
  }
  return vault.isUnlocked;
}

/// Asks whether an export takes the vault entries too, ticked each time.
/// Null when the writer cancels.
Future<bool?> askIncludeVault(BuildContext context) => showDialog<bool>(
  context: context,
  builder: (context) {
    var include = false;
    return StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Before you export'),
        content: CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: include,
          onChanged: (v) => setState(() => include = v ?? false),
          title: const Text('Include vault entries'),
          subtitle: const Text(
            'Anyone who opens this file can read these entries.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(include),
            child: const Text('Export'),
          ),
        ],
      ),
    );
  },
);
