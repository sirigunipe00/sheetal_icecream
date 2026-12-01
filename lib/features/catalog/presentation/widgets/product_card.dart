import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sheetal_icecream/core/theme/app_colors.dart';
import 'package:sheetal_icecream/core/widgets/product_image.dart';
import 'package:sheetal_icecream/core/widgets/quantity_stepper.dart';
import 'package:sheetal_icecream/data/models/product.dart';
import 'package:sheetal_icecream/features/auth/presentation/auth_bottom_sheet.dart';
import 'package:sheetal_icecream/features/catalog/cubit/catalog_cubit.dart';
import 'package:sheetal_icecream/features/catalog/cubit/catalog_state.dart';
import 'package:sheetal_icecream/features/catalog/presentation/product_detail_sheet.dart';

class ProductCard extends StatelessWidget {
  const ProductCard({
    super.key,
    required this.product,
    required this.quantity,
    required this.onIncrement,
    required this.onDecrement,
  });

  final Product product;
  final int quantity;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;

  @override
  Widget build(BuildContext context) {
    final outOfStock = product.isOutOfStock;
    return GestureDetector(
      onTap: () => ProductDetailSheet.show(context, product),
      child: Container(
        decoration: BoxDecoration(
          color: outOfStock ? const Color(0xFFFAF8FA) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: outOfStock ? const Color(0xFFE5DDE3) : AppColors.borderPink,
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withValues(alpha: outOfStock ? 0.02 : 0.05),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Image Stack with NEW badge, Out of Stock overlay & Wishlist Heart
            Stack(
              children: [
                Container(
                  height: 112,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    gradient: AppColors.imgCardGradient,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Opacity(
                    opacity: outOfStock ? 0.42 : 1.0,
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Center(
                        child: ProductImage(product: product, showProgress: true),
                      ),
                    ),
                  ),
                ),

                if (outOfStock)
                  Positioned(
                    left: 6,
                    bottom: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1F2937).withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: const Text(
                        'OUT OF STOCK',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 8.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ),

                // NEW Badge
                if (product.isNew && !outOfStock)
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: AppColors.royalPurple,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'NEW',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ),

                // Wishlist Heart Button
                Positioned(
                  top: 2,
                  right: 2,
                  child: BlocBuilder<CatalogCubit, CatalogState>(
                    builder: (context, state) {
                      final isWishlisted = state.isWishlisted(product.id);
                      return GestureDetector(
                        onTap: () {
                          AuthBottomSheet.requireAuth(
                            context,
                            onAuthenticated: () {
                              context.read<CatalogCubit>().toggleWishlist(product.id);
                            },
                          );
                        },
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.85),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            isWishlisted ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                            size: 18,
                            color: isWishlisted ? AppColors.primary : AppColors.softMuted,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),

            const SizedBox(height: 5),

            // Category tag (Kicker)
            Text(
              product.category.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: AppColors.hotPink,
              ),
            ),

            // Product Name
            Text(
              product.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: AppColors.royalPurple,
              ),
            ),

            // Unit / pack hint
            Text(
              product.hasVariants
                  ? 'From ${product.defaultVariant.label}'
                  : product.unit,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.softMuted,
              ),
            ),

            const Spacer(),

            // Price and Stepper/Add
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  product.hasVariants
                      ? 'From ₹${product.fromPrice}'
                      : '₹${product.price}',
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.deepInk,
                  ),
                ),
                if (outOfStock)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFD1D5DB)),
                    ),
                    child: const Text(
                      'Out of stock',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF6B7280),
                      ),
                    ),
                  )
                else
                  QuantityStepper(
                    quantity: quantity,
                    compact: true,
                    onIncrement: () {
                      AuthBottomSheet.requireAuth(
                        context,
                        onAuthenticated: () {
                          // Multi-size: open detail so user picks pack size.
                          if (product.hasVariants) {
                            ProductDetailSheet.show(context, product);
                            return;
                          }
                          onIncrement();
                        },
                      );
                    },
                    onDecrement: onDecrement,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
