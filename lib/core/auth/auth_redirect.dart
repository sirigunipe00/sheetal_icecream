import 'package:flutter/foundation.dart';

/// Deep-link / redirect used by Supabase Auth (email verify + password reset).
///
/// Add this exact URL in Supabase Dashboard → Authentication → URL Configuration
/// → Redirect URLs:
///   sheetal://login-callback
class AuthRedirect {
  const AuthRedirect._();

  static const mobileScheme = 'sheetal://login-callback';

  static String get url {
    if (kIsWeb) {
      return '${Uri.base.origin}/login-callback';
    }
    return mobileScheme;
  }
}

/// Prevents the "Set new password" screen from reopening after a successful
/// reset / sign-in (Supabase can re-emit [AuthChangeEvent.passwordRecovery]).
class PasswordRecoveryGate {
  PasswordRecoveryGate._();

  static bool handled = false;

  static bool get shouldOpenReset => !handled;

  static void markHandled() => handled = true;

  static void clear() => handled = false;
}
