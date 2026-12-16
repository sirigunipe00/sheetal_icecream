import 'package:flutter/material.dart';
import 'package:sheetal_icecream/features/cart/cubit/orders_cubit.dart';

class CustomerOrderItem {
  const CustomerOrderItem({
    this.id,
    this.orderId,
    this.productId,
    this.variantId,
    required this.productName,
    required this.unitLabel,
    required this.unitPrice,
    required this.quantity,
    required this.lineTotal,
    this.imageUrl,
  });

  final int? id;
  final String? orderId;
  final int? productId;
  final int? variantId;
  final String productName;
  final String unitLabel;
  final int unitPrice;
  final int quantity;
  final int lineTotal;
  final String? imageUrl;

  factory CustomerOrderItem.fromMap(Map<String, dynamic> map) {
    return CustomerOrderItem(
      id: _asInt(map['id']),
      orderId: map['order_id']?.toString(),
      productId: _asInt(map['product_id']),
      variantId: _asInt(map['variant_id']),
      productName: map['product_name']?.toString() ?? 'Ice Cream',
      unitLabel: map['unit_label']?.toString() ?? '',
      unitPrice: _asInt(map['unit_price']) ?? 0,
      quantity: _asInt(map['quantity']) ?? 1,
      lineTotal: _asInt(map['line_total']) ?? 0,
      imageUrl: map['image_url']?.toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (orderId != null) 'order_id': orderId,
      'product_id': productId,
      if (variantId != null && variantId! > 0) 'variant_id': variantId,
      'product_name': productName,
      'unit_label': unitLabel,
      'unit_price': unitPrice,
      'quantity': quantity,
      'line_total': lineTotal,
      if (imageUrl != null) 'image_url': imageUrl,
    };
  }

  static int? _asInt(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString());
  }
}

class CustomerOrder {
  const CustomerOrder({
    required this.id,
    required this.orderNumber,
    required this.userId,
    required this.status,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.subtotal,
    required this.deliveryFee,
    required this.handlingFee,
    required this.total,
    required this.customerName,
    required this.customerPhone,
    required this.addressText,
    this.addressLabel = 'Home',
    this.etaMinutes = 30,
    required this.createdAt,
    this.items = const [],
    this.driverId,
    this.deliveryLat,
    this.deliveryLng,
    this.driverLat,
    this.driverLng,
    this.cancelReason,
    this.partnerDeadlineAt,
    this.partnerSearchRounds = 0,
    this.razorpayPaymentId,
    this.razorpayRefundId,
    this.warehouseId,
    this.warehouseName,
    this.storeStatus = 'pending',
    this.invoiceNumber,
  });

  static const activeStatuses = {
    'awaiting_payment',
    'placed',
    'preparing',
    'out_for_delivery',
  };

  /// Seconds before we expand search / rebroadcast.
  static const partnerExpandAfterSeconds = 120;

  /// Seconds before unassigned order auto-cancels.
  static const partnerCancelAfterSeconds = 300;

  final String id;
  final String orderNumber;
  final String userId;
  final String status;
  final String paymentMethod;
  final String paymentStatus;
  final int subtotal;
  final int deliveryFee;
  final int handlingFee;
  final int total;
  final String customerName;
  final String customerPhone;
  final String addressText;
  final String? addressLabel;
  final int etaMinutes;
  final DateTime createdAt;
  final List<CustomerOrderItem> items;
  final String? driverId;
  final double? deliveryLat;
  final double? deliveryLng;
  /// Mirrored live partner GPS (from drivers → orders).
  final double? driverLat;
  final double? driverLng;
  final String? cancelReason;
  final DateTime? partnerDeadlineAt;
  final int partnerSearchRounds;
  final String? razorpayPaymentId;
  final String? razorpayRefundId;
  final String? warehouseId;
  final String? warehouseName;
  final String storeStatus;
  final String? invoiceNumber;

  bool get isActive => activeStatuses.contains(status.toLowerCase());

  bool get hasDriver => driverId != null && driverId!.isNotEmpty;

  bool get hasDriverLocation => driverLat != null && driverLng != null;

