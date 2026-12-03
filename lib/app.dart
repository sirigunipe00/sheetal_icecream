import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sheetal_icecream/core/auth/auth_redirect.dart';
import 'package:sheetal_icecream/core/theme/app_responsive.dart';
import 'package:sheetal_icecream/core/theme/app_theme.dart';
import 'package:sheetal_icecream/data/catalog/catalog_repository.dart';
import 'package:sheetal_icecream/features/auth/presentation/auth_screen.dart';
import 'package:sheetal_icecream/features/cart/cubit/cart_cubit.dart';
import 'package:sheetal_icecream/features/cart/cubit/orders_cubit.dart';
import 'package:sheetal_icecream/features/catalog/cubit/catalog_cubit.dart';
import 'package:sheetal_icecream/features/shell/cubit/shell_cubit.dart';
import 'package:sheetal_icecream/features/shell/presentation/session_root.dart';
import 'package:sheetal_icecream/features/splash/presentation/splash_screen.dart';
import 'package:sheetal_icecream/services/supabase_service.dart';

final GlobalKey<NavigatorState> sheetalNavigatorKey = GlobalKey<NavigatorState>();

class SheetalApp extends StatefulWidget {
  const SheetalApp({super.key, this.showSplash = true});

  final bool showSplash;

  @override
  State<SheetalApp> createState() => _SheetalAppState();
}

class _SheetalAppState extends State<SheetalApp> {
  final CatalogRepository _catalog = SupabaseCatalogRepository();
  late final CatalogCubit _catalogCubit;
  late final CartCubit _cartCubit;
  late final OrdersCubit _ordersCubit;
  late final ShellCubit _shellCubit;
  StreamSubscription? _catalogSubscription;
  StreamSubscription<AuthState>? _authSub;
  bool _openingReset = false;

  @override
  void initState() {
    super.initState();
    _catalogCubit = CatalogCubit(_catalog);
    _cartCubit = CartCubit(_catalog);
    _ordersCubit = OrdersCubit();
    _shellCubit = ShellCubit();

    // Whenever catalog finishes loading or switches stores,
    // keep in-stock cart items and remove items unavailable at the new store.
    _catalogSubscription = _catalogCubit.stream.listen((state) {
      if (!state.loading && state.products.isNotEmpty) {
        _cartCubit.reconcileWithCatalog();
      }
    });

    if (SupabaseGate.ready) {
      _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((data) {
        // After password is saved, never reopen the reset UI.
        // Keep the gate across the post-reset signOut so login can complete.
        if (data.event == AuthChangeEvent.passwordRecovery) {
          if (PasswordRecoveryGate.shouldOpenReset) {
            _openResetPasswordScreen();
          }
        }
      });
    }
  }

  Future<void> _openResetPasswordScreen() async {
    if (_openingReset || !PasswordRecoveryGate.shouldOpenReset) return;
    _openingReset = true;
    try {
      // Wait until navigator is ready (after splash).
      for (var i = 0; i < 40; i++) {
        final nav = sheetalNavigatorKey.currentState;
        if (nav != null && nav.mounted) {
          await nav.push(
            MaterialPageRoute<void>(
              fullscreenDialog: true,
              builder: (_) => const AuthScreen(
                initialMode: AuthMode.resetPassword,
              ),
            ),
          );
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    } finally {
      _openingReset = false;
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _catalogSubscription?.cancel();
    _catalogCubit.close();
    _cartCubit.close();
    _ordersCubit.close();
    _shellCubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider.value(value: _catalogCubit),
        BlocProvider.value(value: _cartCubit),
        BlocProvider.value(value: _ordersCubit),
        BlocProvider.value(value: _shellCubit),
      ],
      child: MaterialApp(
        navigatorKey: sheetalNavigatorKey,
        title: 'Sheetal',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.light,
        builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.dark,
            statusBarBrightness: Brightness.light,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness: Brightness.dark,
          ),
          child: AppResponsive.wrapApp(
            context,
            _MobilePrototypeWrapper(child: child ?? const SizedBox.shrink()),
          ),
        ),
        home: widget.showSplash ? const SplashScreen() : const SessionRoot(),
      ),
    );
  }
}

class _MobilePrototypeWrapper extends StatelessWidget {
  const _MobilePrototypeWrapper({required this.child});

  final Widget child;

  static const double mobileWidth = 390.0;
  static const double mobileHeight = 844.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Real phones / narrow windows: use the device size & safe insets as-is.
        if (constraints.maxWidth <= 500) {
          return child;
        }
        final availableHeight = constraints.maxHeight;
        final scale = availableHeight > 0 && availableHeight < (mobileHeight + 60)
            ? ((availableHeight - 60) / mobileHeight).clamp(0.65, 1.0)
            : 1.0;

        return Scaffold(
          backgroundColor: const Color(0xFF140A12),
          body: Stack(
            children: [
              Center(
                child: Container(
                  width: mobileWidth + 140,
                  height: mobileHeight + 140,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFEC5BB0).withValues(alpha: 0.18),
                        blurRadius: 130,
                        spreadRadius: 30,
                      ),
                      BoxShadow(
                        color: const Color(0xFF7FB942).withValues(alpha: 0.12),
                        blurRadius: 100,
                        spreadRadius: 20,
                      ),
                    ],
                  ),
                ),
              ),

              // Centered Mobile Prototype Frame
              Center(
                child: Transform.scale(
                  scale: scale,
                  child: Container(
                    width: mobileWidth,
                    height: mobileHeight,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(46),
                      border: Border.all(
                        color: const Color(0xFF2B1A27),
                        width: 9,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.5),
                          blurRadius: 40,
                          offset: const Offset(0, 18),
                        ),
                        BoxShadow(
                          color: const Color(0xFFEC5BB0).withValues(alpha: 0.15),
                          blurRadius: 30,
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        size: const Size(mobileWidth, mobileHeight),
                        padding: const EdgeInsets.only(top: 44, bottom: 20),
                        viewPadding: const EdgeInsets.only(top: 44, bottom: 20),
                      ),
                      child: Stack(
                        children: [
                          Positioned.fill(child: child),

                          // Dynamic Island / Camera Notch
                          Align(
                            alignment: Alignment.topCenter,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Container(
                                width: 105,
                                height: 25,
                                decoration: BoxDecoration(
                                  color: Colors.black,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                              ),
                            ),
                          ),

                          // Home Bar Indicator
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Container(
                                width: 130,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.4),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // Top device info badge
              Positioned(
                top: 14,
                left: 18,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.15),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('📱', style: TextStyle(fontSize: 12)),
                      SizedBox(width: 6),
                      Text(
                        'Mobile Prototype (390 × 844)',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
