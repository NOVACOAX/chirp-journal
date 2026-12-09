import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chirp_journal/models/user_model.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/services/sync/journal_crypto.dart';
import 'package:chirp_journal/services/sync/server_client.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Where the signed-in account lives.
enum AccountKind {
  /// A Chirp account: Firebase Auth, with the profile in Firestore.
  firebase,

  /// An account on the user's own server, with no Firebase at all.
  server,
}

/// Whoever is signed in. [uid] names the journal's Hive box, so it must
/// stay the same for as long as the journal does.
@immutable
class AppAccount {
  const AppAccount(this.kind, this.uid, this.email);

  final AccountKind kind;
  final String uid;
  final String? email;

  @override
  bool operator ==(Object other) =>
      other is AppAccount && other.kind == kind && other.uid == uid;

  @override
  int get hashCode => Object.hash(kind, uid);
}

/// Something the user can act on, worded for them.
class AccountException implements Exception {
  AccountException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The profile a server account keeps on its server, sealed with the
/// journal key. Firebase accounts keep theirs in Firestore instead.
class ServerProfile {
  ServerProfile({
    required this.localId,
    this.userName,
    this.email,
    this.photo,
    this.driveBackup = false,
    this.backupMedia = true,
    this.chirpUid,
  });

  /// The journal box's id. A journal moved over from a Chirp account keeps
  /// its Firebase uid here.
  final String localId;
  final String? userName;
  final String? email;

  /// A small JPEG.
  final List<int>? photo;
  final bool driveBackup;
  final bool backupMedia;

  /// The Chirp (Firebase) account this server account is linked to, with
  /// the same email and password. Signing in to either signs in to both,
  /// and Chirp stays in charge. Null for server-only accounts.
  final String? chirpUid;

  ServerProfile copyWith({
    String? userName,
    List<int>? photo,
    bool removePhoto = false,
    bool? driveBackup,
    bool? backupMedia,
  }) => ServerProfile(
    localId: localId,
    userName: userName ?? this.userName,
    email: email,
    photo: removePhoto ? null : photo ?? this.photo,
    driveBackup: driveBackup ?? this.driveBackup,
    backupMedia: backupMedia ?? this.backupMedia,
    chirpUid: chirpUid,
  );

  Map<String, Object?> toJson() => {
    'v': 1,
    'localId': localId,
    'userName': userName,
    'email': email,
    if (photo != null) 'photo': base64.encode(photo!),
    'driveBackup': driveBackup,
    'backupMedia': backupMedia,
    if (chirpUid != null) 'chirpUid': chirpUid,
  };

  static ServerProfile? fromJson(Object? raw) {
    if (raw is! Map || raw['localId'] is! String) return null;
    final photo = raw['photo'];
    return ServerProfile(
      localId: raw['localId'] as String,
      userName: raw['userName'] as String?,
      email: raw['email'] as String?,
      photo: photo is String ? base64.decode(photo) : null,
      driveBackup: raw['driveBackup'] == true,
      backupMedia: raw['backupMedia'] != false,
      chirpUid: raw['chirpUid'] as String?,
    );
  }

  Future<String> seal(List<int> journalKey) async =>
      (await JournalCipher.fromJournalKey(
        journalKey,
      )).sealText(jsonEncode(toJson()));

  static Future<ServerProfile?> open(
    String? sealed,
    List<int> journalKey,
  ) async {
    if (sealed == null) return null;
    final cipher = await JournalCipher.fromJournalKey(journalKey);
    return fromJson(jsonDecode(await cipher.openText(sealed)));
  }
}

/// The server a Chirp account syncs with, as saved on its Firestore user
/// doc (`server`), so any phone signed in to the account can find it again.
/// Only the address and username: tokens and keys stay on the phone.
@immutable
class LinkedServer {
  const LinkedServer(this.url, this.username);

  final Uri url;
  final String username;

  Map<String, String> toJson() => {'url': '$url', 'username': username};

  static LinkedServer? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final url = Uri.tryParse('${raw['url']}');
    final username = raw['username'];
    if (url == null || !url.hasScheme || username is! String) return null;
    return LinkedServer(url, username);
  }

  @override
  bool operator ==(Object other) =>
      other is LinkedServer && other.url == url && other.username == username;

  @override
  int get hashCode => Object.hash(url, username);
}

