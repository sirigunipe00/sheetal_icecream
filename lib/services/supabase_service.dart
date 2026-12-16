import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sheetal_icecream/core/network/supabase_retry.dart';
import 'package:sheetal_icecream/data/models/order.dart';
import 'package:sheetal_icecream/data/models/user_address.dart';
import 'package:sheetal_icecream/features/cart/cubit/cart_state.dart';


class SupabaseGate {
  static bool get ready {
    try {
      return Supabase.instance.isInitialized;
    } catch (_) {
      return false;
    }
  }
}

class SupabaseService {
  SupabaseService._();
  static final SupabaseService instance = SupabaseService._();

  SupabaseClient get _client => Supabase.instance.client;

  static String? _guestId;


  String get currentUserId {
    final user = _client.auth.currentUser;
    if (user != null) return user.id;
    _guestId ??= 'guest_device_user';
    return _guestId!;
  }

  bool get isSignedIn {
    if (!SupabaseGate.ready) return false;
    try {
      return _client.auth.currentUser != null;
    } catch (_) {
      return false;
    }
  }

  Stream<List<Map<String, dynamic>>> streamCart() {
    if (!SupabaseGate.ready) return const Stream.empty();
    return _client
        .from('cart_items')
        .stream(primaryKey: ['id'])
        .eq('user_id', currentUserId);
  }


  Stream<Set<int>> streamWishlist() {
    if (!SupabaseGate.ready) return const Stream.empty();
    return _client
        .from('wishlist')
        .stream(primaryKey: ['id'])
        .eq('user_id', currentUserId)
        .map((rows) => rows.map((r) => (r['product_id'] as num).toInt()).toSet());
  }


  Future<T> _retry<T>(Future<T> Function() action, {int maxAttempts = 5}) {
    return withSupabaseRetry(action, maxAttempts: maxAttempts);
  }


  Future<Map<(int, int), int>> fetchCart() async {
    if (!SupabaseGate.ready) return {};
    try {
      return await _retry(() async {
        final data = await _client
            .from('cart_items')
            .select('product_id, quantity, variant_id')
            .eq('user_id', currentUserId);

        final Map<(int, int), int> quantities = {};
        for (final row in (data as List)) {
          final pid = (row['product_id'] as num).toInt();
          final qty = (row['quantity'] as num).toInt();
          final vid = (row['variant_id'] as num?)?.toInt() ?? 0;
          quantities[(pid, vid)] = qty;
        }
        return quantities;
      });
    } catch (e) {
      debugPrint('Error fetching cart (trying legacy): $e');
      try {
        final data = await _client
            .from('cart_items')
            .select('product_id, quantity')
            .eq('user_id', currentUserId);
        final Map<(int, int), int> quantities = {};
        for (final row in (data as List)) {
          final pid = (row['product_id'] as num).toInt();
          final qty = (row['quantity'] as num).toInt();
          quantities[(pid, 0)] = qty;
        }
        return quantities;
      } catch (e2) {
        debugPrint('Error fetching cart from Supabase: $e2');
        return {};
      }
    }
  }

  /// Updates or removes an item in the Supabase cart immediately.
  /// [variantId] 0 = single-size product / legacy rows.
  Future<void> setCartQuantity(
    int productId,
    int quantity, {
    int variantId = 0,
  }) async {
    if (!SupabaseGate.ready) return;
    try {
      if (quantity <= 0) {
        var query = _client
            .from('cart_items')
            .delete()
            .eq('user_id', currentUserId)
            .eq('product_id', productId);
        query = query.eq('variant_id', variantId);
        await query;
        debugPrint(
          '[Cart] Removed product $productId variant $variantId immediately',
        );
      } else {
        try {
          await _client.from('cart_items').upsert(
            {
              'user_id': currentUserId,
              'product_id': productId,
              'variant_id': variantId,
              'quantity': quantity,
              'updated_at': DateTime.now().toIso8601String(),
            },
            onConflict: 'user_id,product_id,variant_id',
          );
        } catch (_) {
          // Legacy cart without variant_id column / unique constraint.
          await _client.from('cart_items').upsert(
            {
              'user_id': currentUserId,
              'product_id': productId,
              'quantity': quantity,
              'updated_at': DateTime.now().toIso8601String(),
            },
            onConflict: 'user_id,product_id',
          );
        }
        debugPrint(
          '[Cart] Upserted product $productId variant $variantId qty $quantity',
        );
      }
    } catch (e, stack) {
      debugPrint('[Cart Error] Could not update cart in Supabase: $e\n$stack');
    }
  }

