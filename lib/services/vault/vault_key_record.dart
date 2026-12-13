import 'dart:convert';

/// The synced copy of the vault key, wrapped with the PIN and with the
/// recovery code. Built like `stats-letgo` so older app versions skip it.
const vaultKeyRecordId = 'vault-key';

class VaultKeyRecord {
  VaultKeyRecord({
    required this.vaultId,
    required this.createdAt,
    required this.updatedAt,
    required this.pinSalt,
    required this.pinIterations,
    required this.pinWrapped,
    required this.recoveryWrapped,
  });

  /// Names the vault key. Stubs carry it in their `sealed` prefix.
  final String vaultId;

  /// When the vault was made. The earliest vault wins a clash.
  final DateTime createdAt;

  /// Bumped when the PIN or recovery code changes.
  DateTime updatedAt;
  List<int> pinSalt;
  int pinIterations;
  String pinWrapped;
  String recoveryWrapped;

  Map<String, dynamic> toJson() => {
    'format': 1,
    'kind': 'vault-key',
    'vaultId': vaultId,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'pin': {
      'salt': base64.encode(pinSalt),
      'iterations': pinIterations,
      'wrapped': pinWrapped,
    },
    'recovery': {'wrapped': recoveryWrapped},
  };

  /// Null for anything that isn't a well-formed format 1 vault-key record.
  static VaultKeyRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    if (raw['format'] != 1 || raw['kind'] != 'vault-key') return null;
    final vaultId = raw['vaultId'];
    final created = raw['createdAt'], updated = raw['updatedAt'];
    final pin = raw['pin'], recovery = raw['recovery'];
    if (vaultId is! String || vaultId.isEmpty) return null;
    if (created is! String || updated is! String) return null;
    if (pin is! Map || recovery is! Map) return null;
    final createdAt = DateTime.tryParse(created);
    final updatedAt = DateTime.tryParse(updated);
    final salt = pin['salt'], iterations = pin['iterations'];
    final pinWrapped = pin['wrapped'], recoveryWrapped = recovery['wrapped'];
    if (createdAt == null || updatedAt == null) return null;
    if (salt is! String || iterations is! int || iterations <= 0) return null;
    if (pinWrapped is! String || recoveryWrapped is! String) return null;
    final List<int> saltBytes;
    try {
      saltBytes = base64.decode(salt);
    } on FormatException {
      return null;
    }
    return VaultKeyRecord(
      vaultId: vaultId,
      createdAt: createdAt,
      updatedAt: updatedAt,
      pinSalt: saltBytes,
      pinIterations: iterations,
      pinWrapped: pinWrapped,
      recoveryWrapped: recoveryWrapped,
    );
  }
}

/// Which of two records every phone keeps: the earlier vault; for the same
/// vault, the later change; for two vaults made at the same instant, the
/// smaller id, so every phone picks the same one.
VaultKeyRecord? pickVaultKey(VaultKeyRecord? a, VaultKeyRecord? b) {
  if (a == null) return b;
  if (b == null) return a;
  if (a.vaultId == b.vaultId) {
    return b.updatedAt.isAfter(a.updatedAt) ? b : a;
  }
  final byCreated = a.createdAt.compareTo(b.createdAt);
  if (byCreated != 0) return byCreated < 0 ? a : b;
  return a.vaultId.compareTo(b.vaultId) <= 0 ? a : b;
}
