import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sheetal_icecream/core/theme/app_colors.dart';
import 'package:sheetal_icecream/core/theme/app_responsive.dart';
import 'package:sheetal_icecream/data/models/order.dart';
import 'package:sheetal_icecream/features/cart/cubit/cart_cubit.dart';
import 'package:sheetal_icecream/features/cart/cubit/cart_state.dart';
import 'package:sheetal_icecream/features/cart/presentation/cart_screen.dart';
import 'package:sheetal_icecream/features/catalog/presentation/categories_screen.dart';
import 'package:sheetal_icecream/features/catalog/presentation/home_screen.dart';
import 'package:sheetal_icecream/features/catalog/presentation/wishlist_screen.dart';
import 'package:sheetal_icecream/features/orders/presentation/order_tracking_screen.dart';
import 'package:sheetal_icecream/features/profile/presentation/profile_screen.dart';
import 'package:sheetal_icecream/features/shell/cubit/shell_cubit.dart';
import 'package:sheetal_icecream/features/shell/cubit/shell_state.dart';
import 'package:sheetal_icecream/services/supabase_service.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with SingleTickerProviderStateMixin {
  static const _toggleThreshold = 10.0;

  late final AnimationController _navController;
  bool _navVisible = true;
  double _scrollAcc = 0;
  CustomerOrder? _activeOrder;
  Timer? _activeOrderTimer;
  RealtimeChannel? _activeOrderChannel;

  @override
  void initState() {
    super.initState();
    _navController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: 1,
    );
    _refreshActiveOrder();
    _activeOrderTimer = Timer.periodic(
      const Duration(seconds: 12),
      (_) => _refreshActiveOrder(),
    );
    _watchActiveOrder();
  }

  @override
  void dispose() {
    _activeOrderTimer?.cancel();
    final channel = _activeOrderChannel;
    if (channel != null && SupabaseGate.ready) {
      Supabase.instance.client.removeChannel(channel);
    }
    _navController.dispose();
    super.dispose();
  }

  Future<void> _refreshActiveOrder() async {
    if (!SupabaseGate.ready || !SupabaseService.instance.isSignedIn) {
      if (mounted && _activeOrder != null) {
        setState(() => _activeOrder = null);
      }
      return;
    }
    if (_activeOrderChannel == null) {
      _watchActiveOrder();
    }
    try {
      final order = await SupabaseService.instance.fetchActiveOrder();
      if (!mounted) return;
      setState(() => _activeOrder = order);
    } catch (_) {}
  }

  void _watchActiveOrder() {
    if (!SupabaseGate.ready || !SupabaseService.instance.isSignedIn) return;
    final userId = SupabaseService.instance.currentUserId;
    _activeOrderChannel = Supabase.instance.client
        .channel('shell-active-order')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'orders',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: userId,
          ),
          callback: (_) => _refreshActiveOrder(),
        )
        .subscribe();
  }

  void _setNavVisible(bool visible) {
    if (_navVisible == visible) return;
    setState(() => _navVisible = visible);
    _scrollAcc = 0;
    if (visible) {
      _navController.forward();
    } else {
      _navController.reverse();
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;

    if (notification is ScrollEndNotification) {
      _scrollAcc = 0;
      return false;
    }
    if (notification is UserScrollNotification &&
        notification.direction == ScrollDirection.idle) {
      _scrollAcc = 0;
      return false;
    }

    if (notification is! ScrollUpdateNotification) return false;
    final delta = notification.scrollDelta;
    if (delta == null || delta == 0) return false;

    // Reset accumulator when direction flips.
    if ((_scrollAcc > 0 && delta < 0) || (_scrollAcc < 0 && delta > 0)) {
      _scrollAcc = 0;
    }
    _scrollAcc += delta;

    final atTop = notification.metrics.pixels <= 0;
    if (atTop || _scrollAcc <= -_toggleThreshold) {
      // Scrolling down (content moves down) → show nav.
      _setNavVisible(true);
    } else if (_scrollAcc >= _toggleThreshold) {
      // Scrolling up (content moves up) → hide nav.
      _setNavVisible(false);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    // viewPadding covers 3-button / gesture nav with edge-to-edge enabled.
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return BlocConsumer<ShellCubit, ShellState>(
      listenWhen: (prev, next) => prev.tab != next.tab,
      listener: (context, shell) {
        // Always show nav when switching tabs.
        _setNavVisible(true);
      },
      builder: (context, shell) {
        final showFloatingBars = shell.tab == AppTab.home ||
            shell.tab == AppTab.categories ||
            shell.tab == AppTab.wishlist;
        final cartCount = context.watch<CartCubit>().state.itemCount;
        final showCartBar = showFloatingBars && cartCount > 0;
        final showActiveOrder =
            showFloatingBars && _activeOrder != null && _activeOrder!.isActive;
        // When bottom nav is hidden, lift floating bars above system gesture/buttons.
        final baseBottom = 10.0 + (_navVisible ? 0 : bottomInset);

        return DecoratedBox(
          decoration: const BoxDecoration(gradient: AppColors.pageGradient),
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  IndexedStack(
                    index: shell.tab.index,
                    children: const [
                      HomeScreen(),
                      CategoriesScreen(),
                      WishlistScreen(),
                      CartScreen(),
                      ProfileScreen(),
                    ],
                  ),
                  // Blinkit-style live order strip (above cart when both show).
                  if (showActiveOrder)
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: baseBottom + (showCartBar ? 62 : 0),
                      child: _ActiveOrderBar(
                        order: _activeOrder!,
                        onOpened: _refreshActiveOrder,
                      ),
                    ),
                  // Cart strip stays visible on both scroll directions.
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: baseBottom,
                    child: _CartBar(visible: showCartBar),
                  ),
                ],
              ),
            ),
            bottomNavigationBar: SizeTransition(
              sizeFactor: _navController,
              alignment: Alignment.topCenter,
              child: _BottomNav(current: shell.tab),
            ),
          ),
        );
      },
    );
  }
}