  Future<void> clearCart() async {
    if (!SupabaseGate.ready) return;
    try {
      await _retry(() async {
        await _client.from('cart_items').delete().eq('user_id', currentUserId);
        debugPrint('[Cart] Cleared cart in Supabase');
      });
    } catch (e) {
      debugPrint('[Cart Error] Could not clear cart in Supabase: $e');
    }
  }

 
  Future<Set<int>> fetchWishlist() async {
    if (!SupabaseGate.ready) return {};
    try {
      return await _retry(() async {
        final data = await _client
            .from('wishlist')
            .select('product_id')
            .eq('user_id', currentUserId);

        final Set<int> result = {};
        for (final row in (data as List)) {
          result.add((row['product_id'] as num).toInt());
        }
        return result;
      });
    } catch (e) {
      debugPrint('[Wishlist Error] Could not fetch wishlist from Supabase: $e');
      return {};
    }
  }

  /// Toggles wishlist status in Supabase
  Future<void> toggleWishlist(int productId, bool isCurrentlyWishlisted) async {
    if (!SupabaseGate.ready) return;
    try {
      await _retry(() async {
        if (isCurrentlyWishlisted) {
          await _client
              .from('wishlist')
              .delete()
              .eq('user_id', currentUserId)
              .eq('product_id', productId);
          debugPrint('[Wishlist] Removed product $productId from Supabase');
        } else {
          final existing = await _client
              .from('wishlist')
              .select('id')
              .eq('user_id', currentUserId)
              .eq('product_id', productId)
              .maybeSingle();

          if (existing == null) {
            await _client.from('wishlist').insert({
              'user_id': currentUserId,
              'product_id': productId,
            });
            debugPrint('[Wishlist] Added product $productId to Supabase');
          }
        }
      });
    } catch (e) {
      debugPrint('[Wishlist Error] Could not toggle wishlist in Supabase: $e');
    }
  }

  // ---------------------------------------------------------------------
  // Address Operations
  // ---------------------------------------------------------------------

  /// Fetches saved addresses for current user from Supabase
  Future<List<UserAddress>> fetchAddresses() async {
    if (!SupabaseGate.ready || !isSignedIn) return [];
    try {
      return await _retry(() async {
        final data = await _client
            .from('addresses')
            .select()
            .eq('user_id', currentUserId)
            .order('is_default', ascending: false)
            .order('created_at', ascending: false);

        final list = (data as List)
            .map((row) => UserAddress.fromMap(row as Map<String, dynamic>))
            .toList();
        return list;
      });
    } catch (e) {
      debugPrint('[Address Error] Could not fetch addresses: $e');
      return [];
    }
  }

  Future<UserAddress?> saveAddress(UserAddress address) async {
    if (!SupabaseGate.ready || !isSignedIn) return null;
    try {
      return await _retry(() async {
        final payload = address.toMap();
        payload['user_id'] = currentUserId;
        if (address.id.isEmpty) {
          payload.remove('id');
        }

        final res = await _client
            .from('addresses')
            .upsert(payload)
            .select()
            .single();

        return UserAddress.fromMap(res);
      });
    } catch (e) {
      debugPrint('[Address Error] Could not save address: $e');
      rethrow;
    }
  }

  /// Sets an address as default and unsets others
  Future<void> setDefaultAddress(String addressId) async {
    if (!SupabaseGate.ready || !isSignedIn) return;
    try {
      await _retry(() async {
        // Unset previous defaults
        await _client
            .from('addresses')
            .update({'is_default': false})
            .eq('user_id', currentUserId)
            .eq('is_default', true);

        // Set target address as default
        await _client
            .from('addresses')
            .update({'is_default': true})
            .eq('user_id', currentUserId)
            .eq('id', addressId);
      });
    } catch (e) {
      debugPrint('[Address Error] Could not set default address: $e');
      rethrow;
    }
  }

  /// Deletes an address
  Future<void> deleteAddress(String addressId) async {
    if (!SupabaseGate.ready || !isSignedIn) return;
    try {
      await _retry(() async {
        await _client
            .from('addresses')
            .delete()
            .eq('user_id', currentUserId)
            .eq('id', addressId);
      });
    } catch (e) {
      debugPrint('[Address Error] Could not delete address: $e');
      rethrow;
    }
  }


  Future<String> allocateOrderNumber() async {
    if (!SupabaseGate.ready) {
      throw Exception('Supabase is not initialized');
    }
    try {
      final raw = await _client.rpc('next_order_number');
      final value = raw?.toString().trim() ?? '';
      if (value.startsWith('ORD-')) return value;
    } catch (e) {
      debugPrint('[Order] next_order_number RPC failed: $e');
    }
    throw Exception(
      'Order number sequence is not set up. '
      'Run supabase/order_number_sequence.sql in Supabase.',
    );
  }

