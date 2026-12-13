import 'package:chirp_journal/screens/journal/journal_page.dart';
import 'package:chirp_journal/screens/other/entry_list.dart';
import 'package:chirp_journal/services/external_activity.dart';
import 'package:chirp_journal/services/private_auth.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Entries marked private, shown only after the device lock is passed.
///
/// Locks again (closes) when the app goes to the background, except while
/// the camera, photo picker, cropper or share sheet the app itself opened
/// is up ([ExternalActivity]): then it locks only if the app stays away
/// longer than [lockGrace].
class PrivateScreen extends StatefulWidget {
  const PrivateScreen({
    super.key,
    this.authenticate = authenticatePrivate,
    this.lockGrace = const Duration(minutes: 3),
  });

  /// Asks for the device lock. Replaced in tests.
  final Future<PrivateAuthResult> Function() authenticate;

  /// How long the app may be away for a camera, picker or share sheet
  /// before coming back locks anyway (the user may have left from there).
  final Duration lockGrace;

  @override
  State<PrivateScreen> createState() => _PrivateScreenState();
}

class _PrivateScreenState extends State<PrivateScreen>
    with WidgetsBindingObserver {
  PrivateAuthResult? _result;

  /// When the app went to the background for an external activity.
  DateTime? _awaySince;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _unlock();
  }

  Future<void> _unlock() async {
    final result = await widget.authenticate();
    if (!mounted) return;
    if (result == PrivateAuthResult.cancelled) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _result = result);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // * The unlock prompt can pause the app too; only lock once unlocked.
    if (_result != PrivateAuthResult.ok) return;
    switch (state) {
      case AppLifecycleState.paused:
        // * The camera or picker an entry opened: stay unlocked for it.
        if (ExternalActivity.active) {
          _awaySince ??= DateTime.now();
        } else {
          _lock();
        }
      case AppLifecycleState.resumed:
        final since = _awaySince;
        _awaySince = null;
        if (since != null &&
            DateTime.now().difference(since) >= widget.lockGrace) {
          _lock();
        }
      default:
        break;
    }
  }

  /// Closes this screen, and any entry opened over it, so the private
  /// entries are not left showing when the user comes back.
  void _lock() {
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    final navigator = Navigator.of(context);
    navigator.popUntil((r) => identical(r, route));
    navigator.pop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: const Text('Private'),
        leading: IconButton(
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: switch (_result) {
        null => const SizedBox.shrink(),
        PrivateAuthResult.noDeviceLock => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Set up a screen lock on this device to use private entries.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
          ),
        ),
        _ => _list(theme),
      },
    );
  }

  Widget _list(ThemeData theme) {
    return Obx(() {
      final entries = allJournalEntries.where((e) => e.hiddenByVault).toList();
      return ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(
              'Private entries are hidden, not encrypted. '
              'Google Drive sync stores them as normal.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'No private entries yet.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
            ),
          for (final entry in entries) ...[
            InkWell(
              key: ValueKey(entry.id),
              onTap: () => openEntry(entry.id!),
              child: EntryListWidget(entry: entry),
            ),
            const Divider(),
          ],
        ],
      );
    });
  }
}