  bool get canTrackLive =>
      isActive && (hasDriver || status.toLowerCase() == 'out_for_delivery');

  bool get isWaitingForPartner =>
      status.toLowerCase() == 'placed' && !hasDriver;

  /// Customer may cancel only before the store accepts.
  /// Once [storeStatus] is `accepted`, cancel is hidden/blocked.
  bool get canCancelBeforePickup {
    final s = status.toLowerCase();
    if (s == 'cancelled' || s == 'delivered' || s == 'out_for_delivery') {
      return false;
    }
    if (storeStatus.toLowerCase() == 'accepted') {
      return false;
    }
    return s == 'awaiting_payment' || s == 'placed' || s == 'preparing';
  }

  bool get isRefundPending =>
      paymentStatus.toLowerCase() == 'refund_pending';

  bool get isRefunded => paymentStatus.toLowerCase() == 'refunded';

  bool get isRefundFailed =>
      paymentStatus.toLowerCase() == 'refund_failed';

  /// Paid cancel that still needs / has a refund in flight or done.
  bool get needsOrHasRefund {
    final ps = paymentStatus.toLowerCase();
    return ps == 'paid' ||
        ps == 'refund_pending' ||
        ps == 'refunded' ||
        ps == 'refund_failed';
  }

  String get refundStatusLabel {
    switch (paymentStatus.toLowerCase()) {
      case 'refunded':
        return 'Refunded to your original payment method';
      case 'refund_pending':
        return 'Refund started — money returns to your original payment method';
      case 'refund_failed':
        return 'Refund pending retry — we will process it shortly';
      case 'paid':
        return status.toLowerCase() == 'cancelled'
            ? 'Refund will start shortly'
            : 'Paid';
      default:
        return '';
    }
  }

  bool get cancelledNoDriver =>
      status.toLowerCase() == 'cancelled' &&
      (cancelReason == 'no_driver_available' ||
          (cancelReason ?? '').contains('no_driver'));

  bool get cancelledStoreNoResponse =>
      status.toLowerCase() == 'cancelled' &&
      (cancelReason == 'store_no_response' ||
          (cancelReason ?? '').contains('store_no_response') ||
          (cancelReason ?? '').contains('No response within 60'));

  DateTime get partnerDeadline =>
      partnerDeadlineAt ??
      createdAt.add(const Duration(seconds: partnerCancelAfterSeconds));

  int get partnerSecondsRemaining {
    final secs = partnerDeadline.difference(DateTime.now()).inSeconds;
    return secs < 0 ? 0 : secs;
  }

  int get partnerAgeSeconds {
    final secs = DateTime.now().difference(createdAt).inSeconds;
    return secs < 0 ? 0 : secs;
  }

  /// searching | expanding | assigned | cancelled
  String get partnerSearchPhase {
    if (hasDriver || status.toLowerCase() != 'placed') {
      if (status.toLowerCase() == 'cancelled') return 'cancelled';
      return 'assigned';
    }
    if (partnerAgeSeconds >= partnerCancelAfterSeconds) return 'cancelled';
    if (partnerAgeSeconds >= partnerExpandAfterSeconds) return 'expanding';
    return 'searching';
  }