  /// Creates a new order in Supabase.
  /// Stores each line's [product_id] in:
  /// 1) `orders.items` JSONB
  /// 2) `order_items` rows (when that table exists)
  ///
  /// [orderNumber] is optional; when omitted, allocates `ORD-YYYYMMDD-#####`.
  Future<CustomerOrder> createOrder({
    String? orderNumber,
    required String customerName,
    required String customerPhone,
    required String addressText,
    String addressLabel = 'Home',
    required int subtotal,
    required int deliveryFee,
    required int handlingFee,
    required int total,
    String paymentMethod = 'online',
    required List<CartLine> lines,
    double? latitude,
    double? longitude,
    String? warehouseId,
  }) async {
    if (!SupabaseGate.ready) {
      throw Exception('Supabase is not initialized');
    }
    if (lines.isEmpty) {
      throw Exception('Cannot place an empty order');
    }
    for (final line in lines) {
      if (line.product.id <= 0) {
        throw Exception(
          'Missing product_id for "${line.product.name}". Cannot place order.',
        );
      }
    }

    final userId = currentUserId;
    return await _retry(() async {
      final active = await fetchActiveOrder();
      if (active != null) {
        throw Exception(
          'You already have an active order (#${active.orderNumber}). '
          'Please wait until it is delivered before placing another.',
        );
      }

      final resolvedOrderNumber =
          (orderNumber != null && orderNumber.trim().isNotEmpty)
              ? orderNumber.trim()
              : await allocateOrderNumber();

      // Build items json array — product_id is required on every line.
      final itemsPayload = [
        for (final line in lines)
          {
            'product_id': line.product.id,
            if (line.variantId > 0) 'variant_id': line.variantId,
            'product_name': line.product.name,
            'unit_label': line.unitLabel,
            'unit_price': line.unitPrice,
            'quantity': line.quantity,
            'line_total': line.lineTotal,
            if (line.product.image != null) 'image_url': line.product.image,
          }
      ];

      // Exact columns matching public.orders table in Supabase
      final orderPayload = <String, dynamic>{
        'order_number': resolvedOrderNumber,
        'user_id': userId,
        'customer_name': customerName,
        'customer_phone': customerPhone,
        'delivery_address': addressText,
        // Online prepaid: hold as awaiting_payment until Razorpay verifies.
        'status': 'awaiting_payment',
        'payment_method': 'online',
        'payment_status': 'pending',
        'subtotal': subtotal,
        'delivery_fee': deliveryFee,
        'handling_fee': handlingFee,
        'total': total,
        'items': itemsPayload,
      };
      if (latitude != null && longitude != null) {
        orderPayload['delivery_lat'] = latitude;
        orderPayload['delivery_lng'] = longitude;
      }
      if (warehouseId != null && warehouseId.isNotEmpty) {
        orderPayload['warehouse_id'] = warehouseId;
      }

      Map<String, dynamic> orderRes;
      try {
        orderRes = await _client.from('orders').insert(orderPayload).select().single();
      } catch (error) {
        final message = error.toString();
        // Older DBs may not allow awaiting_payment — fall back to placed.
        if (paymentMethod == 'online' &&
            (message.contains('awaiting_payment') ||
                message.contains('status') ||
                message.contains('check'))) {
          orderPayload['status'] = 'placed';
          try {
            orderRes =
                await _client.from('orders').insert(orderPayload).select().single();
          } catch (error2) {
            final message2 = error2.toString();
            final missingLocation = orderPayload.containsKey('delivery_lat') &&
                (message2.contains('delivery_lat') ||
                    message2.contains('delivery_lng') ||
                    message2.contains('PGRST204'));
            if (!missingLocation) rethrow;
            orderPayload.remove('delivery_lat');
            orderPayload.remove('delivery_lng');
            orderRes =
                await _client.from('orders').insert(orderPayload).select().single();
          }
        } else {
          final missingLocation = orderPayload.containsKey('delivery_lat') &&
              (message.contains('delivery_lat') ||
                  message.contains('delivery_lng') ||
                  message.contains('PGRST204'));
          if (!missingLocation) rethrow;
          orderPayload.remove('delivery_lat');
          orderPayload.remove('delivery_lng');
          orderRes =
              await _client.from('orders').insert(orderPayload).select().single();
        }
      }

      final orderId = orderRes['id']?.toString();
      if (orderId != null && orderId.isNotEmpty) {
        await _insertOrderItems(orderId: orderId, lines: lines);
      }

      debugPrint(
        '[Order Success] Order $resolvedOrderNumber placed with '
        '${lines.length} items (product_ids: '
        '${lines.map((l) => l.product.id).join(', ')})',
      );

      final map = Map<String, dynamic>.from(orderRes);
      // Prefer the payload we just wrote so product_id is always present
      // even if the select projection omits nested keys.
      map['items'] = itemsPayload;
      return CustomerOrder.fromMap(map);
    });
  }

