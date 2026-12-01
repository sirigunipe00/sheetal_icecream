import 'package:flutter/material.dart';
import 'package:sheetal_icecream/features/auth/presentation/auth_screen.dart';

/// Compatibility wrapper that opens the full-screen [AuthScreen]
/// instead of a modal bottom sheet.
class AuthBottomSheet {
  const AuthBottomSheet._();

  static Future<bool?> show(
    BuildContext context, {
    VoidCallback? onSuccess,
    String? title,
    String? subtitle,
  }) {
    return AuthScreen.show(
      context,
      onSuccess: onSuccess,
      title: title,
      subtitle: subtitle,
    );
  }

  static Future<bool> requireAuth(
    BuildContext context, {
    required VoidCallback onAuthenticated,
    String? title,
    String? subtitle,
  }) {
    return AuthScreen.requireAuth(
      context,
      onAuthenticated: onAuthenticated,
      title: title,
      subtitle: subtitle,
    );
  }
}
