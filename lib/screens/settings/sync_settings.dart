import 'package:chirp_journal/services/account.dart';
import 'package:chirp_journal/services/drive_account.dart';
import 'package:chirp_journal/services/sync/server_client.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:chirp_journal/widgets/password_dialogs.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// "3 min ago", "yesterday", "12 Mar".
String describeSyncTime(DateTime time, [DateTime? now]) {
  final diff = (now ?? DateTime.now()).difference(time);
  if (diff.inSeconds < 60) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  if (diff.inDays == 1) return 'yesterday';
  if (diff.inDays < 7) return '${diff.inDays} days ago';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${time.day} ${months[time.month - 1]}';
}

/// Settings → Sync: where the journal syncs (Google Drive, the user's own
/// server, or both) and how the last sync went.
class SyncSettingsScreen extends StatefulWidget {
  const SyncSettingsScreen({super.key});

  @override
  State<SyncSettingsScreen> createState() => _SyncSettingsScreenState();
}

class _SyncSettingsScreenState extends State<SyncSettingsScreen> {
  bool _changingDrive = false;

  SyncService get _sync => SyncService.instance;

  Future<void> _setDrive(bool enabled) async {
    setState(() => _changingDrive = true);
    try {
      await setDriveSync(enabled);
      if (!enabled) await _sync.forget(SyncTarget.drive);
    } on DriveUnavailable catch (e) {
      DialogHelper.errorSnackBar(body: e.message);
    } catch (e) {
      DialogHelper.errorSnackBar(body: 'Could not change Drive sync: $e');
    } finally {
      if (mounted) setState(() => _changingDrive = false);
    }
  }