  /// Edge Function creates Razorpay order; returns public key_id (secret stays server-side).
  Future<({
    String keyId,
    String razorpayOrderId,
    int amountPaise,
    String name,
    String description,
  })> createRazorpaySession({required String orderId}) async {
    if (!SupabaseGate.ready) {
      throw Exception('Supabase is not initialized');
    }
    try {
      final res = await _client.functions.invoke(
        'create-razorpay-order',
        body: {'order_id': orderId},
      );
      final data = res.data;
      if (data is! Map) {
        throw Exception('Could not start online payment');
      }
      final map = Map<String, dynamic>.from(data);
      if (map['ok'] != true) {
        throw Exception(_friendlyPaymentError(map['error']?.toString()));
      }
      final keyId = map['key_id']?.toString() ?? '';
      final rpOrder = map['razorpay_order_id']?.toString() ?? '';
      final amount = map['amount'];
      if (keyId.isEmpty || rpOrder.isEmpty || amount is! num) {
        throw Exception('Invalid payment session from server');
      }
      return (
        keyId: keyId,
        razorpayOrderId: rpOrder,
        amountPaise: amount.toInt(),
        name: map['name']?.toString() ?? 'Sheetal Ice Cream',
        description: map['description']?.toString() ?? 'Order',
      );
    } catch (e) {
      throw Exception(_friendlyPaymentError(e.toString()));
    }
  }

  String _friendlyPaymentError(String? raw) {
    final text = (raw ?? '').toLowerCase();
    if (text.contains('razorpay_key') || text.contains('secrets missing')) {
      return 'Online payment is not configured yet. '
          'Ask admin to set RAZORPAY secrets in Supabase Edge Functions.';
    }
    if (text.contains('function not found') || text.contains('404')) {
      return 'Payment service is not deployed. '
          'Deploy create-razorpay-order Edge Function.';
    }
    if (text.contains('unauthorized') || text.contains('401')) {
      return 'Please sign in again, then retry online payment.';
    }
    if (isTransientNetworkError(raw ?? '')) {
      return 'Network issue while starting payment. Please try again.';
    }
    final cleaned = (raw ?? 'Payment init failed')
        .replaceFirst(RegExp(r'^Exception:\s*'), '')
        .replaceFirst(RegExp(r'^FunctionsHttpException\([^)]*\)\s*'), '');
    if (cleaned.contains('RAZORPAY_KEY')) {
      return 'Online payment is not configured yet. '
          'Set RAZORPAY_KEY_ID and RAZORPAY_KEY_SECRET in Supabase secrets.';
    }
    return cleaned.length > 180 ? 'Could not start online payment.' : cleaned;
  }

  /// Verifies signature on server and sets payment_status paid / failed.
  /// Returns true when the order ends up **paid** (including Razorpay reconcile).
  Future<bool> verifyRazorpayPayment({
    required String orderId,
    required bool success,
    String? razorpayOrderId,
    String? razorpayPaymentId,
    String? razorpaySignature,
    String? failReason,
    bool reconcile = false,
  }) async {
    if (!SupabaseGate.ready) return false;
    try {
      final res = await _client.functions.invoke(
        'verify-razorpay-payment',
        body: {
          'order_id': orderId,
          'success': success,
          'reconcile': reconcile,
          'razorpay_order_id': ?razorpayOrderId,
          'razorpay_payment_id': ?razorpayPaymentId,
          'razorpay_signature': ?razorpaySignature,
          'fail_reason': ?failReason,
        },
      );
      if (_paymentPaidFromResponse(res.data)) return true;
    } catch (e) {
      debugPrint('[Razorpay] verify failed: $e');
      // Non-2xx still may include paid / needs_retry in the body.
      final details = _mapFromDynamic(e);
      if (_paymentPaidFromResponse(details)) return true;
    }

    // Last resort: order row may already be marked paid by a prior attempt.
    final order = await fetchOrderById(orderId);
    return order?.paymentStatus.toLowerCase() == 'paid';
  }

  /// Soft reconcile with retries (UPI capture can lag behind the SDK dialog).
  Future<bool> reconcileRazorpayPayment({
    required String orderId,
    String? razorpayOrderId,
    String? razorpayPaymentId,
    String? failReason,
    int attempts = 4,
  }) async {
    for (var i = 0; i < attempts; i++) {
      if (i > 0) {
        await Future<void>.delayed(Duration(milliseconds: 1200 * i));
      }
      final paid = await verifyRazorpayPayment(
        orderId: orderId,
        success: false,
        razorpayOrderId: razorpayOrderId,
        razorpayPaymentId: razorpayPaymentId,
        failReason: failReason ?? 'reconcile',
        reconcile: true,
      );
      if (paid) return true;
      final order = await fetchOrderById(orderId);
      if (order?.paymentStatus.toLowerCase() == 'paid') return true;
    }
    return false;
  }

