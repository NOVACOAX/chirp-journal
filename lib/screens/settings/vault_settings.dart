import 'package:chirp_journal/screens/vault/vault_flows.dart';
import 'package:chirp_journal/services/vault/vault_biometric.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/vault/pin_pad.dart';
import 'package:chirp_journal/widgets/vault/recovery_code_view.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// The fixed warning before a fingerprint or face can open the vault.
String get biometricWarning =>
    'Anyone whose ${VaultBiometric.kind.who} is set up on this phone will be '
    'able to open your vault.';

/// Settings › Vault: PIN, fingerprint, lock time, recovery code, and what
/// the vault doesn't protect against.
class VaultSettingsScreen extends StatefulWidget {
  const VaultSettingsScreen({super.key});

  @override
  State<VaultSettingsScreen> createState() => _VaultSettingsScreenState();
}

class _VaultSettingsScreenState extends State<VaultSettingsScreen> {
  final _vault = VaultService.instance;
  bool _fingerprintAvailable = false;

  @override
  void initState() {
    super.initState();
    VaultBiometric.available().then((ok) {
      if (mounted) setState(() => _fingerprintAvailable = ok);
    });
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  String _refused() => _vault.waitLeft > Duration.zero
      ? 'Try again in ${formatWait(_vault.waitLeft)}'
      : 'Wrong PIN';

  Future<void> _changePin() async {
    final old = await askForPin(context, title: 'Enter your current PIN');
    if (old == null || !mounted) return;
    final pin = await askForNewPin(context);
    if (pin == null) return;
    final result = await _vault.changePin(old, pin);
    _say(
      result == UnlockResult.ok
          ? 'PIN changed'
          : "${_refused()}. Your PIN wasn't changed.",
    );
  }

  Future<void> _setFingerprint(bool on) async {
    if (!on) {
      await _vault.disableFingerprint();
      return;
    }
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Use ${VaultBiometric.kind.label}?'),
        content: Text(biometricWarning),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Turn on'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;
    final pin = await askForPin(context);
    if (pin == null) return;
    if (!await _vault.enableFingerprint(pin)) {
      _say('${_refused()}. ${VaultBiometric.kind.labelCapital} is still off.');
    }
  }

  Future<void> _setLockMinutes(int minutes) async {
    appData.value.vaultLockMinutes = minutes;
    appData.refresh();
    await appDataBox.put('user_data', appData.value);
    // * The idle timer restarts with the new length.
    _vault.touch();
    if (mounted) setState(() {});
  }

  Future<void> _newRecoveryCode() async {
    final pin = await askForPin(
      context,
      message: 'Your old recovery code stops working.',
    );
    if (pin == null || !mounted) return;
    final code = await _vault.newRecoveryCode(pin);
    if (!mounted) return;
    if (code == null) {
      _say(_refused());
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => PopScope(
          canPop: false,
          child: Scaffold(
            appBar: AppBar(automaticallyImplyLeading: false),
            body: RecoveryCodeView(
              code: code,
              intro: 'Your old recovery code no longer works.',
              onConfirmed: () => Navigator.of(context).pop(),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _help(ThemeData theme) => [
    const Divider(),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Text('What the vault protects', style: theme.textTheme.titleSmall),
    ),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Text(
        "The vault keeps entries behind a PIN of your own, so people who "
        "pick up your phone can't read them, even if they know your "
        "phone's PIN or their ${VaultBiometric.kind.opens} opens it. It doesn't protect "
        'against everything:',
      ),
    ),
    for (final line in const [
      'Someone technical who gets into your Google account or your Chirp '
          'account could try every PIN on a computer, where the waits '
          "after wrong PINs don't apply. A longer PIN makes that much "
          'harder.',
      "Changing your PIN or recovery code doesn't change old copies: a "
          "phone that hasn't synced, or an old backup, still opens with the "
          'old one.',
      'The dates of vault entries, and when they last changed, can be '
          "seen by someone who reads the phone's storage or your Drive "
          'directly. What you wrote, your photos and your moods cannot.',
    ])
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('•  '),
            Expanded(child: Text(line)),
          ],
        ),
      ),
    const SizedBox(height: 24),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        elevation: 2,
        title: const Text('Vault'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: Obx(() {
        if (_vault.state.value == VaultState.none) {
          return ListView(
            children: [
              const ListTile(
                leading: Icon(Icons.lock_outline),
                title: Text('Set up your vault'),
                subtitle: Text(
                  'Keep the entries you choose behind a PIN of your own.',
                ),
                onTap: ensureVaultSetUp,
              ),
              ..._help(theme),
            ],
          );
        }
        final minutes = appData.value.vaultLockMinutes;
        return ListView(
          children: [
            ListTile(
              leading: const Icon(Icons.pin_outlined),
              title: const Text('Change PIN'),
              onTap: _changePin,
            ),
            if (_fingerprintAvailable)
              SwitchListTile(
                secondary: Icon(VaultBiometric.kind.icon),
                title: Text('Use ${VaultBiometric.kind.label}'),
                subtitle: Text(VaultBiometric.kind.subtitle),
                value: _vault.fingerprintOn.value,
                onChanged: _setFingerprint,
              ),
            const ListTile(
              leading: Icon(Icons.timer_outlined),
              title: Text('Lock after'),
              subtitle: Text('Without a touch while the app is open'),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 1, label: Text('1 min')),
                  ButtonSegment(value: 5, label: Text('5 min')),
                  ButtonSegment(value: 15, label: Text('15 min')),
                ],
                selected: {minutes},
                onSelectionChanged: (s) => _setLockMinutes(s.first),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.key_outlined),
              title: const Text('Make a new recovery code'),
              subtitle: const Text('Your old code stops working.'),
              onTap: _newRecoveryCode,
            ),
            ..._help(theme),
          ],
        );
      }),
    );
  }
}