/// Keeps track of who is signed in, with a Chirp (Firebase) account or an
/// account on the user's own server, and does the account work that
/// differs between the two.
///
/// A server account is stored as its profile (secure storage,
/// [_accountKey]) plus the server session, which is the same one sync uses
/// ([SyncService.readSession]).
class AccountService extends GetxService {
  static AccountService get instance => Get.find();

  static const _secure = FlutterSecureStorage();
  static const _accountKey = 'chirp_server_account';

  /// The last server account signed in to on this phone, kept after
  /// signing out so the sign-in screen can fill it in. Not secret.
  static const _lastServerKey = 'last_server_account';

  final account = Rxn<AppAccount>();

  /// The server saved on the Chirp account's Firestore doc, if any.
  final linkedServer = Rxn<LinkedServer>();

  /// What to fill in on the server sign-in screen: the Chirp account's
  /// server, or the server account last used on this phone.
  LinkedServer? get suggestedServer {
    if (isFirebase) return linkedServer.value;
    return LinkedServer.fromJson(GetStorage().read(_lastServerKey));
  }

  /// The server account's profile while one is signed in.
  final serverProfile = Rxn<ServerProfile>();

  StreamSubscription<User?>? _firebaseSub;

  String? get uid => account.value?.uid;
  bool get isServer => account.value?.kind == AccountKind.server;
  bool get isFirebase => account.value?.kind == AccountKind.firebase;

  Future<AccountService> init() async {
    try {
      final raw = await _secure.read(key: _accountKey);
      if (raw != null) {
        serverProfile.value = ServerProfile.fromJson(jsonDecode(raw));
      }
    } catch (e) {
      if (kDebugMode) print('Could not read the server account: $e');
    }
    _apply(FirebaseAuth.instance.currentUser);
    _firebaseSub = FirebaseAuth.instance.authStateChanges().listen(_apply);
    return this;
  }

  @override
  void onClose() {
    _firebaseSub?.cancel();
    super.onClose();
  }

  void _apply(User? user) {
    final profile = serverProfile.value;
    final next = user != null
        ? AppAccount(AccountKind.firebase, user.uid, user.email)
        : profile != null
        ? AppAccount(AccountKind.server, profile.localId, profile.email)
        : null;
    if (next != account.value) account.value = next;
  }

  // ── Firebase account details ─────────────────────────────────────────────

  List<String> get _providers => [
    for (final p in FirebaseAuth.instance.currentUser?.providerData ?? [])
      p.providerId,
  ];

  bool get firebaseHasPassword => _providers.contains('password');
  bool get firebaseHasGoogle => _providers.contains('google.com');

