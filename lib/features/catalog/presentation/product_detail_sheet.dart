import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sheetal_icecream/core/theme/app_colors.dart';
import 'package:sheetal_icecream/core/widgets/product_image.dart';
import 'package:sheetal_icecream/data/models/product.dart';
import 'package:sheetal_icecream/features/auth/presentation/auth_bottom_sheet.dart';
import 'package:sheetal_icecream/features/cart/cubit/cart_cubit.dart';
import 'package:sheetal_icecream/features/catalog/cubit/catalog_cubit.dart';
import 'package:sheetal_icecream/features/catalog/cubit/catalog_state.dart';

class ProductDetailSheet extends StatefulWidget {
  const ProductDetailSheet({super.key, required this.product});

  final Product product;

  static Future<void> show(BuildContext context, Product product) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ProductDetailSheet(product: product),
    );
  }

  @override
  State<ProductDetailSheet> createState() => _ProductDetailSheetState();
}

class _ProductDetailSheetState extends State<ProductDetailSheet> {
  int _quantity = 1;
  late ProductVariant _selectedVariant;

  @override
  void initState() {
    super.initState();
    _selectedVariant = widget.product.defaultVariant;
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final unitPrice = _selectedVariant.price;
    final totalPrice = unitPrice * _quantity;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Container(
              width: 44,
              height: 4.5,
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2.5),
              ),
            ),
          ),

          // Top Header Row (Back, Wishlist)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.arrow_back_rounded, color: AppColors.deepInk),
                  tooltip: 'Close',
                ),
                BlocBuilder<CatalogCubit, CatalogState>(
                  builder: (context, state) {
                    final isWishlisted = state.isWishlisted(product.id);
                    return IconButton(
                      onPressed: () {
                        AuthBottomSheet.requireAuth(
                          context,
                          onAuthenticated: () {
                            context.read<CatalogCubit>().toggleWishlist(product.id);
                          },
                        );
                      },
                      icon: Icon(
                        isWishlisted ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                        color: isWishlisted ? AppColors.primary : AppColors.softMuted,
                      ),
                      tooltip: 'Wishlist',
                    );
                  },
                ),
              ],
            ),
          ),

          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Big Product Image Card
                  Container(
                    height: 220,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      gradient: AppColors.imgCardGradient,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: AppColors.borderPink),
                    ),
                    padding: const EdgeInsets.all(16),
                    child: ProductImage(
                      product: product,
                      fontSize: 48,
                      showProgress: true,
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Title & Category
                  Text(
                    product.name,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: AppColors.royalPurple,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.royalPurple.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      product.category,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.royalPurple,
                      ),
                    ),
                  ),

                  const SizedBox(height: 12),
                  Text(
                    '₹$unitPrice',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      color: AppColors.deepInk,
                    ),
                  ),
                  Text(
                    _selectedVariant.label,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.softMuted,
                    ),
                  ),

                  const SizedBox(height: 20),
                  const Text(
                    'Quantity',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.deepInk,
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Quantity Stepper
                  Row(
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          gradient: AppColors.brandGradient,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              onPressed: () {
                                if (_quantity > 1) {
                                  setState(() => _quantity--);
                                }
                              },
                              icon: const Text('−', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                            ),
                            Text(
                              '$_quantity',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                            ),
                            IconButton(
                              onPressed: () => setState(() => _quantity++),
                              icon: const Text('+', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Text(
                        'Total ₹$totalPrice',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.softMuted,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 20),

                  // Quality & Purity Card
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF8FC),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.borderPink),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('🥛', style: TextStyle(fontSize: 20)),
                        SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '100% Pure Milk & Real Ingredients',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.deepInk,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Crafted with the richness of pure dairy milk and authentic flavours. Keep frozen at -18°C.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.softMuted,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 30),
                ],
              ),
            ),
          ),

          // Bottom Action Bar
          Builder(
            builder: (context) {
              final outOfStock = product.isOutOfStock;
              final storeName =
                  context.read<CatalogCubit>().state.selectedStore?.name;
              return Container(
                padding: EdgeInsets.fromLTRB(20, 12, 20, bottomPadding + 14),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: AppColors.linePink)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (outOfStock) ...[
                      Text(
                        storeName != null
                            ? 'Currently out of stock at $storeName'
                            : 'Currently out of stock at the selected store',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFB91C1C),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        onPressed: outOfStock
                            ? null
                            : () {
                                AuthBottomSheet.requireAuth(
                                  context,
                                  onAuthenticated: () {
                                    context.read<CartCubit>().addProduct(
                                          product,
                                          variant: product.variants.isEmpty
                                              ? null
                                              : _selectedVariant,
                                          quantity: _quantity,
                                        );
                                    if (context.mounted) {
                                      Navigator.of(context).pop();
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'Added ${product.name} (${_selectedVariant.label}) to cart',
                                          ),
                                          backgroundColor: AppColors.deepInk,
                                          duration: const Duration(seconds: 2),
                                        ),
                                      );
                                    }
                                  },
                                );
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          disabledBackgroundColor: const Color(0xFFE5E7EB),
                          foregroundColor: Colors.white,
                          disabledForegroundColor: const Color(0xFF6B7280),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        child: Text(
                          outOfStock
                              ? 'Out of Stock'
                              : 'Add to cart · ₹$totalPrice',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

