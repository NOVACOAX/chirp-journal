import 'package:chirp_journal/services/vault/vault_media.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

/// Shows a ring while the vault media at [path] is still being decrypted
/// (asking for it first, so a video is decrypted now), then [builder].
/// Media outside the vault goes straight to [builder].
class VaultMediaGate extends StatefulWidget {
  const VaultMediaGate({
    super.key,
    required this.path,
    required this.builder,
    this.spinnerSize = 32,
  });

  final String path;
  final WidgetBuilder builder;
  final double spinnerSize;

  @override
  State<VaultMediaGate> createState() => _VaultMediaGateState();
}

class _VaultMediaGateState extends State<VaultMediaGate> {
  bool _waiting = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void didUpdateWidget(VaultMediaGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) _check();
  }

  void _check() {
    final path = widget.path;
    final name = p.basename(path);
    _waiting = VaultMediaQueue.isPending(name);
    if (!_waiting) return;
    VaultMediaQueue.ready(name).then((_) {
      if (mounted && widget.path == path) setState(() => _waiting = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_waiting) return widget.builder(context);
    return Center(
      child: SizedBox(
        width: widget.spinnerSize,
        height: widget.spinnerSize,
        child: const CircularProgressIndicator(),
      ),
    );
  }
}