  CustomerOrder copyWith({
    String? status,
    String? paymentStatus,
    String? driverId,
    double? deliveryLat,
    double? deliveryLng,
    double? driverLat,
    double? driverLng,
    List<CustomerOrderItem>? items,
    String? cancelReason,
    DateTime? partnerDeadlineAt,
    int? partnerSearchRounds,
    String? razorpayPaymentId,
    String? razorpayRefundId,
    String? warehouseId,
    String? warehouseName,
    String? storeStatus,
    String? invoiceNumber,
  }) {
    return CustomerOrder(
      id: id,
      orderNumber: orderNumber,
      userId: userId,
      status: status ?? this.status,
      paymentMethod: paymentMethod,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      subtotal: subtotal,
      deliveryFee: deliveryFee,
      handlingFee: handlingFee,
      total: total,
      customerName: customerName,
      customerPhone: customerPhone,
      addressText: addressText,
      addressLabel: addressLabel,
      etaMinutes: etaMinutes,
      createdAt: createdAt,
      items: items ?? this.items,
      driverId: driverId ?? this.driverId,
      deliveryLat: deliveryLat ?? this.deliveryLat,
      deliveryLng: deliveryLng ?? this.deliveryLng,
      driverLat: driverLat ?? this.driverLat,
      driverLng: driverLng ?? this.driverLng,
      cancelReason: cancelReason ?? this.cancelReason,
      partnerDeadlineAt: partnerDeadlineAt ?? this.partnerDeadlineAt,
      partnerSearchRounds: partnerSearchRounds ?? this.partnerSearchRounds,
      razorpayPaymentId: razorpayPaymentId ?? this.razorpayPaymentId,
      razorpayRefundId: razorpayRefundId ?? this.razorpayRefundId,
      warehouseId: warehouseId ?? this.warehouseId,
      warehouseName: warehouseName ?? this.warehouseName,
      storeStatus: storeStatus ?? this.storeStatus,
      invoiceNumber: invoiceNumber ?? this.invoiceNumber,
    );
  }

  factory CustomerOrder.fromMap(Map<String, dynamic> map) {
    // Prefer relational order_items (has product_id column), else JSONB items.
    final rawItems = map['order_items'] ?? map['items'];
    final itemsList = <CustomerOrderItem>[];
    if (rawItems is List) {
      for (final raw in rawItems) {
        if (raw is Map) {
          itemsList.add(CustomerOrderItem.fromMap(Map<String, dynamic>.from(raw)));
        }
      }
    }

    final parsedDate = _parseTimestamp(map['created_at']) ?? DateTime.now();

    final id = map['id']?.toString() ?? '';
    final orderNum = map['order_number']?.toString() ??
        (id.length >= 8
            ? 'ORD-${id.substring(0, 8).toUpperCase()}'
            : 'ORD-UNKNOWN');

    final driverRaw = map['driver_id']?.toString();
    final driverId =
        (driverRaw == null || driverRaw.isEmpty || driverRaw == 'null')
            ? null
            : driverRaw;

    return CustomerOrder(
      id: id,
      orderNumber: orderNum,
      userId: map['user_id']?.toString() ?? '',
      status: map['status']?.toString() ?? 'placed',
      paymentMethod: map['payment_method']?.toString() ?? 'online',
      paymentStatus: map['payment_status']?.toString() ?? 'pending',
      subtotal: map['subtotal'] is num ? (map['subtotal'] as num).round() : 0,
      deliveryFee: map['delivery_fee'] is num ? (map['delivery_fee'] as num).round() : 0,
      handlingFee: map['handling_fee'] is num ? (map['handling_fee'] as num).round() : 0,
      total: map['total'] is num
          ? (map['total'] as num).round()
          : (map['grand_total'] is num ? (map['grand_total'] as num).round() : 0),
      customerName: map['customer_name']?.toString() ?? '',
      customerPhone: map['customer_phone']?.toString() ?? '',
      addressText: map['address_text']?.toString() ??
          map['delivery_address']?.toString() ??
          '',
      addressLabel: map['address_label']?.toString() ?? 'Home',
      etaMinutes: map['eta_minutes'] is num ? (map['eta_minutes'] as num).toInt() : 30,
      createdAt: parsedDate,
      items: itemsList,
      driverId: driverId,
      deliveryLat: _asDouble(map['delivery_lat']),
      deliveryLng: _asDouble(map['delivery_lng']),
      driverLat: _asDouble(map['driver_lat']),
      driverLng: _asDouble(map['driver_lng']),
      cancelReason: map['cancel_reason']?.toString(),
      partnerDeadlineAt: _parseTimestamp(map['partner_deadline_at']),
      partnerSearchRounds: map['partner_search_rounds'] is num
          ? (map['partner_search_rounds'] as num).toInt()
          : int.tryParse('${map['partner_search_rounds'] ?? ''}') ?? 0,
      razorpayPaymentId: map['razorpay_payment_id']?.toString(),
      razorpayRefundId: map['razorpay_refund_id']?.toString(),
      warehouseId: map['warehouse_id']?.toString(),
      warehouseName: map['warehouse_name']?.toString(),
      storeStatus: map['store_status']?.toString() ?? 'pending',
      invoiceNumber: map['invoice_number']?.toString(),
    );
  }

