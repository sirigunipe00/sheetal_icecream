/// Delivery radius, distance-based fee, and minimum order rules for Sheetal Mart.
///
/// Keep business numbers here so cart / checkout / catalog stay in sync.
class DeliveryPricing {
  DeliveryPricing._();

  /// Hard cap for store → customer delivery (km).
  static const double maxRadiusKm = 5;

  /// Cart item subtotal required before checkout (excludes delivery & handling).
  static const int minOrderSubtotal = 300;

  static const int handlingFeeRupees = 5;

  /// Caps a store's configured radius at [maxRadiusKm].
  static double effectiveRadiusKm(double storeRadiusKm) {
    if (storeRadiusKm <= 0) return maxRadiusKm;
    return storeRadiusKm < maxRadiusKm ? storeRadiusKm : maxRadiusKm;
  }

  /// True when [distanceKm] is within the effective delivery radius.
  static bool isWithinRadius(double? distanceKm, {double? storeRadiusKm}) {
    if (distanceKm == null) return false;
    final maxKm = effectiveRadiusKm(storeRadiusKm ?? maxRadiusKm);
    return distanceKm <= maxKm;
  }

  /// Distance-based delivery fee (₹25 – ₹60) within the 5 km range.
  ///
  /// Tiers:
  /// 0–1 km → ₹25 · 1.1–2 → ₹35 · 2.1–3 → ₹45 · 3.1–4 → ₹52 · 4.1–5 → ₹60
  static int deliveryFeeRupees(double? distanceKm) {
    if (distanceKm == null || distanceKm < 0) return 25;
    if (distanceKm <= 1) return 25;
    if (distanceKm <= 2) return 35;
    if (distanceKm <= 3) return 45;
    if (distanceKm <= 4) return 52;
    if (distanceKm <= maxRadiusKm) return 60;
    return 60;
  }

  static int amountShortOfMinOrder(int subtotal) {
    if (subtotal >= minOrderSubtotal) return 0;
    return minOrderSubtotal - subtotal;
  }

  static bool meetsMinOrder(int subtotal) =>
      subtotal >= minOrderSubtotal;

  static String outOfRangeMessage({double? distanceKm}) {
    if (distanceKm != null && distanceKm > maxRadiusKm) {
      return 'This address is about ${distanceKm.toStringAsFixed(1)} km away. '
          'We deliver only within ${maxRadiusKm.toStringAsFixed(0)} km of the store.';
    }
    return 'This address is outside our ${maxRadiusKm.toStringAsFixed(0)} km '
        'delivery range. Please choose a closer address or store.';
  }

  static String minOrderMessage(int subtotal) {
    final short = amountShortOfMinOrder(subtotal);
    if (short <= 0) {
      return 'Minimum order is ₹$minOrderSubtotal';
    }
    return 'Add ₹$short more to reach the ₹$minOrderSubtotal minimum order';
  }
}
