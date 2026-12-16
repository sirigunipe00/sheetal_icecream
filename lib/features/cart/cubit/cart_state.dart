import 'package:equatable/equatable.dart';
import 'package:sheetal_icecream/core/delivery/delivery_pricing.dart';
import 'package:sheetal_icecream/data/models/product.dart';

class CartLine extends Equatable {
  const CartLine({
    required this.product,
    required this.quantity,
    this.variant,
  });

  final Product product;
  final int quantity;
  final ProductVariant? variant;

  int get unitPrice => variant?.price ?? product.price;

  String get unitLabel => variant?.label ?? product.unit;

  int get variantId => variant?.id ?? 0;

  int get lineTotal => unitPrice * quantity;

  @override
  List<Object?> get props => [product, quantity, variant];
}

class CartState extends Equatable {
  const CartState({this.lines = const []});

  final List<CartLine> lines;

  bool get isEmpty => lines.isEmpty;

  int get itemCount => lines.fold(0, (sum, line) => sum + line.quantity);

  int get subtotal => lines.fold(0, (sum, line) => sum + line.lineTotal);

  /// Distance-based delivery fee (₹25–₹60). Pass store→customer km when known.
  int deliveryFeeForDistance(double? distanceKm) {
    if (subtotal == 0) return 0;
    return DeliveryPricing.deliveryFeeRupees(distanceKm);
  }

  /// Fallback when distance is unknown (uses base ₹25 tier).
  int get deliveryFee => deliveryFeeForDistance(null);

  int get handlingFee =>
      subtotal == 0 ? 0 : DeliveryPricing.handlingFeeRupees;

  int totalForDistance(double? distanceKm) =>
      subtotal + deliveryFeeForDistance(distanceKm) + handlingFee;

  int get total => totalForDistance(null);

  bool get meetsMinOrder => DeliveryPricing.meetsMinOrder(subtotal);

  int get amountShortOfMinOrder =>
      DeliveryPricing.amountShortOfMinOrder(subtotal);

  int quantityOf(int productId, {int variantId = 0}) {
    for (final line in lines) {
      if (line.product.id == productId && line.variantId == variantId) {
        return line.quantity;
      }
    }
    return 0;
  }

  /// Total qty across all size variants of a product (for card badge).
  int quantityOfProduct(int productId) {
    var total = 0;
    for (final line in lines) {
      if (line.product.id == productId) total += line.quantity;
    }
    return total;
  }

  @override
  List<Object?> get props => [lines];
}