  bool _paymentPaidFromResponse(dynamic data) {
    final map = _mapFromDynamic(data);
    if (map == null) return false;
    return map['payment_status']?.toString() == 'paid' ||
        (map['ok'] == true && map['already'] == true);
  }

  Map<String, dynamic>? _mapFromDynamic(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    try {
      final details = (data as dynamic).details;
      if (details is Map) return Map<String, dynamic>.from(details);
    } catch (_) {}
    return null;
  }

  /// Customer cancels before pickup (placed / preparing / awaiting_payment).
  /// Idempotent if already cancelled. Triggers Razorpay refund when paid.
  Future<CustomerOrder> cancelCustomerOrder(
    String orderId, {
    String reason = 'cancelled_by_customer',
  }) async {
    if (!SupabaseGate.ready) {
      throw Exception('Supabase is not initialized');
    }
    try {
      final data = await _client.rpc(
        'cancel_customer_order',
        params: {
          'p_order_id': orderId,
          'p_reason': reason,
        },
      );
      debugPrint('[Cancel] RPC response type=${data.runtimeType} data=$data');

      CustomerOrder? parsed;
      if (data is Map) {
        parsed = CustomerOrder.fromMap(Map<String, dynamic>.from(data));
      } else if (data is List && data.isNotEmpty && data.first is Map) {
        parsed = CustomerOrder.fromMap(
          Map<String, dynamic>.from(data.first as Map),
        );
      }

      // Always re-read so UI matches DB even if RPC payload is odd.
      var refreshed = await fetchOrderById(orderId);
      if (refreshed != null &&
          refreshed.status.toLowerCase() == 'cancelled') {
        refreshed = await _ensureRefundIfNeeded(refreshed);
        return refreshed;
      }
      if (parsed != null && parsed.status.toLowerCase() == 'cancelled') {
        return await _ensureRefundIfNeeded(parsed);
      }
      if (refreshed != null) {
        throw Exception(
          'Cancel did not complete (status: ${refreshed.status}). Try again.',
        );
      }
      throw Exception('Could not cancel order');
    } catch (e) {
      debugPrint('[Cancel] failed: $e');
      final text = e.toString().toLowerCase();
      if (text.contains('pgrst202') ||
          text.contains('could not find the function') ||
          text.contains('schema cache')) {
        throw Exception(
          'Cancel is not set up on the server yet. Ask admin to run '
          'supabase/order_refunds.sql in Supabase.',
        );
      }
      if (text.contains('already picked up')) {
        throw Exception('Order already picked up and cannot be cancelled.');
      }
      if (text.contains('cannot be cancelled')) {
        throw Exception('This order cannot be cancelled right now.');
      }
      if (text.contains('please log in') || text.contains('28000')) {
        throw Exception('Please sign in again, then cancel the order.');
      }
      rethrow;
    }
  }

  /// Calls Edge Function to refund a cancelled paid order (idempotent).
  Future<CustomerOrder> requestOrderRefund(String orderId) async {
    if (!SupabaseGate.ready) {
      throw Exception('Supabase is not initialized');
    }
    try {
      await _client.functions.invoke(
        'refund-razorpay-payment',
        body: {'order_id': orderId},
      );
    } catch (e) {
      debugPrint('[Refund] invoke failed: $e');
    }
    final refreshed = await fetchOrderById(orderId);
    if (refreshed != null) return refreshed;
    throw Exception('Could not refresh order after refund');
  }

  /// If cancelled + paid/refund_pending, kick the refund Edge Function once.
  Future<CustomerOrder> _ensureRefundIfNeeded(CustomerOrder order) async {
    final ps = order.paymentStatus.toLowerCase();
    final needs = order.status.toLowerCase() == 'cancelled' &&
        (ps == 'paid' || ps == 'refund_pending' || ps == 'refund_failed') &&
        (order.razorpayPaymentId?.isNotEmpty ?? false) &&
        (order.razorpayRefundId == null || order.razorpayRefundId!.isEmpty);
    if (!needs) return order;
    try {
      return await requestOrderRefund(order.id);
    } catch (e) {
      debugPrint('[Refund] ensure failed: $e');
      return order;
    }
  }

  /// Persists line items (with product_id) into public.order_items when available.
  Future<void> _insertOrderItems({
    required String orderId,
    required List<CartLine> lines,
  }) async {
    final rows = [
      for (final line in lines)
        {
          'order_id': orderId,
          'product_id': line.product.id,
          if (line.variantId > 0) 'variant_id': line.variantId,
          'product_name': line.product.name,
          'unit_label': line.unitLabel,
          'unit_price': line.unitPrice,
          'quantity': line.quantity,
          'line_total': line.lineTotal,
          if (line.product.image != null) 'image_url': line.product.image,
        }
    ];

    try {
      await _client.from('order_items').insert(rows);
      debugPrint(
        '[Order Items] Saved ${rows.length} rows with product_id for order $orderId',
      );
    } catch (e) {
      // orders.items JSONB already has product_id; order_items is optional.
      debugPrint(
        '[Order Items] Skipped order_items insert (table may be missing): $e',
      );
    }
  }

