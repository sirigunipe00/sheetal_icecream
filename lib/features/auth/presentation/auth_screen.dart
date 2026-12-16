import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sheetal_icecream/core/network/supabase_retry.dart';
import 'package:sheetal_icecream/core/theme/app_colors.dart';
import 'package:sheetal_icecream/core/widgets/ice_cream_loader.dart';
import 'package:sheetal_icecream/services/supabase_service.dart';

enum AuthMode { signIn, signUp, forgotPassword, resetPassword }

enum _OtpStep { phone, otp }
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

  /// Ignored (password flows were removed); kept so call sites compile.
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
  static const int _resendSeconds = 30;

  _OtpStep _step = _OtpStep.phone;
  bool _loading = false;
  String? _errorMessage;
  String? _infoMessage;
  int _resendLeft = 0;
  Timer? _resendTimer;

  final _phoneCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  final _otpFocus = FocusNode();
  late final AnimationController _bgAnim;

  @override
  void initState() {
    super.initState();
    _bgAnim = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 26),
    )..repeat();
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _bgAnim.dispose();
    _phoneCtrl.dispose();
    _otpCtrl.dispose();
    _otpFocus.dispose();
    super.dispose();
  }

  /// Indian mobile: 10 digits starting 6-9.
  bool get _validPhone => RegExp(r'^[6-9]\d{9}$').hasMatch(_phone10);

  String get _phone10 {
    final digits = _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 12 && digits.startsWith('91')) {
      return digits.substring(2);
    }
    if (digits.length == 11 && digits.startsWith('0')) {
      return digits.substring(1);
    }
    return digits;
  }

  void _startResendTimer() {
    _resendTimer?.cancel();
    setState(() => _resendLeft = _resendSeconds);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_resendLeft <= 1) {
        t.cancel();
        setState(() => _resendLeft = 0);
      } else {
        setState(() => _resendLeft--);
      }
    });
  }

  Future<void> _sendOtp({bool resend = false}) async {
    if (_loading) return;
    if (!_validPhone) {
      setState(
        () => _errorMessage = 'Enter a valid 10-digit mobile number',
      );
      return;
    }
    setState(() {
      _loading = true;
      _errorMessage = null;
      _infoMessage = null;
    });
    try {
      await SupabaseService.instance.requestLoginOtp(_phone10);
      if (!mounted) return;
      _otpCtrl.clear();
      setState(() {
        _step = _OtpStep.otp;
        _infoMessage = resend
            ? 'New OTP sent to +91 $_phone10'
            : 'OTP sent to +91 $_phone10';
      });
      _startResendTimer();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _otpFocus.requestFocus();
      });
    } catch (e) {
      if (mounted) setState(() => _errorMessage = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _verifyOtp() async {
    if (_loading) return;
    final otp = _otpCtrl.text.trim();
    if (!RegExp(r'^\d{4}$').hasMatch(otp)) {
      setState(() => _errorMessage = 'Enter the 4-digit OTP from SMS');
      return;
    }
    setState(() {
      _loading = true;
      _errorMessage = null;
      _infoMessage = null;
    });
    try {
      await SupabaseService.instance.verifyLoginOtp(
        phone10: _phone10,
        otp: otp,
      );
      if (!mounted) return;
      if (SupabaseService.instance.isSignedIn) {
        // Make sure the delivery PIN exists (no-op if already set).
        unawaited(SupabaseService.instance.ensureDeliveryPin());
        final messenger = ScaffoldMessenger.of(context);
        widget.onSuccess?.call();
        Navigator.of(context).popUntil((route) => route.isFirst);
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Logged in successfully!'),
            backgroundColor: AppColors.accent,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        _otpCtrl.clear();
        setState(() => _errorMessage = _friendlyError(e));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _changeNumber() {
    _resendTimer?.cancel();
    _otpCtrl.clear();
    setState(() {
      _step = _OtpStep.phone;
      _resendLeft = 0;
      _errorMessage = null;
      _infoMessage = null;
      _loading = false;
    });
  }

  String _friendlyError(Object error) {
    final raw = error.toString();
    if (isTransientNetworkError(raw)) {
      return 'Network hiccup while connecting. Please try again.';
    }
    final cleaned = raw
        .replaceFirst(RegExp(r'^Exception:\s*'), '')
        .replaceFirst(RegExp(r'^AuthException\(message:\s*'), '')
        .replaceFirst(RegExp(r',\s*statusCode:.*\)$'), '');
    return cleaned.length > 160
        ? 'Something went wrong. Please try again.'
        : cleaned;
  }

  @override
  Widget build(BuildContext context) {
    final onOtp = _step == _OtpStep.otp;
    final title = onOtp
        ? 'Enter OTP'
        : (widget.title ?? 'Login with mobile');
    final subtitle = onOtp
        ? 'We sent a 4-digit code to +91 $_phone10'
        : (widget.subtitle ??
            'Enter your mobile number to add items, checkout & track live delivery');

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
                        onPressed: () {
                          if (onOtp && !_loading) {
                            _changeNumber();
                          } else {
                            Navigator.of(context).pop(false);
                          }
                        },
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

                          // White login card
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
                                if (onOtp) _buildOtpStep() else _buildPhoneStep(),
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

  Widget _buildPhoneStep() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _phoneCtrl,
          keyboardType: TextInputType.phone,
          autofillHints: const [AutofillHints.telephoneNumberNational],
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(10),
          ],
          onChanged: (_) {
            if (_errorMessage != null) setState(() => _errorMessage = null);
          },
          onSubmitted: (_) => _sendOtp(),
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
            color: AppColors.deepInk,
          ),
          decoration: _fieldDecoration(
            label: 'Mobile number',
            prefix: const Padding(
              padding: EdgeInsets.only(left: 14, right: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.phone_outlined, color: AppColors.primary),
                  SizedBox(width: 8),
                  Text(
                    '+91',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.deepInk,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        _primaryButton(label: 'Send OTP', onPressed: _sendOtp),
      ],
    );
  }

  Widget _buildOtpStep() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _otpCtrl,
          focusNode: _otpFocus,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(4),
          ],
          onChanged: (v) {
            if (_errorMessage != null) setState(() => _errorMessage = null);
            if (v.length == 4) _verifyOtp();
          },
          onSubmitted: (_) => _verifyOtp(),
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w900,
            letterSpacing: 14,
            color: AppColors.deepInk,
          ),
          decoration: _fieldDecoration(label: '4-digit OTP').copyWith(
            counterText: '',
            hintText: '• • • •',
          ),
        ),
        const SizedBox(height: 16),
        _primaryButton(label: 'Verify & Continue', onPressed: _verifyOtp),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: _loading ? null : _changeNumber,
              child: const Text(
                'Change number',
                style: TextStyle(
                  color: AppColors.softMuted,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
            TextButton(
              onPressed: (_loading || _resendLeft > 0)
                  ? null
                  : () => _sendOtp(resend: true),
              child: Text(
                _resendLeft > 0 ? 'Resend in ${_resendLeft}s' : 'Resend OTP',
                style: TextStyle(
                  color: _resendLeft > 0
                      ? AppColors.softMuted
                      : AppColors.primary,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _primaryButton({
    required String label,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        onPressed: _loading ? null : onPressed,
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
                label,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
      ),
    );
  }

  InputDecoration _fieldDecoration({required String label, Widget? prefix}) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.linePink),
    );
    return InputDecoration(
      labelText: label,
      prefixIcon: prefix,
      filled: true,
      fillColor: const Color(0xFFFFF8FC),
      border: border,
      enabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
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
            isError ? Icons.error_outline_rounded : Icons.sms_outlined,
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