  static double? _asDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }

  Map<String, dynamic> toMap() {
    return {
      'order_number': orderNumber,
      'user_id': userId,
      'status': status,
      'payment_method': paymentMethod,
      'payment_status': paymentStatus,
      'subtotal': subtotal,
      'delivery_fee': deliveryFee,
      'handling_fee': handlingFee,
      'total': total,
      'customer_name': customerName,
      'customer_phone': customerPhone,
      'delivery_address': addressText,
      'items': items.map((i) => i.toMap()).toList(),
      'created_at': createdAt.toIso8601String(),
    };
  }

  /// Converts this order to the legacy in-memory [StoreOrder] format
  StoreOrder toStoreOrder() {
    final lines = items.isNotEmpty
        ? items.map((i) => '${i.quantity} × ${i.productName} (${i.unitLabel})').toList()
        : <String>['Order #$orderNumber'];

    return StoreOrder(
      number: orderNumber,
      date: formattedDateShort,
      lines: lines,
      total: total,
      address: '$customerName, $customerPhone\n$addressText',
      payment: 'Online',
    );
  }

  String get statusLabel {
    switch (status.toLowerCase()) {
      case 'awaiting_payment':
        return 'Awaiting Payment';
      case 'placed':
        return 'Order Placed';
      case 'preparing':
        return 'Preparing';
      case 'out_for_delivery':
        return 'Out for Delivery';
      case 'delivered':
        return 'Delivered';
      case 'cancelled':
        return 'Cancelled';
      default:
        return status.toUpperCase();
    }
  }

  Color get statusColor {
    switch (status.toLowerCase()) {
      case 'awaiting_payment':
        return const Color(0xFF0F766E); // Teal
      case 'placed':
        return const Color(0xFF2563EB); // Vibrant Blue
      case 'preparing':
        return const Color(0xFFD97706); // Amber
      case 'out_for_delivery':
        return const Color(0xFF7C3AED); // Purple
      case 'delivered':
        return const Color(0xFF16A34A); // Green
      case 'cancelled':
        return const Color(0xFFDC2626); // Red
      default:
        return Colors.grey;
    }
  }

  String get paymentStatusLabel {
    switch (paymentStatus.toLowerCase()) {
      case 'paid':
        return 'Paid';
      case 'failed':
        return 'Failed';
      case 'pending':
      default:
        return 'Payment pending';
    }
  }

  String get formattedDate {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final m = months[createdAt.month - 1];
    final d = createdAt.day.toString().padLeft(2, '0');
    final y = createdAt.year;
    final hour = createdAt.hour % 12 == 0 ? 12 : createdAt.hour % 12;
    final min = createdAt.minute.toString().padLeft(2, '0');
    final ampm = createdAt.hour >= 12 ? 'PM' : 'AM';
    return '$d $m $y, $hour:$min $ampm';
  }

  String get formattedDateShort {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final m = months[createdAt.month - 1];
    return '$m ${createdAt.day}, ${createdAt.year}';
  }

  /// Parses Supabase timestamptz into device-local time (IST on India phones).
  static DateTime? _parseTimestamp(dynamic raw) {
    if (raw == null) return null;
    var text = raw.toString().trim();
    if (text.isEmpty) return null;
    // CSV / some drivers use "2026-11-13 06:33:55.516899+00"
    text = text.replaceFirst(' ', 'T');
    if (text.endsWith('+00')) text = '${text}00';
    if (text.endsWith('-00')) text = '${text}00';
    if (RegExp(r'[+-]\d{2}$').hasMatch(text)) {
      text = '$text:00';
    }
    try {
      return DateTime.parse(text).toLocal();
    } catch (_) {
      return null;
    }
  }
}