  /// Fetches orders for the currently authenticated user.
  /// Uses `orders.items` JSONB (no order_items embed — FK often missing in schema cache).
  Future<List<CustomerOrder>> fetchUserOrders() async {
    if (!SupabaseGate.ready || !isSignedIn) return [];
    try {
      return await _retry(() async {
        final data = await _client
            .from('orders')
            .select()
            .eq('user_id', currentUserId)
            .order('created_at', ascending: false);

        final list = (data as List)
            .map((row) => CustomerOrder.fromMap(Map<String, dynamic>.from(row as Map)))
            .toList();
        list.sort(_compareOrdersNewestFirst);
        return list;
      });
    } catch (e) {
      debugPrint('[Orders Error] Could not fetch user orders: $e');
      return [];
    }
  }

  /// Latest order that is still in progress (blocks a second checkout).
  Future<CustomerOrder?> fetchActiveOrder() async {
    if (!SupabaseGate.ready || !isSignedIn) return null;
    try {
      final data = await _client
          .from('orders')
          .select()
          .eq('user_id', currentUserId)
          .inFilter('status', CustomerOrder.activeStatuses.toList())
          .order('created_at', ascending: false)
          .limit(1);
      final list = data as List;
      if (list.isEmpty) return null;
      return CustomerOrder.fromMap(Map<String, dynamic>.from(list.first as Map));
    } catch (e) {
      debugPrint('[Orders] fetchActiveOrder failed: $e');
      return null;
    }
  }

  Future<CustomerOrder?> fetchOrderById(String orderId) async {
    if (!SupabaseGate.ready || !isSignedIn || orderId.isEmpty) return null;
    try {
      final row = await _client
          .from('orders')
          .select()
          .eq('id', orderId)
          .eq('user_id', currentUserId)
          .maybeSingle();
      if (row == null) return null;
      return CustomerOrder.fromMap(Map<String, dynamic>.from(row));
    } catch (e) {
      debugPrint('[Orders] fetchOrderById failed: $e');
      return null;
    }
  }

  /// Newest first; active orders win ties so “Track” stays visible on top.
  static int _compareOrdersNewestFirst(CustomerOrder a, CustomerOrder b) {
    final byTime = b.createdAt.compareTo(a.createdAt);
    if (byTime != 0) return byTime;
    if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
    return b.orderNumber.compareTo(a.orderNumber);
  }

  /// Rebroadcast / auto-cancel when no partner accepts (see no_driver_timeout.sql).
  /// Returns phase: searching | expanding | assigned | cancelled
  Future<({
    String phase,
    String status,
    String? cancelReason,
    int? secondsRemaining,
  })> processPartnerSearch(String orderId) async {
    if (!SupabaseGate.ready || orderId.isEmpty) {
      return (
        phase: 'searching',
        status: 'placed',
        cancelReason: null,
        secondsRemaining: null,
      );
    }
    try {
      final res = await _client.rpc(
        'process_partner_search',
        params: {'p_order_id': orderId},
      );
      if (res is Map) {
        final map = Map<String, dynamic>.from(res);
        return (
          phase: map['phase']?.toString() ?? 'searching',
          status: map['status']?.toString() ?? 'placed',
          cancelReason: map['cancel_reason']?.toString(),
          secondsRemaining: map['seconds_remaining'] is num
              ? (map['seconds_remaining'] as num).toInt()
              : int.tryParse('${map['seconds_remaining'] ?? ''}'),
        );
      }
    } catch (e) {
      debugPrint('[PartnerSearch] RPC unavailable, using client fallback: $e');
    }
    return _partnerSearchClientFallback(orderId);
  }