  /// Checks [password] against the Chirp account.
  Future<void> verifyFirebasePassword(String password) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user?.email == null) throw AccountException('Sign in again first.');
    try {
      await user!.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: user.email!, password: password),
      );
    } on FirebaseAuthException catch (e) {
      throw AccountException(switch (e.code) {
        'wrong-password' || 'invalid-credential' => "That's not your password.",
        'too-many-requests' => 'Too many tries. Wait a few minutes.',
        _ => e.message ?? 'Could not check your password.',
      });
    }
  }

  /// Gives a Google-only Chirp account a password, so the same email and
  /// password can sign in to a server too.
  Future<void> setFirebasePassword(String password) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user?.email == null) throw AccountException('Sign in again first.');
    try {
      await user!.linkWithCredential(
        EmailAuthProvider.credential(email: user.email!, password: password),
      );
      await user.reload();
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login') {
        throw AccountException(
          'For safety, sign out and in again with Google, then try again.',
        );
      }
      throw AccountException(e.message ?? 'Could not set the password.');
    }
  }

  // ── Linking a server to a Chirp account ──────────────────────────────────

  /// Signs in to the server at [url] with the Chirp account's email and
  /// [password], creating the server account if there isn't one. The
  /// password must already be checked against Firebase.
  Future<ServerSession> linkServer({
    required Uri url,
    required String password,
    required String deviceName,
    String? signupCode,
  }) async {
    final email = FirebaseAuth.instance.currentUser?.email;
    if (email == null) throw AccountException('Sign in again first.');
    final client = ServerClient(url);
    try {
      try {
        return await client.login(
          username: email,
          password: password,
          deviceName: deviceName,
          deviceId: SyncService.instance.deviceId,
        );
      } on ServerException catch (e) {
        if (e.code != 'bad_credentials') rethrow;
      }
      try {
        return await client.register(
          username: email,
          password: password,
          deviceName: deviceName,
          deviceId: SyncService.instance.deviceId,
          signupCode: signupCode,
        );
      } on ServerException catch (e) {
        if (e.code == 'username_taken') {
          throw AccountException(
            '$email already has an account on this server, with a '
            'different password. Use "Different account" to sign in with '
            'that password.',
          );
        }
        if (e.code == 'signup_closed') {
          throw AccountException(
            "This server isn't taking new accounts, and none matches "
            '$email with this password.',
          );
        }
        rethrow;
      }
    } finally {
      client.close();
    }
  }

  /// The Chirp account [uid] signed in with [email] and [password]: keep
  /// its server in step, or sign in to the server saved on the account
  /// (Firestore) when this phone has no session for it yet. Never throws.
  Future<void> chirpSignedInWithPassword(
    String uid,
    String email,
    String password,
  ) async {
    try {
      if (await SyncService.readSession(uid) != null) {
        await keepServerPassword(uid, password);
        return;
      }
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get();
      final linked = LinkedServer.fromJson(doc.data()?['server']);
      if (linked == null ||
          linked.username.toLowerCase() != email.trim().toLowerCase()) {
        return;
      }
      final client = ServerClient(linked.url);
      final ServerSession session;
      try {
        session = await client.login(
          username: linked.username,
          password: password,
          deviceName: SyncService.instance.deviceName,
          deviceId: SyncService.instance.deviceId,
        );
      } finally {
        client.close();
      }
      await SyncService.instance.sessionUpdated(uid, session);
    } catch (e) {
      // * Offline, or the server has an older password: Sync settings
      // * offers to sign in again, filled in from the saved server.
      if (kDebugMode) print('Could not sign in to the linked server: $e');
    }
  }

  /// Saves the server a Chirp account syncs with on its Firestore doc, and
  /// when it uses the same email, marks the server account as linked so
  /// signing in there signs in to Chirp too.
  Future<void> rememberServer(String uid, ServerSession session) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != uid) return;
    final linked = LinkedServer(session.url, session.username);
    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).update({
        'server': linked.toJson(),
      });
      linkedServer.value = linked;
    } catch (e) {
      if (kDebugMode) print('Could not save the server on the account: $e');
    }
    if (!session.isFor(user.email)) return;
    try {
      await _putProfile(
        session,
        ServerProfile(
          localId: uid,
          userName: userData.value.userName ?? user.displayName,
          email: user.email,
          driveBackup: userData.value.driveBackup,
          backupMedia: userData.value.backupMedia,
          chirpUid: uid,
        ),
      );
    } catch (e) {
      if (kDebugMode) print('Could not mark the server account linked: $e');
    }
  }

  /// The Chirp account stopped syncing with its server.
  Future<void> forgetServer(String uid) async {
    linkedServer.value = null;
    if (FirebaseAuth.instance.currentUser?.uid != uid) return;
    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).update({
        'server': FieldValue.delete(),
      });
    } catch (e) {
      if (kDebugMode) print('Could not remove the server from the account: $e');
    }
  }

  /// Keeps the server's password the same as the Chirp account's.
  ///
  /// Call after [password] worked with Firebase. When the server linked
  /// with the same email now answers to a different password (it was
  /// changed or reset in Firebase), re-keys the server to [password].
  /// Never throws: the next sign-in tries again.
  Future<void> keepServerPassword(String uid, String password) async {
    try {
      final email = FirebaseAuth.instance.currentUser?.email;
      final session = await SyncService.readSession(uid);
      if (session == null || !session.isFor(email)) return;
      final old = session.authKey, kdf = session.kdf;
      if (old == null || kdf == null) return;
      final keys = await derivePasswordKeys(password, kdf);
      if (listEquals(keys.authKey, old)) return;
      final client = ServerClient(session.url, token: session.token);
      try {
        final updated = await _rekey(client, session, password);
        await SyncService.instance.sessionUpdated(uid, updated);
      } finally {
        client.close();
      }
    } catch (e) {
      if (kDebugMode) print('Could not update the server password: $e');
    }
  }

  /// Moves the server [session] to [password], signing in again with the
  /// kept auth key first if the server has dropped the session.
  Future<ServerSession> _rekey(
    ServerClient client,
    ServerSession session,
    String password,
  ) async {
    try {
      return await client.changePassword(
        session,
        currentAuthKey: session.authKey!,
        newPassword: password,
      );
    } on ServerException catch (e) {
      if (e.status != 401) rethrow;
      final fresh = await client.loginWithAuthKey(
        session,
        deviceName: SyncService.instance.deviceName,
        deviceId: SyncService.instance.deviceId,
      );
      return client.changePassword(
        fresh,
        currentAuthKey: session.authKey!,
        newPassword: password,
      );
    }
  }

  /// "Sign in again" for a server linked to the Chirp account, when its
  /// password no longer works there: the Chirp password changed while the
  /// server had signed this phone out. Checks [password] with Chirp, then
  /// signs in with the auth key this phone kept and moves the server to
  /// [password].
  Future<ServerSession> reconnectLinkedServer(
    ServerSession old,
    String password,
  ) async {
    final email = FirebaseAuth.instance.currentUser?.email;
    if (!isFirebase || !old.isFor(email) || old.authKey == null) {
      throw AccountException("That's not the password for this server.");
    }
    await verifyFirebasePassword(password);
    final client = ServerClient(old.url);
    try {
      return await _rekey(client, old, password);
    } on ServerException catch (e) {
      throw AccountException(
        e.code == 'bad_credentials'
            ? 'The server no longer knows this phone. Sign in there with '
                  'the password you last used for it.'
            : e.message,
      );
    } finally {
      client.close();
    }
  }

  /// Moves a Chirp account onto its linked server for good: the profile
  /// goes to the server, the Firebase account is deleted, and the app
  /// carries on with the same journal, signed in to the server.
  ///
  /// [deleteFirebase] deletes the Firebase account (the `deleteAccount`
  /// Cloud Function) and returns whether it worked.
  Future<void> disconnectFirebase({
    required String password,
    required UserModel profile,
    required Future<bool> Function() deleteFirebase,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    final uid = user?.uid;
    if (user == null || uid == null) throw AccountException('Sign in again.');
    if (!firebaseHasPassword) {
      throw AccountException('Set a password for your account first.');
    }
    await verifyFirebasePassword(password);
    await keepServerPassword(uid, password);
    final session = await SyncService.readSession(uid);
    if (session == null || !session.isFor(user.email)) {
      throw AccountException(
        'First connect your server with this email and password: '
        'Settings → Sync → Your server.',
      );
    }
    final kdf = session.kdf;
    if (kdf == null ||
        !listEquals(
          (await derivePasswordKeys(password, kdf)).authKey,
          session.authKey,
        )) {
      throw AccountException(
        'Your server account uses a different password. Sign in to the '
        'server again from Sync settings with this password.',
      );
    }

    // * Everything must be on the server before Firebase goes.
    final sync = SyncService.instance;
    await sync.syncNow(interactive: true);
    final error = sync.status[SyncTarget.server]?.error;
    if (error != null) {
      throw AccountException("Couldn't finish syncing to your server: $error");
    }

    final serverProfile = ServerProfile(
      localId: uid,
      userName: profile.userName ?? user.displayName,
      email: user.email,
      photo: await _download(profile.displayPicture),
      driveBackup: profile.driveBackup,
      backupMedia: profile.backupMedia,
    );
    await _putProfile(session, serverProfile);

    if (!await deleteFirebase()) {
      throw AccountException(
        "Couldn't delete your Chirp account, so nothing changed. "
        'Try again later.',
      );
    }
    await _storeProfile(serverProfile);
    await FirebaseAuth.instance.signOut();
    _apply(null);
  }

  Future<List<int>?> _download(String? url) async {
    if (url == null || !url.startsWith('http')) return null;
    try {
      final res = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) return null;
      return await _shrink(res.bodyBytes);
    } catch (_) {
      return null;
    }
  }

  // ── Server accounts ──────────────────────────────────────────────────────

  /// Signs in to (or, with [create], creates) an account on the server at
  /// [url] and makes it the app's account.
  Future<void> signInToServer({
    required Uri url,
    required String email,
    required String password,
    required String deviceName,
    bool create = false,
    String? name,
    String? signupCode,
  }) async {
    final client = ServerClient(url);
    final ServerSession session;
    try {
      session = create
          ? await client.register(
              username: email.trim(),
              password: password,
              deviceName: deviceName,
              deviceId: SyncService.instance.deviceId,
              signupCode: signupCode,
            )
          : await client.login(
              username: email.trim(),
              password: password,
              deviceName: deviceName,
              deviceId: SyncService.instance.deviceId,
            );
    } finally {
      client.close();
    }

    ServerProfile? profile;
    if (!create) {
      final reader = _client(session);
      try {
        profile = await ServerProfile.open(
          await reader.profile(),
          session.journalKey,
        );
      } finally {
        reader.close();
      }
    }
    await GetStorage().write(
      _lastServerKey,
      LinkedServer(url, session.username).toJson(),
    );

    // * A server account linked to a Chirp account signs in to both, with
    // * Chirp in charge. Accounts linked before links were recorded have no
    // * profile, so those try Chirp too.
    if (!create && (profile == null || profile.chirpUid != null)) {
      if (await _signInToChirp(email.trim(), password, session, profile)) {
        return;
      }
    }
    if (profile == null) {
      profile = ServerProfile(
        localId: 'srv-${base64Url.encode(randomBytes(12))}',
        userName: name?.trim().isNotEmpty == true ? name!.trim() : null,
        email: session.username,
      );
      await _putProfile(session, profile);
    }
    await SyncService.writeSession(profile.localId, session);
    await _storeProfile(profile);
    _apply(FirebaseAuth.instance.currentUser);
  }

  /// Signs in to Chirp with the server account's email and password, and
  /// hands the server session to it. Returns false when there's no such
  /// Chirp account, so the server account is used on its own.
  Future<bool> _signInToChirp(
    String email,
    String password,
    ServerSession session,
    ServerProfile? profile,
  ) async {
    final UserCredential credential;
    try {
      credential = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      if (profile?.chirpUid == null) return false;
      // * Linked, but Chirp takes another password: Chirp's was changed or
      // * reset, and Chirp has the final say.
      throw AccountException(
        e.code == 'invalid-credential' || e.code == 'wrong-password'
            ? 'This account is linked to your Chirp account, whose password '
                  'has changed. Sign in with Login above using your Chirp '
                  'password; your server will follow.'
            : e.message ?? 'Could not sign in to your Chirp account.',
      );
    }
    final uid = credential.user!.uid;
    await SyncService.writeSession(uid, session);
    _apply(credential.user);
    await SyncService.instance.sessionUpdated(uid, session);
    // * Save the server on the Chirp account if it isn't yet.
    unawaited(rememberServer(uid, session));
    return true;
  }

  /// Signs out of the server account. The journal stays on the phone.
  Future<void> signOutOfServer() async {
    final profile = serverProfile.value;
    if (profile == null) return;
    final session = await SyncService.readSession(profile.localId);
    if (session != null) {
      final client = _client(session);
      try {
        await client.logout().timeout(const Duration(seconds: 10));
      } catch (_) {
        // * Offline: the session just stays unused on the server.
      } finally {
        client.close();
      }
    }
    await SyncService.deleteSession(profile.localId);
    await _secure.delete(key: _accountKey);
    serverProfile.value = null;
    _apply(FirebaseAuth.instance.currentUser);
  }

  /// The signed-in server account's profile as a [UserModel], for the rest
  /// of the app. Photos are cached as a file.
  Future<UserModel> serverUserModel() async {
    final profile = serverProfile.value;
    if (profile == null) return UserModel();
    return UserModel(
      id: profile.localId,
      userName: profile.userName,
      email: profile.email,
      displayPicture: await _photoFile(profile),
      driveBackup: profile.driveBackup,
      backupMedia: profile.backupMedia,
    );
  }

  /// Fetches the profile from the server, in case another phone changed
  /// it. Returns whether it changed.
  Future<bool> refreshServerProfile() async {
    final current = serverProfile.value;
    if (current == null) return false;
    final session = await SyncService.readSession(current.localId);
    if (session == null) return false;
    final client = _client(session);
    try {
      final remote = await ServerProfile.open(
        await client.profile(),
        session.journalKey,
      );
      if (remote == null || remote.localId != current.localId) return false;
      if (jsonEncode(remote.toJson()) == jsonEncode(current.toJson())) {
        return false;
      }
      await _storeProfile(remote);
      return true;
    } catch (e) {
      if (kDebugMode) print('Could not refresh the server profile: $e');
      return false;
    } finally {
      client.close();
    }
  }

  /// Saves profile changes to the server (and this phone).
  Future<void> updateServerProfile({
    String? userName,
    File? photo,
    bool removePhoto = false,
    bool? driveBackup,
    bool? backupMedia,
  }) async {
    final current = serverProfile.value;
    if (current == null) throw AccountException('Sign in again.');
    final next = current.copyWith(
      userName: userName,
      photo: photo == null ? null : await _shrink(await photo.readAsBytes()),
      removePhoto: removePhoto,
      driveBackup: driveBackup,
      backupMedia: backupMedia,
    );
    // * Saved here first, so the change survives being offline. The
    // * server gets it now, or with the next change.
    await _storeProfile(next);
    final session = await SyncService.readSession(next.localId);
    if (session == null) return;
    try {
      await _putProfile(session, next);
    } catch (e) {
      if (kDebugMode) print('Profile saved on this phone only: $e');
    }
  }

  /// Changes the server account's password. The journal key stays the
  /// same, so nothing is re-encrypted.
  Future<void> changeServerPassword(String current, String next) async {
    final profile = serverProfile.value;
    final session = profile == null
        ? null
        : await SyncService.readSession(profile.localId);
    if (profile == null || session == null) {
      throw AccountException('Sign in again.');
    }
    final client = _client(session);
    try {
      final kdf = await client.params(session.username);
      final keys = await derivePasswordKeys(current, kdf);
      final updated = await client.changePassword(
        session,
        currentAuthKey: keys.authKey,
        newPassword: next,
      );
      await SyncService.instance.sessionUpdated(profile.localId, updated);
    } on ServerException catch (e) {
      throw AccountException(
        e.code == 'bad_credentials' ? "That's not your password." : e.message,
      );
    } finally {
      client.close();
    }
  }

  /// Deletes the server account and everything on the server, then signs
  /// out. The phone keeps its journal until the user removes the app.
  Future<void> deleteServerAccount(String password) async {
    final profile = serverProfile.value;
    final session = profile == null
        ? null
        : await SyncService.readSession(profile.localId);
    if (profile == null || session == null) {
      throw AccountException('Sign in again.');
    }
    final client = _client(session);
    try {
      final kdf = await client.params(session.username);
      final keys = await derivePasswordKeys(password, kdf);
      await client.deleteAccount(keys.authKey);
    } on ServerException catch (e) {
      throw AccountException(
        e.code == 'bad_credentials' ? "That's not your password." : e.message,
      );
    } finally {
      client.close();
    }
    await SyncService.deleteSession(profile.localId);
    await _secure.delete(key: _accountKey);
    serverProfile.value = null;
    _apply(FirebaseAuth.instance.currentUser);
  }

  ServerClient _client(ServerSession session) =>
      ServerClient(session.url, token: session.token);

  Future<void> _putProfile(ServerSession session, ServerProfile profile) async {
    final client = _client(session);
    try {
      await client.putProfile(await profile.seal(session.journalKey));
    } finally {
      client.close();
    }
  }

  Future<void> _storeProfile(ServerProfile profile) async {
    await _secure.write(key: _accountKey, value: jsonEncode(profile.toJson()));
    serverProfile.value = profile;
  }

  /// Writes the profile photo next to the app's files, named by content
  /// so a new photo never shows a cached old one.
  Future<String?> _photoFile(ServerProfile profile) async {
    final photo = profile.photo;
    if (photo == null) return null;
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/profile',
    );
    final name =
        '${profile.localId}-${md5.convert(photo).toString().substring(0, 12)}.jpg';
    final file = File('${dir.path}/$name');
    if (!await file.exists()) {
      await dir.create(recursive: true);
      await for (final old in dir.list()) {
        if (old.path.contains(profile.localId)) await old.delete();
      }
      await file.writeAsBytes(photo, flush: true);
    }
    return file.path;
  }

  /// A profile photo small enough to keep inside the profile.
  static Future<List<int>> _shrink(List<int> bytes) async {
    try {
      return await FlutterImageCompress.compressWithList(
        Uint8List.fromList(bytes),
        minWidth: 512,
        minHeight: 512,
        quality: 80,
      );
    } catch (_) {
      if (bytes.length > 700 * 1024) {
        throw AccountException('That photo is too big. Pick a smaller one.');
      }
      return bytes;
    }
  }
}
