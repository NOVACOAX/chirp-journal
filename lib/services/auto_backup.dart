import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import 'package:chirp_journal/models/user_model.dart';
import 'package:chirp_journal/services/backup_restore.dart';
import 'package:chirp_journal/shared/variables.dart';

const _kRestorePromptKey = 'restore_prompt_shown';

// Fallback timer for long sessions; primary trigger is on app resume.
const _kBackupInterval = Duration(hours: 5);

// Minimum gap between two automatic backups (resume-triggered or timer).
const _kMinBackupGap = Duration(hours: 12);

class AutoBackupService extends GetxService with WidgetsBindingObserver {
  static AutoBackupService get instance => Get.find();

  final _storage = GetStorage();

  Timer? _backupTimer;
  // True once the first resumed event has passed (cold-start resume fires
  // before the overlay is ready, so we skip it for the background trigger).
  bool _coldStartResumeSeen = false;

  bool get _restorePromptShown =>
      _storage.read<bool>(_kRestorePromptKey) ?? false;

  void _markRestorePromptShown() => _storage.write(_kRestorePromptKey, true);

  void _clearRestorePromptShown() => _storage.write(_kRestorePromptKey, false);

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    ever(userData, _onUserDataChanged);
  }

  // ── Lifecycle ──────────────────────────────────────────────────────────────

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!_coldStartResumeSeen) {
        // First resumed fires during startup before the overlay exists; skip
        // the backup trigger but still mark the cold start as seen.
        _coldStartResumeSeen = true;
        return;
      }
      _maybeBackupOnResume();
    }
  }

  void _maybeBackupOnResume() {
    if (!userData.value.driveBackup) return;
    if (userData.value.id == null) return;

    final lastBackup = appData.value.lastDriveBackup;
    final now = DateTime.now();

    if (lastBackup == null || now.difference(lastBackup) >= _kMinBackupGap) {
      _whenOverlayReady(requestBackup);
    }
  }

  // ── userData changes ───────────────────────────────────────────────────────

  void _onUserDataChanged(UserModel user) {
    if (user.id != null) {
      if (user.driveBackup) {
        if (!_restorePromptShown) {
          _markRestorePromptShown();
          _whenOverlayReady(_showRestoreDialog);
        }
        _startPeriodicBackup();
      } else {
        _stopPeriodicBackup();
      }
    } else {
      _clearRestorePromptShown();
      _stopPeriodicBackup();
    }
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  /// Defers [fn] until GetX's overlay context is available, retrying every
  /// 300 ms. Safe to call at any point during startup.
  void _whenOverlayReady(VoidCallback fn) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (Get.overlayContext != null) {
        fn();
      } else {
        Future.delayed(
          const Duration(milliseconds: 300),
          () => _whenOverlayReady(fn),
        );
      }
    });
  }

  // ── Restore dialog ─────────────────────────────────────────────────────────

  void _showRestoreDialog() {
    final ctx = Get.context;
    if (ctx == null) return;

    showDialog<void>(
      context: ctx,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Restore from Drive?'),
        content: const Text(
          'You have Drive backup enabled. Would you like to restore your journal entries from Google Drive?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Skip'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              await requestRestore();
            },
            child: const Text('Restore'),
          ),
        ],
      ),
    );
  }

  // ── Periodic backup (fallback for long sessions) ───────────────────────────

  void _startPeriodicBackup() {
    if (_backupTimer?.isActive == true) return;
    _backupTimer?.cancel();
    _backupTimer = Timer.periodic(_kBackupInterval, (_) {
      if (userData.value.driveBackup) requestBackup();
    });
  }

  void _stopPeriodicBackup() {
    _backupTimer?.cancel();
    _backupTimer = null;
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopPeriodicBackup();
    super.onClose();
  }
}