  /// Works even before SQL RPC is deployed (direct cancel after 5 minutes).
  Future<({
    String phase,
    String status,
    String? cancelReason,
    int? secondsRemaining,
  })> _partnerSearchClientFallback(String orderId) async {
    final order = await fetchOrderById(orderId);
    if (order == null) {
      return (
        phase: 'searching',
        status: 'placed',
        cancelReason: null,
        secondsRemaining: null,
      );
    }
    if (order.hasDriver || order.status.toLowerCase() != 'placed') {
      return (
        phase: order.status.toLowerCase() == 'cancelled' ? 'cancelled' : 'assigned',
        status: order.status,
        cancelReason: order.cancelReason,
        secondsRemaining: 0,
      );
    }
    final remaining = order.partnerSecondsRemaining;
    if (remaining <= 0 ||
        order.partnerAgeSeconds >= CustomerOrder.partnerCancelAfterSeconds) {
      try {
        await _client.from('orders').update({
          'status': 'cancelled',
          'cancel_reason': 'no_driver_available',
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', orderId).eq('status', 'placed');
      } catch (e) {
        debugPrint('[PartnerSearch] client cancel failed: $e');
      }
      return (
        phase: 'cancelled',
        status: 'cancelled',
        cancelReason: 'no_driver_available',
        secondsRemaining: 0,
      );
    }
    return (
      phase: order.partnerAgeSeconds >= CustomerOrder.partnerExpandAfterSeconds
          ? 'expanding'
          : 'searching',
      status: 'placed',
      cancelReason: null,
      secondsRemaining: remaining,
    );
  }

  /// Live partner pin + contact for an order (RPC → order mirror → drivers table).
  /// [lat]/[lng] may be null when the partner is assigned but GPS is not ready yet.
  Future<({double? lat, double? lng, String? name, String? phone})?>
      fetchOrderLiveLocation(String orderId, {String? driverId}) async {
    if (!SupabaseGate.ready || orderId.isEmpty) return null;

    String? name;
    String? phone;
    double? lat;
    double? lng;

    // 1) Secure RPC (bypasses drivers RLS for the order owner).
    try {
      final res = await _client.rpc(
        'get_order_live_location',
        params: {'p_order_id': orderId},
      );
      if (res is Map) {
        final map = Map<String, dynamic>.from(res);
        name = map['driver_name']?.toString();
        phone = map['driver_phone']?.toString();
        if (map['lat'] is num && map['lng'] is num) {
          lat = (map['lat'] as num).toDouble();
          lng = (map['lng'] as num).toDouble();
        }
        driverId ??= map['driver_id']?.toString();
        if ((name != null && name.isNotEmpty) ||
            (lat != null && lng != null)) {
          return (lat: lat, lng: lng, name: name, phone: phone);
        }
      }
    } catch (e) {
      debugPrint('[Track] get_order_live_location RPC: $e');
    }

    // 2) Mirrored columns on orders (customer can always read own order).
    try {
      final row = await _client
          .from('orders')
          .select('driver_lat, driver_lng, driver_id')
          .eq('id', orderId)
          .maybeSingle();
      if (row != null) {
        final rowLat = row['driver_lat'];
        final rowLng = row['driver_lng'];
        if (rowLat is num && rowLng is num) {
          lat ??= rowLat.toDouble();
          lng ??= rowLng.toDouble();
        }
        driverId ??= row['driver_id']?.toString();
      }
    } catch (e) {
      debugPrint('[Track] order mirror location failed: $e');
    }

    // 3) Direct drivers read (needs customer_live_tracking.sql RLS).
    if (driverId != null && driverId.isNotEmpty) {
      final direct = await fetchDriverLocation(driverId);
      if (direct != null) {
        return (
          lat: lat ?? direct.lat,
          lng: lng ?? direct.lng,
          name: name ?? direct.name,
          phone: phone ?? direct.phone,
        );
      }
      final contact = await fetchDriverContact(driverId);
      if (contact != null) {
        return (
          lat: lat,
          lng: lng,
          name: name ?? contact.name,
          phone: phone ?? contact.phone,
        );
      }
    }

    if (lat != null && lng != null) {
      return (lat: lat, lng: lng, name: name, phone: phone);
    }
    if ((name != null && name.isNotEmpty) ||
        (phone != null && phone.isNotEmpty)) {
      return (lat: lat, lng: lng, name: name, phone: phone);
    }
    return null;
  }

  /// Partner name/phone only (when GPS is missing).
  Future<({String? name, String? phone})?> fetchDriverContact(
    String driverId,
  ) async {
    if (!SupabaseGate.ready || driverId.isEmpty) return null;
    try {
      final row = await _client
          .from('drivers')
          .select('full_name, phone')
          .eq('id', driverId)
          .maybeSingle();
      if (row == null) return null;
      return (
        name: row['full_name']?.toString(),
        phone: row['phone']?.toString(),
      );
    } catch (e) {
      debugPrint('[Track] fetchDriverContact failed: $e');
      return null;
    }
  }

  /// Live coordinates for the partner assigned to [driverId].
  Future<({double lat, double lng, String? name, String? phone})?>
      fetchDriverLocation(String driverId) async {
    if (!SupabaseGate.ready || driverId.isEmpty) return null;
    try {
      return await _retry(() async {
        final row = await _client
            .from('drivers')
            .select('latitude, longitude, full_name, phone')
            .eq('id', driverId)
            .maybeSingle();
        if (row == null) return null;
        final lat = row['latitude'];
        final lng = row['longitude'];
        if (lat is! num || lng is! num) return null;
        return (
          lat: lat.toDouble(),
          lng: lng.toDouble(),
          name: row['full_name']?.toString(),
          phone: row['phone']?.toString(),
        );
      }, maxAttempts: 3);
    } catch (e) {
      debugPrint('[Track] fetchDriverLocation failed: $e');
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Customer Profile Operations (public.profiles + auth user_metadata)
  // ---------------------------------------------------------------------------

  // ---------------------------------------------------------------------------
  // Mobile OTP login (edge functions request-otp / verify-otp)
  // ---------------------------------------------------------------------------

  static String _edgeError(Object? data, int? status, String fallback) {
    if (data is Map && data['error'] != null) {
      return data['error'].toString();
    }
    if (data is String && data.trim().isNotEmpty) return data.trim();
    return status != null ? '$fallback (code $status)' : fallback;
  }

  /// Sends a 4-digit OTP SMS to [phone10] (10-digit Indian mobile).
  Future<void> requestLoginOtp(String phone10) async {
    if (!SupabaseGate.ready) {
      throw Exception('Connection not ready. Please try again.');
    }
    try {
      final res = await _retry(
        () => _client.functions.invoke(
          'request-otp',
          body: {'phone': phone10},
        ),
        maxAttempts: 3,
      );
      final data = res.data;
      if (res.status != 200 || (data is Map && data['error'] != null)) {
        throw Exception(_edgeError(data, res.status, 'Could not send OTP'));
      }
    } on FunctionException catch (e) {
      throw Exception(_edgeError(e.details, e.status, 'Could not send OTP'));
    }
  }

  /// Verifies the OTP and opens a Supabase session. Returns the delivery PIN
  /// when the server provides one.
  Future<String?> verifyLoginOtp({
    required String phone10,
    required String otp,
  }) async {
    if (!SupabaseGate.ready) {
      throw Exception('Connection not ready. Please try again.');
    }
    try {
      final res = await _client.functions.invoke(
        'verify-otp',
        body: {'phone': phone10, 'otp': otp},
      );
      final data = res.data;
      if (res.status != 200 || data is! Map || data['error'] != null) {
        throw Exception(_edgeError(data, res.status, 'Could not verify OTP'));
      }
      final refresh = data['refresh_token']?.toString();
      if (refresh == null || refresh.isEmpty) {
        throw Exception('Could not start session. Please try again.');
      }
      await _client.auth.setSession(refresh);
      final pin = data['delivery_pin']?.toString();
      return (pin != null && pin.isNotEmpty) ? pin : null;
    } on FunctionException catch (e) {
      throw Exception(_edgeError(e.details, e.status, 'Could not verify OTP'));
    }
  }

  /// Returns the signed-in customer's 4-digit delivery PIN, creating it if
  /// missing (rpc ensure_my_delivery_pin).
  Future<String?> ensureDeliveryPin() async {
    if (!SupabaseGate.ready || !isSignedIn) return null;
    try {
      final res = await _retry(
        () => _client.rpc('ensure_my_delivery_pin'),
        maxAttempts: 3,
      );
      final pin = res?.toString().trim();
      return (pin == null || pin.isEmpty) ? null : pin;
    } catch (e) {
      debugPrint('[Profile] ensureDeliveryPin failed: $e');
      return null;
    }
  }

  Future<Map<String, dynamic>?> fetchUserProfile() async {
    if (!SupabaseGate.ready || !isSignedIn) return null;
    try {
      final row = await _retry(
        () => _client
            .from('profiles')
            .select('id, full_name, email, phone, delivery_pin')
            .eq('id', currentUserId)
            .maybeSingle(),
      );
      if (row == null) return null;
      return Map<String, dynamic>.from(row);
    } catch (e) {
      debugPrint('[Profile] fetchUserProfile error: $e');
      return null;
    }
  }

  Future<void> updateUserProfile({
    required String fullName,
    String? phone,
  }) async {
    if (!SupabaseGate.ready || !isSignedIn) {
      throw Exception('Please sign in to update your profile.');
    }
    final cleanedName = fullName.trim();
    final cleanedPhone = phone?.trim() ?? '';
    if (cleanedName.isEmpty) {
      throw Exception('Name cannot be empty.');
    }

    await _retry(() async {
      await _client.from('profiles').update({
        'full_name': cleanedName,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', currentUserId);
    });

    final meta = <String, dynamic>{
      'display_name': cleanedName,
      'full_name': cleanedName,
      if (cleanedPhone.isNotEmpty) 'phone': cleanedPhone,
    };
    await _client.auth.updateUser(UserAttributes(data: meta));
  }
}

