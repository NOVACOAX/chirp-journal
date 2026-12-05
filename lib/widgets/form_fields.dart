import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/services/functions.dart';

TextFormField userNameFormField(
    {controller,
    required String label,
    String? initialValue,
    bool isEditing = false}) {
  if (initialValue != null) controller.text = initialValue;
  return TextFormField(
    decoration: InputDecoration(
      filled: false,
      labelText: label,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
    ),
    keyboardType: TextInputType.name,
    autofillHints: const [AutofillHints.name],
    controller: controller,
    validator: (val) =>
        AppFunctions().validateName(value: val, isEditing: isEditing),
    textInputAction: TextInputAction.done,
    autovalidateMode: AutovalidateMode.onUserInteraction,
  );
}

TextFormField emailFormField(
    {controller,
    required String label,
    String? initialValue,
    bool readOnly = false}) {
  if (initialValue != null) controller.text = initialValue;
  return TextFormField(
    decoration: InputDecoration(
      filled: false,
      labelText: label,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
    ),
    keyboardType: TextInputType.emailAddress,
    readOnly: readOnly,
    autofillHints: const [AutofillHints.email],
    controller: controller,
    validator: (val) => AppFunctions().validateEmail(value: val),
    textInputAction: TextInputAction.done,
    autovalidateMode: AutovalidateMode.onUserInteraction,
  );
}

class PasswordFormField extends StatefulWidget {
  final String label;
  final TextEditingController controller;
  final bool isEditing;

  const PasswordFormField(
      {super.key,
      required this.label,
      required this.controller,
      this.isEditing = false});

  @override
  State<PasswordFormField> createState() => _PasswordFormFieldState();
}

class _PasswordFormFieldState extends State<PasswordFormField> {
  late bool isVisible = false;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      decoration: InputDecoration(
        suffixIcon: IconButton(
          onPressed: () {
            setState(() => isVisible = !isVisible);
          },
          icon: isVisible
              ? Icon(
                  Icons.visibility,
                  color: Get.theme.colorScheme.onSurface,
                )
              : Icon(
                  Icons.visibility_off,
                  color: Get.theme.colorScheme.onSurfaceVariant,
                ),
        ),
        filled: false,
        labelText: widget.label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      obscureText: !isVisible,
      keyboardType: TextInputType.text,
      autofillHints: const [AutofillHints.password],
      controller: widget.controller,
      validator: (val) => AppFunctions().validatePassword(
        value: val,
        isEditing: widget.isEditing,
      ),
      textInputAction: TextInputAction.done,
      autovalidateMode: AutovalidateMode.onUserInteraction,
    );
  }
}

class ConfirmPasswordFormField extends StatefulWidget {
  final String label;
  final TextEditingController controller;
  final TextEditingController password;
  final bool isEditing;

  const ConfirmPasswordFormField(
      {super.key,
      required this.label,
      required this.controller,
      required this.password,
      this.isEditing = false});

  @override
  State<ConfirmPasswordFormField> createState() => _ConfirmPasswordFormField();
}

class _ConfirmPasswordFormField extends State<ConfirmPasswordFormField> {
  late bool isVisible = false;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      decoration: InputDecoration(
        suffixIcon: IconButton(
          onPressed: () {
            setState(() => isVisible = !isVisible);
          },
          icon: isVisible
              ? Icon(
                  Icons.visibility,
                  color: Get.theme.colorScheme.onSurface,
                )
              : Icon(
                  Icons.visibility_off,
                  color: Get.theme.colorScheme.onSurfaceVariant,
                ),
        ),
        filled: false,
        labelText: widget.label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      obscureText: !isVisible,
      keyboardType: TextInputType.text,
      autofillHints: const [AutofillHints.password],
      controller: widget.controller,
      validator: (val) => AppFunctions().validateConfirmPassword(
        value: val,
        password: widget.password.text,
        isEditing: widget.isEditing,
      ),
      textInputAction: TextInputAction.done,
      autovalidateMode: AutovalidateMode.onUserInteraction,
    );
  }
}
