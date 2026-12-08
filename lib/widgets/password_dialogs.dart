import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Asks for a new password twice. Returns it, or null when cancelled.
Future<String?> showSetPasswordDialog({
  String title = 'Set a password',
  String? message,
}) => Get.dialog<String>(
  _PasswordDialog(title: title, message: message, confirm: true),
);

/// Asks for the current password before something that needs it. Returns
/// it, or null when cancelled.
Future<String?> showPasswordPrompt({
  required String title,
  required String message,
  required String action,
  bool destructive = false,
}) => Get.dialog<String>(
  _PasswordDialog(
    title: title,
    message: message,
    action: action,
    destructive: destructive,
  ),
);

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({
    required this.title,
    this.message,
    this.confirm = false,
    this.action = 'Save',
    this.destructive = false,
  });

  final String title;
  final String? message;
  final bool confirm;
  final String action;
  final bool destructive;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _again = TextEditingController();
  bool _hide = true;

  @override
  void dispose() {
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  void _done() {
    if (_form.currentState?.validate() ?? false) {
      Get.back(result: _password.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(widget.title),
      content: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.message != null) ...[
                Text(widget.message!),
                const SizedBox(height: 16),
              ],
              TextFormField(
                controller: _password,
                autofocus: true,
                obscureText: _hide,
                autofillHints: [
                  widget.confirm
                      ? AutofillHints.newPassword
                      : AutofillHints.password,
                ],
                decoration: InputDecoration(
                  labelText: widget.confirm ? 'New password' : 'Password',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(_hide ? Icons.visibility : Icons.visibility_off),
                    onPressed: () => setState(() => _hide = !_hide),
                  ),
                ),
                validator: (v) {
                  if ((v ?? '').isEmpty) return 'Enter a password';
                  if (widget.confirm && v!.length < 10) {
                    return 'At least 10 characters';
                  }
                  return null;
                },
                onFieldSubmitted: widget.confirm ? null : (_) => _done(),
              ),
              if (widget.confirm) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _again,
                  obscureText: _hide,
                  decoration: const InputDecoration(
                    labelText: 'Password again',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) =>
                      v != _password.text ? "The passwords don't match" : null,
                  onFieldSubmitted: (_) => _done(),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Get.back(), child: const Text('Cancel')),
        TextButton(
          onPressed: _done,
          style: widget.destructive
              ? TextButton.styleFrom(foregroundColor: scheme.error)
              : null,
          child: Text(widget.action),
        ),
      ],
    );
  }
}
