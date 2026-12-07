import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sheetal_icecream/core/theme/app_colors.dart';
import 'package:sheetal_icecream/core/widgets/dashed_line.dart';
import 'package:sheetal_icecream/core/widgets/product_thumb.dart';
import 'package:sheetal_icecream/core/widgets/quantity_stepper.dart';
import 'package:sheetal_icecream/core/widgets/swipe_to_home.dart';
import 'package:sheetal_icecream/features/auth/presentation/auth_bottom_sheet.dart';
import 'package:sheetal_icecream/features/cart/cubit/cart_cubit.dart';
import 'package:sheetal_icecream/features/cart/cubit/cart_state.dart';
import 'package:sheetal_icecream/features/cart/presentation/checkout_screen.dart';
import 'package:sheetal_icecream/features/catalog/cubit/catalog_cubit.dart';
import 'package:sheetal_icecream/features/shell/cubit/shell_cubit.dart';
import 'package:sheetal_icecream/features/shell/cubit/shell_state.dart';

class CartScreen extends StatelessWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartCubit>().state;
    return SwipeToHome(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            tooltip: 'Back to Home',
            onPressed: () => context.read<ShellCubit>().select(AppTab.home),
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              color: AppColors.royalPurple,
              size: 20,
            ),
          ),
          title: const Text(
            'My Cart',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppColors.royalPurple,
            ),
          ),
          centerTitle: false,
        ),
        body: cart.isEmpty ? const _EmptyCart() : _CartBody(cart: cart),
      ),
    );
  }
}

class _EmptyCart extends StatelessWidget {
  const _EmptyCart();

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Your cart is empty',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: colors.muted,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Add delicious ice creams to get started.',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.muted),
            ),
            const SizedBox(height: 14),
            OutlinedButton(
              onPressed: () => context.read<ShellCubit>().select(AppTab.home),
              style: OutlinedButton.styleFrom(
                foregroundColor: scheme.primary,
                side: BorderSide(color: scheme.primary, width: 1.5),
                minimumSize: const Size(0, 48),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                textStyle: const TextStyle(fontWeight: FontWeight.w700),
              ),
              child: const Text('Browse products'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CartBody extends StatelessWidget {
  const _CartBody({required this.cart});

  final CartState cart;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final scheme = Theme.of(context).colorScheme;
    final catalog = context.watch<CatalogCubit>().state;
    final canCheckout = catalog.canShop;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              _Card(
                child: Column(
                  children: [
                    for (var i = 0; i < cart.lines.length; i++) ...[
                      _CartLineTile(line: cart.lines[i]),
                      if (i != cart.lines.length - 1)
                        Divider(height: 1, thickness: 1, color: colors.line),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _Card(child: _Bill(cart: cart)),
              if (!canCheckout) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF1F5),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.borderPink),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.storefront_rounded,
                        color: AppColors.primary,
                        size: 22,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'No store is currently available. Please try again sometime.',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.royalPurple,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        Material(
          color: Colors.white,
          elevation: 8,
          shadowColor: Colors.black26,
          child: Padding(
            // Cart sits above shell bottom nav (already SafeArea'd).
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: canCheckout ? AppColors.brandGradient : null,
                color: canCheckout ? null : const Color(0xFFD1D5DB),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const Key('checkout-button'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: !canCheckout
                      ? () {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'No store is currently available. Please try again sometime.',
                              ),
                            ),
                          );
                        }
                      : () {
                          AuthBottomSheet.requireAuth(
                            context,
                            onAuthenticated: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const CheckoutScreen(),
                                ),
                              );
                            },
                          );
                        },
                  child: SizedBox(
                    height: 52,
                    width: double.infinity,
                    child: Center(
                      child: Text(
                        canCheckout
                            ? 'Proceed to Checkout'
                            : 'No Store Available',
                        style: TextStyle(
                          color: canCheckout
                              ? scheme.onPrimary
                              : const Color(0xFF4B5563),
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: child,
      ),
    );
  }
}

class _CartLineTile extends StatelessWidget {
  const _CartLineTile({required this.line});

  final CartLine line;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          ProductThumb(
            product: line.product,
            width: 48,
            height: 48,
            fontSize: 18,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.product.name,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  line.unitLabel,
                  style: TextStyle(fontSize: 13, color: colors.muted),
                ),
              ],
            ),
          ),
          QuantityStepper(
            quantity: line.quantity,
            compact: true,
            onIncrement: () => context.read<CartCubit>().increment(
                  line.product.id,
                  variantId: line.variantId,
                ),
            onDecrement: () => context.read<CartCubit>().decrement(
                  line.product.id,
                  variantId: line.variantId,
                ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 52,
            child: Text(
              '₹${line.lineTotal}',
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bill extends StatelessWidget {
  const _Bill({required this.cart});

  final CartState cart;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      children: [
        _BillRow(label: 'Item total', value: '₹${cart.subtotal}'),
        _BillRow(
          label: 'Delivery fee',
          value: cart.deliveryFee == 0 ? 'FREE' : '₹${cart.deliveryFee}',
        ),
        _BillRow(label: 'Handling fee', value: '₹${cart.handlingFee}'),
        const SizedBox(height: 4),
        DashedLine(color: colors.line, height: 1),
        const SizedBox(height: 10),
        _BillRow(label: 'To pay', value: '₹${cart.total}', emphasize: true),
        const SizedBox(height: 4),
      ],
    );
  }
}

class _BillRow extends StatelessWidget {
  const _BillRow({
    required this.label,
    required this.value,
    this.emphasize = false,
  });

  final String label;
  final String value;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: 13,
      fontWeight: emphasize ? FontWeight.w700 : FontWeight.w400,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          Text(value, style: style),
        ],
      ),
    );
  }
}