  Future<void> _disconnectServer() async {
    final confirmed = await Get.dialog<bool>(
      AlertDialog(
        title: const Text('Stop syncing with your server?'),
        content: const Text(
          'This phone signs out of the server. Your journal stays on this '
          'phone and on the server.',
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Get.back(result: true),
            child: const Text('Stop syncing'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _sync.disconnectServer();
  }

  void _openServerConnect({ServerSession? reconnect}) {
    Get.to(() => ServerConnectScreen(reconnect: reconnect));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sync'),
        backgroundColor: theme.colorScheme.surfaceContainerHighest,
        elevation: 2,
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
          color: theme.colorScheme.onSurfaceVariant,
          iconSize: 30.0,
        ),
        titleSpacing: 5,
      ),
      body: Obx(() {
        final status = _sync.status;
        final session = _sync.serverSession.value;
        final driveOn = userData.value.driveBackup;
        final failures = [
          for (final target in _sync.enabledTargets)
            ...?status[target]?.failures,
        ];
        return ListView(
          physics: const BouncingScrollPhysics(),
          children: [
            _SummaryTile(
              syncing: _sync.syncing.value,
              enabled: _sync.enabled,
              status: {
                for (final target in _sync.enabledTargets)
                  target: status[target],
              },
              onSyncNow: () => _sync.syncNow(interactive: true),
            ),
            if (failures.isNotEmpty)
              ListTile(
                leading: Icon(
                  Icons.error_outline,
                  color: theme.colorScheme.error,
                ),
                title: Text(
                  failures.length == 1
                      ? "1 file didn't sync"
                      : "${failures.length} files didn't sync",
                ),
                subtitle: const Text('Sync tries them again each time.'),
                onTap: () => DialogHelper.showFileFailures(
                  title: "Files that didn't sync",
                  message: 'Sync tries these again each time it runs.',
                  failures: failures,
                ),
              ),
            const Divider(),
            const _SectionTitle('Google Drive'),
            SwitchListTile(
              secondary: const Icon(Icons.add_to_drive_outlined),
              title: const Text('Sync with Google Drive'),
              subtitle: Text(
                driveOn
                    ? _targetLine(
                        status[SyncTarget.drive],
                        appData.value.backupEmail ?? 'Google Drive',
                      )
                    : 'Kept in a hidden app folder in your Drive. '
                          "Other apps can't see it.",
              ),
              value: driveOn,
              onChanged: _changingDrive ? null : _setDrive,
            ),
            if (status[SyncTarget.drive]?.error case final error? when driveOn)
              _ErrorLine(error),
            const Divider(),
            const _SectionTitle('Your own server'),
            if (session == null)
              if (AccountService.instance.linkedServer.value case final saved?)
                ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: Text('Reconnect to ${saved.url.host}'),
                  subtitle: Text(
                    'Saved on your account as ${saved.username}. Sign in '
                    'once on this phone to sync with it.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _openServerConnect,
                )
              else
                ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: const Text('Connect to a server'),
                  subtitle: const Text(
                    'End-to-end encrypted: the server stores your journal but '
                    "can't read it. You can run one with Docker.",
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _openServerConnect,
                )
            else ...[
              ListTile(
                leading: const Icon(Icons.dns_outlined),
                title: Text(session.url.host),
                subtitle: Text(
                  _targetLine(
                    status[SyncTarget.server],
                    'Signed in as ${session.username}',
                  ),
                ),
                trailing: PopupMenuButton<String>(
                  onSelected: (value) => switch (value) {
                    'check' => showServerCheck(session.url, session.token),
                    'signin' => _openServerConnect(reconnect: session),
                    _ => _disconnectServer(),
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'check',
                      child: Text('Check connection'),
                    ),
                    const PopupMenuItem(
                      value: 'signin',
                      child: Text('Sign in again'),
                    ),
                    // * A server account can't stop syncing to its own
                    // * server; it signs out instead.
                    if (!AccountService.instance.isServer)
                      const PopupMenuItem(
                        value: 'disconnect',
                        child: Text('Stop syncing'),
                      ),
                  ],
                ),
              ),
              if (status[SyncTarget.server]?.error case final error?)
                _ErrorLine(
                  error,
                  action: error.startsWith('Sign in')
                      ? TextButton(
                          onPressed: () =>
                              _openServerConnect(reconnect: session),
                          child: const Text('Sign in'),
                        )
                      : null,
                ),
            ],
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              child: Text(
                'Sync runs while the app is open: when it starts, a few '
                'seconds after you change something, and every 15 minutes. '
                'With both on, Drive and your server each get a full copy. '
                'A new phone gets your journal by turning sync on.',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        );
      }),
    );
  }

  String _targetLine(SyncTargetStatus? status, String fallback) {
    final last = status?.lastSyncAt;
    if (last == null) return fallback;
    return '$fallback · synced ${describeSyncTime(last)}';
  }
}

class _SummaryTile extends StatelessWidget {
  const _SummaryTile({
    required this.syncing,
    required this.enabled,
    required this.status,
    required this.onSyncNow,
  });

  final bool syncing;
  final bool enabled;
  final Map<SyncTarget, SyncTargetStatus?> status;
  final VoidCallback onSyncNow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final errors = status.values.where((s) => s?.error != null).length;
    final times = [
      for (final s in status.values)
        if (s?.lastSyncAt case final time?) time,
    ];
    final oldest = times.isEmpty
        ? null
        : times.reduce((a, b) => a.isBefore(b) ? a : b);

    final (IconData icon, String title, Color? color) = switch (()) {
      _ when !enabled => (Icons.cloud_off_outlined, 'Sync is off', null),
      _ when syncing => (Icons.sync, 'Syncing…', null),
      _ when errors > 0 => (
        Icons.sync_problem,
        'Sync needs attention',
        theme.colorScheme.error,
      ),
      _ when oldest == null => (Icons.cloud_queue, 'Not synced yet', null),
      _ => (
        Icons.cloud_done_outlined,
        'Synced ${describeSyncTime(oldest)}',
        null,
      ),
    };

    return ListTile(
      leading: syncing
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(icon, color: color),
      title: Text(title, style: theme.textTheme.titleMedium),
      subtitle: enabled
          ? null
          : const Text('Turn on Google Drive, your own server, or both.'),
      trailing: enabled
          ? FilledButton.tonal(
              onPressed: syncing ? null : onSyncNow,
              child: const Text('Sync now'),
            )
          : null,
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: Theme.of(context).colorScheme.primary,
      ),
    ),
  );
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine(this.message, {this.action});

  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(72, 0, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

/// Sign in to, or create an account on, a self-hosted server.
class ServerConnectScreen extends StatefulWidget {
  const ServerConnectScreen({
    super.key,
    this.reconnect,
    this.forAccount = false,
    this.startCreating = false,
  });

  /// Signing in again to this server and account.
  final ServerSession? reconnect;

  /// Signing in to the app itself with a server account, instead of a
  /// Chirp (Firebase) account. Otherwise the server is added for sync.
  final bool forAccount;

  final bool startCreating;

  @override
  State<ServerConnectScreen> createState() => _ServerConnectScreenState();
}

class _ServerConnectScreenState extends State<ServerConnectScreen> {
  final _form = GlobalKey<FormState>();

  /// The Chirp account's saved server, or the last server account used
  /// on this phone.
  late final _suggested = widget.reconnect == null
      ? AccountService.instance.suggestedServer
      : null;
  late final _url = TextEditingController(
    text: (widget.reconnect?.url ?? _suggested?.url)?.toString() ?? '',
  );
  late final _username = TextEditingController(
    text: widget.reconnect?.username ?? _suggested?.username ?? '',
  );
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _code = TextEditingController();
  final _name = TextEditingController();

  late bool _create = widget.startCreating;

  /// The Chirp account's email, when the server can use the same sign-in.
  late final String? _chirpEmail =
      widget.reconnect == null &&
          !widget.forAccount &&
          AccountService.instance.isFirebase
      ? FirebaseAuth.instance.currentUser?.email
      : null;
  late bool _useChirp = _chirpEmail != null;
  bool _chirpHasPassword = AccountService.instance.firebaseHasPassword;
  bool _busy = false;
  bool _hidePassword = true;
  ServerInfo? _info;
  ServerCheck? _check;
  bool _checking = false;
  String? _error;

  /// Checks the address typed in. Returns the result, or null when the
  /// address isn't valid.
  Future<ServerCheck?> _runCheck() async {
    final Uri url;
    try {
      url = parseServerUrl(_url.text);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
      return null;
    }
    setState(() {
      _checking = true;
      _error = null;
    });
    final check = await checkServer(url);
    if (mounted) {
      setState(() {
        _checking = false;
        _check = check;
        _info = check.info;
      });
    }
    return check;
  }

  @override
  void dispose() {
    for (final c in [_url, _username, _password, _confirm, _code, _name]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<bool> _confirmInsecure(Uri url) async =>
      await Get.dialog<bool>(
        AlertDialog(
          title: const Text('Not a secure connection'),
          content: Text(
            '${url.host} uses plain HTTP. Your journal stays encrypted, but '
            'someone on the network could take over your sign-in. Use '
            'https:// unless this is your home network.',
          ),
          actions: [
            TextButton(
              onPressed: () => Get.back(result: false),
              child: const Text('Go back'),
            ),
            TextButton(
              onPressed: () => Get.back(result: true),
              child: const Text('Connect anyway'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final Uri url;
    try {
      url = parseServerUrl(_url.text);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    if (isInsecureRemote(url) && !await _confirmInsecure(url)) return;

    // * Always check first, so a bad address fails with a clear reason.
    final check = await _runCheck();
    if (check == null || !check.reachable) return;
    final info = check.info!;

    setState(() {
      _busy = true;
      _error = null;
    });
    final client = ServerClient(url);
    try {
      if (_useChirp) {
        await _linkChirp(url);
        return;
      }
      if (widget.forAccount) {
        if (_create && !info.signupOpen) {
          throw ServerException(
            403,
            'signup_closed',
            'This server takes no new accounts. Sign in instead.',
          );
        }
        await AccountService.instance.signInToServer(
          url: url,
          email: _username.text.trim(),
          password: _password.text,
          deviceName: SyncService.instance.deviceName,
          create: _create,
          name: _name.text,
          signupCode: _code.text.trim(),
        );
        // * UserController opens the journal and shows the home screen.
        return;
      }
      if (_create && !info.signupOpen) {
        throw ServerException(
          403,
          'signup_closed',
          'This server takes no new accounts. Sign in instead.',
        );
      }
      final sync = SyncService.instance;
      final session = _create
          ? await client.register(
              username: _username.text.trim(),
              password: _password.text,
              deviceName: sync.deviceName,
              deviceId: SyncService.instance.deviceId,
              signupCode: _code.text.trim(),
            )
          : await _signInAgainOrLogin(client, sync.deviceName);
      await sync.connectServer(session);
      Get.back();
      DialogHelper.successSnackBar(
        body: 'Connected. Your journal is syncing to ${url.host}.',
      );
    } on ServerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on AccountException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = describeServerError(e, url));
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Signs in. When signing in again to a server linked to the Chirp
  /// account fails because the Chirp password changed meanwhile, moves the
  /// server to the Chirp password instead.
  Future<ServerSession> _signInAgainOrLogin(
    ServerClient client,
    String deviceName,
  ) async {
    try {
      return await client.login(
        username: _username.text.trim(),
        password: _password.text,
        deviceName: deviceName,
        deviceId: SyncService.instance.deviceId,
      );
    } on ServerException catch (e) {
      final old = widget.reconnect;
      if (e.code != 'bad_credentials' ||
          old == null ||
          old.authKey == null ||
          !AccountService.instance.isFirebase) {
        rethrow;
      }
      return AccountService.instance.reconnectLinkedServer(old, _password.text);
    }
  }

  /// Copies the Chirp account's sign-in to the server: checks the password
  /// with Firebase, then signs in to or creates the same account there.
  Future<void> _linkChirp(Uri url) async {
    final accounts = AccountService.instance;
    await accounts.verifyFirebasePassword(_password.text);
    final sync = SyncService.instance;
    final session = await accounts.linkServer(
      url: url,
      password: _password.text,
      deviceName: sync.deviceName,
      signupCode: _code.text.trim(),
    );
    await sync.connectServer(session);
    Get.back();
    DialogHelper.successSnackBar(
      body:
          'Connected as $_chirpEmail. Your journal is syncing to ${url.host}.',
    );
  }

  Future<void> _setChirpPassword() async {
    final password = await showSetPasswordDialog();
    if (password == null) return;
    try {
      await AccountService.instance.setFirebasePassword(password);
      if (mounted) setState(() => _chirpHasPassword = true);
      DialogHelper.successSnackBar(body: 'Password set.');
    } on AccountException catch (e) {
      DialogHelper.errorSnackBar(body: e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chirp = _useChirp;
    final creating = _create && !chirp;
    final needsCode = (creating || chirp) && (_info?.signupNeedsCode ?? false);
    final usernameLabel = widget.forAccount ? 'Email' : 'Username';
    Widget note(String text) => Card(
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          text,
          style: TextStyle(color: theme.colorScheme.onSecondaryContainer),
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.reconnect != null
              ? 'Sign in again'
              : widget.forAccount
              ? 'Use your own server'
              : 'Your server',
        ),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_chirpEmail != null) ...[
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('My Chirp account')),
                  ButtonSegment(value: false, label: Text('Different account')),
                ],
                selected: {_useChirp},
                onSelectionChanged: _busy
                    ? null
                    : (value) => setState(() => _useChirp = value.first),
              ),
              const SizedBox(height: 12),
            ],
            if (widget.reconnect == null && !chirp)
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Sign in')),
                  ButtonSegment(value: true, label: Text('Create account')),
                ],
                selected: {_create},
                onSelectionChanged: _busy
                    ? null
                    : (value) => setState(() => _create = value.first),
              ),
            if (chirp)
              note(
                'Uses $_chirpEmail and your Chirp password on the server: '
                "signs in if it has that account, or creates it if it "
                "doesn't. Your Chirp account stays in charge: change or "
                'reset the password there and the server follows.',
              ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _url,
              enabled: !_busy && widget.reconnect == null,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Server address',
                hintText: 'journal.example.com',
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'Enter the address' : null,
              onChanged: (_) {
                if (_check != null) setState(() => _check = null);
              },
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _busy || _checking ? null : _runCheck,
                icon: _checking
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.network_check),
                label: const Text('Check connection'),
              ),
            ),
            if (_check case final check?) ServerCheckCard(check),
            const SizedBox(height: 12),
            if (widget.forAccount && creating) ...[
              TextFormField(
                controller: _name,
                enabled: !_busy,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.name],
                decoration: const InputDecoration(
                  labelText: 'Name',
                  border: OutlineInputBorder(),
                ),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Enter your name' : null,
              ),
              const SizedBox(height: 12),
            ],
            if (!chirp) ...[
              TextFormField(
                controller: _username,
                enabled: !_busy && widget.reconnect == null,
                autocorrect: false,
                keyboardType: widget.forAccount
                    ? TextInputType.emailAddress
                    : TextInputType.text,
                autofillHints: [
                  widget.forAccount
                      ? AutofillHints.email
                      : AutofillHints.username,
                ],
                decoration: InputDecoration(
                  labelText: usernameLabel,
                  border: const OutlineInputBorder(),
                ),
                validator: (v) {
                  final text = (v ?? '').trim();
                  if (text.length < 3) return 'At least 3 characters';
                  if (!RegExp(r"^[A-Za-z0-9._@+'-]+$").hasMatch(text)) {
                    return "Letters, digits and . _ @ + ' - only";
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
            ],
            if (chirp && !_chirpHasPassword) ...[
              note(
                'You sign in to Chirp with Google, and a server needs a '
                'password. Set one for your Chirp account first; Google '
                'sign-in keeps working.',
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _busy ? null : _setChirpPassword,
                child: const Text('Set a password'),
              ),
            ] else
              TextFormField(
                controller: _password,
                enabled: !_busy,
                obscureText: _hidePassword,
                autofillHints: [
                  creating ? AutofillHints.newPassword : AutofillHints.password,
                ],
                decoration: InputDecoration(
                  labelText: chirp ? 'Your Chirp password' : 'Password',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _hidePassword ? Icons.visibility : Icons.visibility_off,
                    ),
                    onPressed: () =>
                        setState(() => _hidePassword = !_hidePassword),
                  ),
                ),
                validator: (v) {
                  if ((v ?? '').isEmpty) return 'Enter your password';
                  if (creating && v!.length < 10) {
                    return 'At least 10 characters';
                  }
                  return null;
                },
              ),
            if (creating) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _confirm,
                enabled: !_busy,
                obscureText: _hidePassword,
                decoration: const InputDecoration(
                  labelText: 'Password again',
                  border: OutlineInputBorder(),
                ),
                validator: (v) =>
                    v != _password.text ? "The passwords don't match" : null,
              ),
            ],
            if (needsCode) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _code,
                enabled: !_busy,
                decoration: InputDecoration(
                  labelText: 'Sign-up code',
                  helperText: chirp
                      ? 'Only needed if the server has no account for you yet.'
                      : 'Ask whoever runs the server.',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
            if (creating) ...[
              const SizedBox(height: 16),
              note(
                'Your password encrypts your journal, and there is no '
                'reset. If you forget it, the copy on the server can '
                "never be read again: not by you, and not by whoever "
                'runs the server.',
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy || (chirp && !_chirpHasPassword)
                  ? null
                  : _submit,
              child: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      chirp
                          ? 'Connect'
                          : creating
                          ? 'Create account'
                          : 'Sign in',
                    ),
            ),
            if (_busy)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Unlocking. This takes a few seconds on purpose.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Shows [checkServer]'s result for a linked server in a dialog.
Future<void> showServerCheck(Uri url, String token) async {
  await Get.dialog<void>(
    AlertDialog(
      title: const Text('Server connection'),
      content: FutureBuilder<ServerCheck>(
        future: checkServer(url, token: token),
        builder: (context, snapshot) => snapshot.hasData
            ? ServerCheckCard(snapshot.data!)
            : const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
      ),
      actions: [
        TextButton(onPressed: () => Get.back(), child: const Text('OK')),
      ],
    ),
  );
}

/// What [checkServer] found: reachable or not, and why.
class ServerCheckCard extends StatelessWidget {
  const ServerCheckCard(this.check, {super.key});

  final ServerCheck check;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget row(IconData icon, String text, {Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color ?? scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );

    final info = check.info;
    final signedIn = check.signedIn;
    final children = <Widget>[
      if (info == null)
        row(
          Icons.cloud_off,
          check.error ?? "Couldn't connect.",
          color: scheme.error,
        )
      else ...[
        row(
          Icons.check_circle,
          'Connected to ${check.url.host} '
          '(${check.latency!.inMilliseconds} ms)',
          color: Colors.green,
        ),
        row(
          Icons.dns_outlined,
          'Chirp Journal server ${check.version}, '
          '${info.mode == 'multi' ? 'several accounts' : 'one account'}',
        ),
        row(
          check.secure ? Icons.lock_outline : Icons.lock_open,
          check.secure
              ? 'HTTPS: the connection is encrypted'
              : 'Plain HTTP: fine at home, not over the internet',
          color: check.secure ? null : Colors.orange,
        ),
        if (signedIn != null)
          row(
            signedIn ? Icons.verified_user_outlined : Icons.key_off,
            signedIn
                ? 'Signed in: this phone can sync'
                : 'Signed out: sign in again to sync',
            color: signedIn ? null : scheme.error,
          )
        else
          row(
            Icons.person_add_alt,
            info.signupOpen
                ? (info.signupNeedsCode
                      ? 'Takes new accounts with a sign-up code'
                      : 'Takes new accounts')
                : 'Takes no new accounts: sign in with an existing one',
          ),
      ],
    ];
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      color: info == null
          ? scheme.errorContainer.withValues(alpha: 0.4)
          : scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}