/// Sticky “order in progress” card — Blinkit-style home affordance.
class _ActiveOrderBar extends StatelessWidget {
  const _ActiveOrderBar({
    required this.order,
    required this.onOpened,
  });

  final CustomerOrder order;
  final VoidCallback onOpened;

  String get _title {
    switch (order.status.toLowerCase()) {
      case 'placed':
        return order.hasDriver
            ? 'Partner assigned'
            : 'Finding a delivery partner…';
      case 'preparing':
        return 'Preparing your order';
      case 'out_for_delivery':
        return 'Order on the way';
      default:
        return order.statusLabel;
    }
  }

  String get _subtitle {
    switch (order.status.toLowerCase()) {
      case 'placed':
        return order.hasDriver
            ? '#${order.orderNumber} · Tap to track'
            : '#${order.orderNumber} · Waiting for accept';
      case 'preparing':
        return '#${order.orderNumber} · Almost ready';
      case 'out_for_delivery':
        return '#${order.orderNumber} · Live tracking';
      default:
        return '#${order.orderNumber}';
    }
  }

  IconData get _icon {
    switch (order.status.toLowerCase()) {
      case 'out_for_delivery':
        return Icons.delivery_dining_rounded;
      case 'preparing':
        return Icons.icecream_rounded;
      default:
        return Icons.radar_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => OrderTrackingScreen(order: order),
            ),
          );
          onOpened();
        },
        child: Ink(
          height: 58,
          decoration: BoxDecoration(
            color: const Color(0xFF1A1030),
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(
                color: Color(0x40000000),
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(_icon, color: AppColors.primaryLight, size: 22),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.72),
                          fontWeight: FontWeight.w600,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'Track',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CartBar extends StatelessWidget {
  const _CartBar({required this.visible});

  final bool visible;

  @override
  Widget build(BuildContext context) {
    return BlocSelector<CartCubit, CartState, (int, int)>(
      selector: (state) => (state.itemCount, state.subtotal),
      builder: (context, selection) {
        final (count, subtotal) = selection;
        if (!visible) return const SizedBox.shrink();
        final noun = count == 1 ? 'item' : 'items';
        return Container(
          decoration: BoxDecoration(
            gradient: AppColors.brandGradient,
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 18,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: const Key('cart-bar'),
              borderRadius: BorderRadius.circular(16),
              onTap: () => context.read<ShellCubit>().select(AppTab.cart),
              child: SizedBox(
                height: 52,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '$count $noun · ₹$subtotal',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'View cart',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                          SizedBox(width: 4),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.current});

  final AppTab current;

  @override
  Widget build(BuildContext context) {
    final rp = AppResponsive.of(context);
    return Material(
      color: Colors.white.withValues(alpha: 0.96),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.linePink)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: rp.isShort || rp.isCompact ? 54 : 60,
            child: Row(
              children: [
                _NavButton(
                  label: 'Home',
                  icon: Icons.home_rounded,
                  selected: current == AppTab.home,
                  onTap: () => context.read<ShellCubit>().select(AppTab.home),
                ),
                _NavButton(
                  label: 'Categories',
                  icon: Icons.grid_view_rounded,
                  selected: current == AppTab.categories,
                  onTap: () =>
                      context.read<ShellCubit>().select(AppTab.categories),
                ),
                _NavButton(
                  label: 'Wishlist',
                  icon: Icons.favorite_border_rounded,
                  selected: current == AppTab.wishlist,
                  onTap: () =>
                      context.read<ShellCubit>().select(AppTab.wishlist),
                ),
                _CartNavButton(selected: current == AppTab.cart),
                _NavButton(
                  label: 'Profile',
                  icon: Icons.person_outline_rounded,
                  selected: current == AppTab.profile,
                  onTap: () =>
                      context.read<ShellCubit>().select(AppTab.profile),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CartNavButton extends StatelessWidget {
  const _CartNavButton({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    return BlocSelector<CartCubit, CartState, int>(
      selector: (state) => state.itemCount,
      builder: (context, count) {
        return _NavButton(
          label: 'Cart',
          icon: Icons.shopping_cart_outlined,
          selected: selected,
          badgeCount: count,
          onTap: () => context.read<ShellCubit>().select(AppTab.cart),
        );
      },
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.badgeCount = 0,
  }) : enabled = true;

  final String label;
  final bool selected;
  final bool enabled;
  final int badgeCount;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.primary : AppColors.softMuted;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        enabled: enabled,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: SizedBox(
            height: 56,
            child: Center(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) Icon(icon, size: 21, color: color),
                      const SizedBox(height: 2),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight:
                              selected ? FontWeight.w800 : FontWeight.w600,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                  if (badgeCount > 0)
                    Positioned(
                      top: -4,
                      right: -10,
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 16),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.royalPurple,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '$badgeCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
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
    );
  }
}
