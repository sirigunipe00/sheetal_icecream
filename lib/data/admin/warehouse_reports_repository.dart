import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sheetal_icecream/data/models/order_notification.dart';
import 'package:sheetal_icecream/data/models/sales_report.dart';
import 'package:sheetal_icecream/data/models/warehouse.dart';
import 'package:sheetal_icecream/services/supabase_service.dart';

class WarehouseReportsRepository {
  WarehouseReportsRepository._();
  static final WarehouseReportsRepository instance =
      WarehouseReportsRepository._();

  SupabaseClient get _client => Supabase.instance.client;

  // ---------------------------------------------------------------------------
  // 1. WAREHOUSES
  // ---------------------------------------------------------------------------
  Future<List<Warehouse>> fetchWarehouses() async {
    if (!SupabaseGate.ready) return const [];
    final data = await _client
        .from('warehouses')
        .select()
        .order('is_central', ascending: false)
        .order('name', ascending: true);
    return (data as List)
        .whereType<Map>()
        .map((e) => Warehouse.fromMap(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<Warehouse> upsertWarehouse(Warehouse w, {bool isNew = false}) async {
    if (!SupabaseGate.ready) {
      throw Exception('Supabase is not initialized');
    }
    final payload = w.toWriteMap()
      ..['updated_at'] = DateTime.now().toUtc().toIso8601String();

    if (w.isCentral) {
      // Ensure only one central warehouse if toggled on.
      await _client
          .from('warehouses')
          .update({'is_central': false})
          .neq('code', payload['code']);
    }

    final Map<String, dynamic> row;
    if (isNew || w.id.isEmpty) {
      row = await _client
          .from('warehouses')
          .insert(payload)
          .select()
          .single();
    } else {
      row = await _client
          .from('warehouses')
          .update(payload)
          .eq('id', w.id)
          .select()
          .single();
    }
    return Warehouse.fromMap(row);
  }

  Future<void> toggleWarehouseActive(String id, bool isActive) async {
    if (!SupabaseGate.ready) return;
    await _client.from('warehouses').update({
      'is_active': isActive,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', id);
  }

  /// Admin creates or resets the Store App login for a warehouse.
  Future<void> provisionStoreLogin({
    required String warehouseId,
    required String email,
    required String password,
    required String fullName,
    String? phone,
  }) async {
    if (!SupabaseGate.ready) {
      throw Exception('Supabase is not initialized');
    }
    final res = await _client.functions.invoke(
      'create-store-login',
      body: {
        'warehouse_id': warehouseId,
        'email': email.trim(),
        'password': password,
        'full_name': fullName.trim(),
        if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
      },
    );
    final data = res.data;
    if (res.status >= 400) {
      final msg = data is Map ? data['error']?.toString() : null;
      throw Exception(msg ?? 'Could not create store login (${res.status})');
    }
    if (data is Map && data['ok'] == false) {
      throw Exception(data['error']?.toString() ?? 'Could not create store login');
    }
  }

  // ---------------------------------------------------------------------------
  // 2. ORDER NOTIFICATIONS + STORE ACCEPT / REJECT
  // ---------------------------------------------------------------------------
  Future<List<OrderNotification>> fetchNotifications({
    List<String> roles = const ['admin', 'store'],
    int limit = 60,
  }) async {
    if (!SupabaseGate.ready) return const [];
    try {
      final data = await _client
          .from('order_notifications')
          .select()
          .inFilter('recipient_role', roles)
          .order('created_at', ascending: false)
          .limit(limit);
      return (data as List)
          .whereType<Map>()
          .map((e) => OrderNotification.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    } catch (e) {
      debugPrint('[Notifications] fetch failed: $e');
      return const [];
    }
  }

  Future<void> markNotificationRead(String id) async {
    if (!SupabaseGate.ready) return;
    await _client
        .from('order_notifications')
        .update({'is_read': true})
        .eq('id', id);
  }

  Future<void> markAllNotificationsRead({
    List<String> roles = const ['admin', 'store'],
  }) async {
    if (!SupabaseGate.ready) return;
    await _client
        .from('order_notifications')
        .update({'is_read': true})
        .inFilter('recipient_role', roles)
        .eq('is_read', false);
  }

  /// Store staff / Admin accepts or rejects an assigned order.
  /// Returns `accepted`, `reassigned`, or `rejected`.
  Future<({String action, String? newWarehouseName})> storeRespondOrder({
    required String orderId,
    required String action, // 'accept' | 'reject'
    String? reason,
  }) async {
    if (!SupabaseGate.ready) {
      throw Exception('Supabase is not initialized');
    }
    final res = await _client.rpc(
      'store_respond_order',
      params: {
        'p_order_id': orderId,
        'p_action': action,
        if (reason != null && reason.trim().isNotEmpty) 'p_reason': reason.trim(),
      },
    );
    if (res is Map) {
      return (
        action: res['action']?.toString() ?? action,
        newWarehouseName: res['new_warehouse_name']?.toString(),
      );
    }
    return (action: action, newWarehouseName: null);
  }

  // ---------------------------------------------------------------------------
  // 3. SALES & FINANCIAL REPORTS + INVOICES
  // ---------------------------------------------------------------------------
  Future<AdminSalesReport> fetchSalesReport({
    DateTime? from,
    DateTime? to,
    String? warehouseId,
  }) async {
    if (!SupabaseGate.ready) {
      throw Exception('Supabase is not initialized');
    }
    final res = await _client.rpc(
      'get_admin_sales_report',
      params: {
        'p_from': from?.toUtc().toIso8601String(),
        'p_to': to?.toUtc().toIso8601String(),
        'p_warehouse_id':
            (warehouseId == null || warehouseId.isEmpty) ? null : warehouseId,
      },
    );
    if (res is Map) {
      return AdminSalesReport.fromMap(Map<String, dynamic>.from(res));
    }
    throw Exception('Unexpected report response');
  }

  Future<OrderInvoice> fetchOrderInvoice(String orderId) async {
    if (!SupabaseGate.ready) {
      throw Exception('Supabase is not initialized');
    }
    final res = await _client.rpc(
      'get_order_invoice',
      params: {'p_order_id': orderId},
    );
    if (res is Map) {
      return OrderInvoice.fromMap(Map<String, dynamic>.from(res));
    }
    throw Exception('Could not load invoice');
  }
}
