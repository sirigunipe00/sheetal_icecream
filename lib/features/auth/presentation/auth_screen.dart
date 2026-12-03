import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sheetal_icecream/core/auth/auth_redirect.dart';
import 'package:sheetal_icecream/core/network/supabase_retry.dart';
import 'package:sheetal_icecream/core/theme/app_colors.dart';
import 'package:sheetal_icecream/core/widgets/ice_cream_loader.dart';
import 'package:sheetal_icecream/services/supabase_service.dart';

enum AuthMode { signIn, signUp, forgotPassword, resetPassword }

/// Full-screen Login & Register page with animated Sheetal ice cream backdrop.
class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    this.onSuccess,
    this.title,
    this.subtitle,
    this.initialMode = AuthMode.signIn,
  });

  final VoidCallback? onSuccess;
  final String? title;
  final String? subtitle;
  final AuthMode initialMode;

  static Future<bool?> show(
    BuildContext context, {
    VoidCallback? onSuccess,
    String? title,
    String? subtitle,
    AuthMode initialMode = AuthMode.signIn,
  }) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => AuthScreen(
          onSuccess: onSuccess,
          title: title,
          subtitle: subtitle,
          initialMode: initialMode,
        ),
      ),
    );
  }

  static Future<bool> requireAuth(
    BuildContext context, {
    required VoidCallback onAuthenticated,
    String? title,
    String? subtitle,
  }) async {
    if (SupabaseService.instance.isSignedIn) {
      onAuthenticated();
      return true;
    }
    final res = await show(
      context,
      onSuccess: onAuthenticated,
      title: title,
      subtitle: subtitle,
    );
    return res == true;
  }

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen>
    with SingleTickerProviderStateMixin {
  late AuthMode _mode;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _loading = false;
  String? _errorMessage;
  String? _infoMessage;
  StreamSubscription<AuthState>? _authSub;

  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  late final AnimationController _bgAnim;

  bool get _isSignUp => _mode == AuthMode.signUp;
  bool get _isForgot => _mode == AuthMode.forgotPassword;
  bool get _isReset => _mode == AuthMode.resetPassword;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _bgAnim = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 26),
    )..repeat();
    if (SupabaseGate.ready) {
      _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((data) {
        if (!mounted) return;
        if (data.event == AuthChangeEvent.passwordRecovery &&
            PasswordRecoveryGate.shouldOpenReset) {
          setState(() {
            _mode = AuthMode.resetPassword;
            _errorMessage = null;
            _infoMessage =
                'Choose a new password for your Sheetal account.';
            _passwordCtrl.clear();
            _confirmCtrl.clear();
          });
        }
      });
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _bgAnim.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  void _setMode(AuthMode mode) {
    setState(() {
      _mode = mode;
      _errorMessage = null;
      _infoMessage = null;
      _loading = false;
    });
  }

  bool _validEmail(String email) {
    final value = email.trim();
    return RegExp(
      r'^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$',
    ).hasMatch(value);
  }

  /// Indian mobile: 10 digits, optional +91 / 0 prefix.
  bool _validPhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 10) {
      return RegExp(r'^[6-9]\d{9}$').hasMatch(digits);
    }
    if (digits.length == 12 && digits.startsWith('91')) {
      return RegExp(r'^91[6-9]\d{9}$').hasMatch(digits);
    }
    return false;
  }

  String _normalizedPhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 12 && digits.startsWith('91')) {
      return digits.substring(2);
    }
    if (digits.length == 11 && digits.startsWith('0')) {
      return digits.substring(1);
    }
    return digits;
  }

  Future<void> _submit() async {
    if (_isForgot) {
      await _sendResetEmail();
      return;
    }
    if (_isReset) {
      await _saveNewPassword();
      return;
    }

    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    final confirm = _confirmCtrl.text;
    final name = _nameCtrl.text.trim();
    final phone = _normalizedPhone(_phoneCtrl.text);

    if (!_validEmail(email)) {
      setState(() => _errorMessage = 'Please enter a valid email address');
      return;
    }
    if (password.length < 6) {
      setState(() => _errorMessage = 'Password must be at least 6 characters');
      return;
    }

    if (_isSignUp) {
      if (name.isEmpty) {
        setState(() => _errorMessage = 'Please enter your name');
        return;
      }
      if (!_validPhone(_phoneCtrl.text)) {
        setState(
          () => _errorMessage =
              'Enter a valid 10-digit mobile number',
        );
        return;
      }
      if (confirm != password) {
        setState(() => _errorMessage = 'Passwords do not match');
        return;
      }
    }

    setState(() {
      _loading = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    final signingUp = _isSignUp;

    try {
      if (!SupabaseGate.ready) {
        throw const AuthException(
          'Connection not ready. Please wait a moment and try again.',
        );
      }

      final supabase = Supabase.instance.client;

      // Android often drops TLS on the first auth call — retry quietly.
      await withSupabaseRetry(
        () async {
          if (signingUp) {
            final res = await supabase.auth.signUp(
              email: email,
              password: password,
              data: {
                'display_name': name,
                'full_name': name,
                'phone': phone,
              },
            );
            if (res.user == null) {
              throw const AuthException('Sign up failed. Please try again.');
            }
            // Identities empty often means email already registered.
            final identities = res.user!.identities;
            if (identities != null && identities.isEmpty) {
              throw const AuthException(
                'This email is already registered. Sign in or use Forgot password.',
              );
            }
            // No email-verify step: ensure a session, then go home.
            if (res.session == null) {
              await supabase.auth.signInWithPassword(
                email: email,
                password: password,
              );
            }
            return;
          }
          await supabase.auth.signInWithPassword(
            email: email,
            password: password,
          );
        },
        label: 'Auth',
        maxAttempts: 5,
      );

      if (!mounted) return;

      if (SupabaseService.instance.isSignedIn) {
        // Stop any pending recovery UI from reopening after login.
        PasswordRecoveryGate.markHandled();
        final messenger = ScaffoldMessenger.of(context);
        widget.onSuccess?.call();
        Navigator.of(context).popUntil((route) => route.isFirst);
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              signingUp
                  ? 'Account created successfully!'
                  : 'Signed in successfully!',
            ),
            backgroundColor: AppColors.accent,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } on AuthException catch (e) {
      if (mounted) {
        setState(() => _errorMessage = _friendlyAuthError(e.message));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = _friendlyAuthError(e.toString()));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _sendResetEmail() async {
    final email = _emailCtrl.text.trim();
    if (!_validEmail(email)) {
      setState(() => _errorMessage = 'Please enter a valid email address');
      return;
    }

    setState(() {
      _loading = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    try {
      if (!SupabaseGate.ready) {
        throw const AuthException(
          'Connection not ready. Please wait a moment and try again.',
        );
      }

      // Allow the next email deep-link to open Set new password again.
      PasswordRecoveryGate.clear();

      await withSupabaseRetry(
        () => Supabase.instance.client.auth.resetPasswordForEmail(
          email,
          redirectTo: AuthRedirect.url,
        ),
        label: 'ResetPassword',
        maxAttempts: 4,
      );

      if (!mounted) return;
      setState(() {
        _infoMessage =
            'If an account exists for $email, we sent a reset link. '
            'Open that email on this phone to set a new password.';
      });
    } on AuthException catch (e) {
      if (mounted) {
        setState(() => _errorMessage = _friendlyAuthError(e.message));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = _friendlyAuthError(e.toString()));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveNewPassword() async {
    final password = _passwordCtrl.text;
    final confirm = _confirmCtrl.text;
    if (password.length < 6) {
      setState(() => _errorMessage = 'Password must be at least 6 characters');
      return;
    }
    if (password != confirm) {
      setState(() => _errorMessage = 'Passwords do not match');
      return;
    }

    setState(() {
      _loading = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    try {
      if (!SupabaseGate.ready) {
        throw const AuthException(
          'Connection not ready. Please wait a moment and try again.',
        );
      }

      await withSupabaseRetry(
        () => Supabase.instance.client.auth.updateUser(
          UserAttributes(password: password),
        ),
        label: 'UpdatePassword',
        maxAttempts: 4,
      );

      // Password saved — end recovery session and require a normal login.
      PasswordRecoveryGate.markHandled();
      try {
        await Supabase.instance.client.auth.signOut();
      } catch (_) {}

      if (!mounted) return;
      _passwordCtrl.clear();
      _confirmCtrl.clear();
      setState(() {
        _mode = AuthMode.signIn;
        _loading = false;
        _errorMessage = null;
        _infoMessage =
            'Password updated. Sign in with your email and new password.';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password updated. Please sign in.'),
          backgroundColor: AppColors.accent,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    } on AuthException catch (e) {
      if (mounted) {
        setState(() => _errorMessage = _friendlyAuthError(e.message));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = _friendlyAuthError(e.toString()));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _friendlyAuthError(String raw) {
    if (isTransientNetworkError(raw)) {
      return 'Network hiccup while connecting. Please tap Sign In again.';
    }
    final cleaned = raw
        .replaceFirst(RegExp(r'^Exception:\s*'), '')
        .replaceFirst(RegExp(r'^AuthException\(message:\s*'), '')
        .replaceFirst(RegExp(r',\s*statusCode:.*\)$'), '');
    if (cleaned.toLowerCase().contains('invalid login')) {
      return 'Incorrect email or password.';
    }
    if (cleaned.toLowerCase().contains('email not confirmed')) {
      return 'Email confirmation is still enabled in Supabase. '
          'Turn OFF Confirm email under Authentication → Providers → Email.';
    }
    return cleaned.length > 160 ? 'Sign in failed. Please try again.' : cleaned;
  }

  String get _buttonLabel {
    switch (_mode) {
      case AuthMode.signUp:
        return 'Create Account';
      case AuthMode.forgotPassword:
        return 'Send reset link';
      case AuthMode.resetPassword:
        return 'Save new password';
      case AuthMode.signIn:
        return 'Sign In';
    }
  }

  @override
  Widget build(BuildContext context) {
    final defaultTitle = switch (_mode) {
      AuthMode.signUp => 'Create Account',
      AuthMode.forgotPassword => 'Forgot password',
      AuthMode.resetPassword => 'Set new password',
      AuthMode.signIn => 'Welcome to Sheetal',
    };
    final defaultSubtitle = switch (_mode) {
      AuthMode.signUp => 'Register to order fresh ice creams in minutes',
      AuthMode.forgotPassword =>
        'We will email a reset link. Open it on this phone.',
      AuthMode.resetPassword =>
        'Enter a new password for your Sheetal account',
      AuthMode.signIn =>
        'Sign in to add items, checkout & track live delivery',
    };
    final title = (_isForgot || _isReset)
        ? defaultTitle
        : (widget.title ?? defaultTitle);
    final subtitle = (_isForgot || _isReset)
        ? defaultSubtitle
        : (widget.subtitle ?? defaultSubtitle);

    return Scaffold(
      backgroundColor: const Color(0xFFFFF0F7),
      resizeToAvoidBottomInset: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Full-screen animated ice creams background
          _FullScreenIceCreamBackdrop(animation: _bgAnim),

          // 2. Soft gradient overlay so the logo & white card pop cleanly
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x33EE1373),
                  Color(0x66FFF0F7),
                  Color(0xDDFFF0F7),
                  Color(0xFAFFFFFF),
                ],
                stops: [0.0, 0.32, 0.62, 1.0],
              ),
            ),
          ),

          // 3. Foreground content
          SafeArea(
            child: Column(
              children: [
                // Top bar with back button
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: Material(
                      color: Colors.white.withValues(alpha: 0.92),
                      shape: const CircleBorder(),
                      elevation: 2,
                      shadowColor: Colors.black12,
                      child: IconButton(
                        tooltip: 'Back',
                        onPressed: () => Navigator.of(context).pop(false),
                        icon: const Icon(
                          Icons.arrow_back_rounded,
                          color: AppColors.deepInk,
                        ),
                      ),
                    ),
                  ),
                ),

                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Floating Sheetal Logo Badge
                          Container(
                            width: 86,
                            height: 86,
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEE1373),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: Colors.white, width: 3.5),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.primary.withValues(alpha: 0.30),
                                  blurRadius: 22,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(18),
                              child: Image.asset(
                                'assets/images/sheetal_mart_logo.jpeg',
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),

                          // White Login / Register Card
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(26),
                              border: Border.all(color: AppColors.borderPink),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.primary.withValues(alpha: 0.10),
                                  blurRadius: 24,
                                  offset: const Offset(0, 10),
                                ),
                              ],
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (!_isForgot && !_isReset) ...[
                                  // Sign In / Register Switcher
                                  Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFFF4F9),
                                      borderRadius: BorderRadius.circular(14),
                                      border:
                                          Border.all(color: AppColors.linePink),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: _ModeTab(
                                            label: 'Sign In',
                                            active: !_isSignUp,
                                            onTap: () =>
                                                _setMode(AuthMode.signIn),
                                          ),
                                        ),
                                        Expanded(
                                          child: _ModeTab(
                                            label: 'Register',
                                            active: _isSignUp,
                                            onTap: () =>
                                                _setMode(AuthMode.signUp),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 18),
                                ],

                                Text(
                                  title,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 21,
                                    fontWeight: FontWeight.w900,
                                    color: AppColors.royalPurple,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  subtitle,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.softMuted,
                                  ),
                                ),
                                const SizedBox(height: 18),

                                if (_errorMessage != null)
                                  _banner(_errorMessage!, isError: true),
                                if (_infoMessage != null)
                                  _banner(_infoMessage!, isError: false),

                                if (_isSignUp) ...[
                                  _textField(
                                    controller: _nameCtrl,
                                    label: 'Your Name',
                                    icon: Icons.person_outline_rounded,
                                    textCapitalization:
                                        TextCapitalization.words,
                                  ),
                                  const SizedBox(height: 14),
                                  _textField(
                                    controller: _phoneCtrl,
                                    label: 'Mobile number',
                                    icon: Icons.phone_outlined,
                                    keyboardType: TextInputType.phone,
                                  ),
                                  const SizedBox(height: 14),
                                ],
                                if (!_isReset) ...[
                                  _textField(
                                    controller: _emailCtrl,
                                    label: 'Email Address',
                                    icon: Icons.email_outlined,
                                    keyboardType: TextInputType.emailAddress,
                                  ),
                                  const SizedBox(height: 14),
                                ],
                                if (!_isForgot) ...[
                                  _textField(
                                    controller: _passwordCtrl,
                                    label: _isReset
                                        ? 'New password'
                                        : 'Password',
                                    icon: Icons.lock_outline_rounded,
                                    obscureText: _obscurePassword,
                                    suffix: IconButton(
                                      icon: Icon(
                                        _obscurePassword
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined,
                                        color: AppColors.softMuted,
                                      ),
                                      onPressed: () => setState(
                                        () => _obscurePassword =
                                            !_obscurePassword,
                                      ),
                                    ),
                                  ),
                                  if (_isSignUp || _isReset) ...[
                                    const SizedBox(height: 14),
                                    _textField(
                                      controller: _confirmCtrl,
                                      label: _isReset
                                          ? 'Confirm new password'
                                          : 'Confirm password',
                                      icon: Icons.lock_outline_rounded,
                                      obscureText: _obscureConfirm,
                                      suffix: IconButton(
                                        icon: Icon(
                                          _obscureConfirm
                                              ? Icons.visibility_outlined
                                              : Icons.visibility_off_outlined,
                                          color: AppColors.softMuted,
                                        ),
                                        onPressed: () => setState(
                                          () => _obscureConfirm =
                                              !_obscureConfirm,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                                if (!_isSignUp && !_isForgot && !_isReset)
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: TextButton(
                                      onPressed: _loading
                                          ? null
                                          : () => _setMode(
                                                AuthMode.forgotPassword,
                                              ),
                                      child: const Text(
                                        'Forgot password?',
                                        style: TextStyle(
                                          color: AppColors.primary,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ),
                                const SizedBox(height: 12),

                                SizedBox(
                                  width: double.infinity,
                                  height: 52,
                                  child: ElevatedButton(
                                    onPressed: _loading ? null : _submit,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primary,
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                    child: _loading
                                        ? const IceCreamLoader.small(size: 26)
                                        : Text(
                                            _buttonLabel,
                                            style: const TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                if (_isForgot || _isReset)
                                  TextButton(
                                    onPressed: _loading
                                        ? null
                                        : () => _setMode(AuthMode.signIn),
                                    child: const Text(
                                      'Back to Sign In',
                                      style: TextStyle(
                                        color: AppColors.primary,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13,
                                      ),
                                    ),
                                  )
                                else
                                  TextButton(
                                    onPressed: _loading
                                        ? null
                                        : () => _setMode(
                                              _isSignUp
                                                  ? AuthMode.signIn
                                                  : AuthMode.signUp,
                                            ),
                                    child: RichText(
                                      text: TextSpan(
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: AppColors.softMuted,
                                        ),
                                        children: [
                                          TextSpan(
                                            text: _isSignUp
                                                ? 'Already have an account? '
                                                : "Don't have an account? ",
                                          ),
                                          TextSpan(
                                            text: _isSignUp
                                                ? 'Sign In'
                                                : 'Register',
                                            style: const TextStyle(
                                              color: AppColors.primary,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _textField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType? keyboardType,
    bool obscureText = false,
    TextCapitalization textCapitalization = TextCapitalization.none,
    Widget? suffix,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.linePink),
    );
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscureText,
      textCapitalization: textCapitalization,
      autocorrect: false,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: AppColors.primary),
        suffixIcon: suffix,
        filled: true,
        fillColor: const Color(0xFFFFF8FC),
        border: border,
        enabledBorder: border,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
      ),
    );
  }

  Widget _banner(String message, {required bool isError}) {
    final color = isError ? const Color(0xFFD32F2F) : const Color(0xFF2E7D32);
    final background =
        isError ? const Color(0xFFFFEBEE) : const Color(0xFFE8F5E9);
    final border = isError ? const Color(0xFFEF9A9A) : const Color(0xFFA5D6A7);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(
            isError
                ? Icons.error_outline_rounded
                : Icons.mark_email_read_outlined,
            color: color,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: color, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeTab extends StatelessWidget {
  const _ModeTab({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: active ? Colors.white : AppColors.softMuted,
          ),
        ),
      ),
    );
  }
}

/// Full-screen gently scrolling rows of Sheetal ice cream tiles.
class _FullScreenIceCreamBackdrop extends StatelessWidget {
  const _FullScreenIceCreamBackdrop({required this.animation});

  final Animation<double> animation;

  static const _rows = [
    [
      'assets/images/Boll-Top-Cone.png',
      'assets/images/Big-Cup-Butterscotch.png',
      'assets/images/Candy-Alphonso-Mango.png',
      'assets/images/Anjeer-Kulfi.png',
      'assets/images/750ml-tub-kesar-pista.png',
      'assets/images/Chocolate-Delight-658x1024.png',
    ],
    [
      'assets/images/750ml-tub-badam-rabdi.png',
      'assets/images/Almond-Carnival.png',
      'assets/images/Big-Cup-Kaju-Draksh.png',
      'assets/images/Candy-Rajbhog.png',
      'assets/images/Black-Forest-Pastry.png',
      'assets/images/Alphonso-Mango.png',
    ],
    [
      'assets/images/750ml-tub-butterscotch.png',
      'assets/images/Authentik-Kulfi.png',
      'assets/images/Big-Cup-Sugar-Free-Vanilla.png',
      'assets/images/Chocolate-Chips.png',
      'assets/images/American-Nuts-Cone2-580x1024.png',
      'assets/images/Cappuccino-658x1024.png',
    ],
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFFFF0F7),
      child: AnimatedBuilder(
        animation: animation,
        builder: (_, _) {
          return ClipRect(
            child: OverflowBox(
              maxWidth: double.infinity,
              maxHeight: double.infinity,
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < 9; i++) ...[
                      _MarqueeRow(
                        assets: _rows[i % _rows.length],
                        progress: animation.value,
                        reverse: i.isOdd,
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _MarqueeRow extends StatelessWidget {
  const _MarqueeRow({
    required this.assets,
    required this.progress,
    required this.reverse,
  });

  final List<String> assets;
  final double progress;
  final bool reverse;

  static const double _tileW = 78;
  static const double _gap = 10;

  @override
  Widget build(BuildContext context) {
    final unit = _tileW + _gap;
    final loopWidth = assets.length * unit;
    final shift =
        reverse ? (progress * loopWidth) - loopWidth : -(progress * loopWidth);

    return Transform.translate(
      offset: Offset(shift, 0),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var repeat = 0; repeat < 3; repeat++)
            for (final asset in assets)
              Container(
                width: _tileW,
                height: 74,
                margin: const EdgeInsets.only(right: _gap),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.90),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.12),
                  ),
                ),
                child: Image.asset(
                  asset,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.icecream_rounded,
                    color: AppColors.primary,
                    size: 28,
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
