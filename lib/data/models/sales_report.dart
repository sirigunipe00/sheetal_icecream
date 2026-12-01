class SalesReportSummary {
  const SalesReportSummary({
    required this.totalOrders,
    required this.deliveredOrders,
    required this.cancelledOrders,
    required this.activeOrders,
    required this.grossRevenue,
    required this.deliveredRevenue,
    required this.cancelledValue,
    required this.subtotalSum,
    required this.deliveryFeeSum,
    required this.handlingFeeSum,
    required this.taxEstimate,
    required this.avgOrderValue,
    required this.codRevenue,
    required this.onlineRevenue,
    required this.paidRevenue,
    required this.codOrders,
    required this.onlineOrders,
  });

  final int totalOrders;
  final int deliveredOrders;
  final int cancelledOrders;
  final int activeOrders;
  final double grossRevenue;
  final double deliveredRevenue;
  final double cancelledValue;
  final double subtotalSum;
  final double deliveryFeeSum;
  final double handlingFeeSum;
  final double taxEstimate;
  final double avgOrderValue;
  final double codRevenue;
  final double onlineRevenue;
  final double paidRevenue;
  final int codOrders;
  final int onlineOrders;

  factory SalesReportSummary.fromMap(Map<String, dynamic> m) {
    return SalesReportSummary(
      totalOrders: _i(m['total_orders']),
      deliveredOrders: _i(m['delivered_orders']),
      cancelledOrders: _i(m['cancelled_orders']),
      activeOrders: _i(m['active_orders']),
      grossRevenue: _d(m['gross_revenue']),
      deliveredRevenue: _d(m['delivered_revenue']),
      cancelledValue: _d(m['cancelled_value']),
      subtotalSum: _d(m['subtotal_sum']),
      deliveryFeeSum: _d(m['delivery_fee_sum']),
      handlingFeeSum: _d(m['handling_fee_sum']),
      taxEstimate: _d(m['tax_estimate']),
      avgOrderValue: _d(m['avg_order_value']),
      codRevenue: _d(m['cod_revenue']),
      onlineRevenue: _d(m['online_revenue']),
      paidRevenue: _d(m['paid_revenue']),
      codOrders: _i(m['cod_orders']),
      onlineOrders: _i(m['online_orders']),
    );
  }
}

class WarehouseSalesRow {
  const WarehouseSalesRow({
    this.warehouseId,
    required this.warehouseName,
    required this.totalOrders,
    required this.deliveredOrders,
    required this.revenue,
  });

  final String? warehouseId;
  final String warehouseName;
  final int totalOrders;
  final int deliveredOrders;
  final double revenue;

  factory WarehouseSalesRow.fromMap(Map<String, dynamic> m) {
    return WarehouseSalesRow(
      warehouseId: m['warehouse_id']?.toString(),
      warehouseName: m['warehouse_name']?.toString() ?? 'Central Store',
      totalOrders: _i(m['total_orders']),
      deliveredOrders: _i(m['delivered_orders']),
      revenue: _d(m['revenue']),
    );
  }
}

class DailySalesRow {
  const DailySalesRow({
    required this.day,
    required this.orders,
    required this.revenue,
  });

  final String day;
  final int orders;
  final double revenue;

  factory DailySalesRow.fromMap(Map<String, dynamic> m) {
    return DailySalesRow(
      day: m['day']?.toString() ?? '',
      orders: _i(m['orders']),
      revenue: _d(m['revenue']),
    );
  }
}

class TopProductRow {
  const TopProductRow({
    required this.productName,
    required this.qtySold,
    required this.revenue,
  });

  final String productName;
  final int qtySold;
  final double revenue;

  factory TopProductRow.fromMap(Map<String, dynamic> m) {
    return TopProductRow(
      productName: m['product_name']?.toString() ?? 'Ice Cream',
      qtySold: _i(m['qty_sold']),
      revenue: _d(m['revenue']),
    );
  }
}

class AdminSalesReport {
  const AdminSalesReport({
    required this.summary,
    required this.byWarehouse,
    required this.dailyTrend,
    required this.topProducts,
  });

  final SalesReportSummary summary;
  final List<WarehouseSalesRow> byWarehouse;
  final List<DailySalesRow> dailyTrend;
  final List<TopProductRow> topProducts;

  factory AdminSalesReport.fromMap(Map<String, dynamic> map) {
    final summaryMap = map['summary'] is Map
        ? Map<String, dynamic>.from(map['summary'] as Map)
        : <String, dynamic>{};
    final whList = (map['by_warehouse'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => WarehouseSalesRow.fromMap(Map<String, dynamic>.from(e)))
        .toList();
    final dailyList = (map['daily_trend'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => DailySalesRow.fromMap(Map<String, dynamic>.from(e)))
        .toList();
    final topList = (map['top_products'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => TopProductRow.fromMap(Map<String, dynamic>.from(e)))
        .toList();

    return AdminSalesReport(
      summary: SalesReportSummary.fromMap(summaryMap),
      byWarehouse: whList,
      dailyTrend: dailyList,
      topProducts: topList,
    );
  }
}

class InvoiceParty {
  const InvoiceParty({
    required this.name,
    required this.address,
    this.phone = '',
    this.code,
    this.city,
    this.gstin,
  });

  final String name;
  final String address;
  final String phone;
  final String? code;
  final String? city;
  final String? gstin;

  factory InvoiceParty.fromMap(Map<String, dynamic> m) {
    return InvoiceParty(
      name: m['name']?.toString() ?? '',
      address: m['address']?.toString() ?? '',
      phone: m['phone']?.toString() ?? '',
      code: m['code']?.toString(),
      city: m['city']?.toString(),
      gstin: m['gstin']?.toString(),
    );
  }
}

class InvoiceLineItem {
  const InvoiceLineItem({
    required this.name,
    required this.unitLabel,
    required this.quantity,
    required this.unitPrice,
    required this.lineTotal,
  });

  final String name;
  final String unitLabel;
  final int quantity;
  final double unitPrice;
  final double lineTotal;

  factory InvoiceLineItem.fromMap(Map<String, dynamic> m) {
    return InvoiceLineItem(
      name: m['product_name']?.toString() ?? 'Ice Cream',
      unitLabel: m['unit_label']?.toString() ?? '',
      quantity: _i(m['quantity'], fallback: 1),
      unitPrice: _d(m['unit_price']),
      lineTotal: _d(m['line_total']),
    );
  }
}

class OrderInvoice {
  const OrderInvoice({
    required this.invoiceNumber,
    required this.orderId,
    required this.orderNumber,
    required this.createdAt,
    required this.status,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.seller,
    required this.customer,
    required this.items,
    required this.subtotal,
    required this.deliveryFee,
    required this.handlingFee,
    required this.taxableValue,
    required this.cgst,
    required this.sgst,
    required this.totalTax,
    required this.total,
  });

  final String invoiceNumber;
  final String orderId;
  final String orderNumber;
  final DateTime createdAt;
  final String status;
  final String paymentMethod;
  final String paymentStatus;
  final InvoiceParty seller;
  final InvoiceParty customer;
  final List<InvoiceLineItem> items;
  final double subtotal;
  final double deliveryFee;
  final double handlingFee;
  final double taxableValue;
  final double cgst;
  final double sgst;
  final double totalTax;
  final double total;

  factory OrderInvoice.fromMap(Map<String, dynamic> map) {
    final sellerMap = map['seller'] is Map
        ? Map<String, dynamic>.from(map['seller'] as Map)
        : <String, dynamic>{};
    final custMap = map['customer'] is Map
        ? Map<String, dynamic>.from(map['customer'] as Map)
        : <String, dynamic>{};
    final rawItems = map['items'] as List? ?? const [];

    return OrderInvoice(
      invoiceNumber: map['invoice_number']?.toString() ?? 'INV',
      orderId: map['order_id']?.toString() ?? '',
      orderNumber: map['order_number']?.toString() ?? '',
      createdAt:
          DateTime.tryParse(map['created_at']?.toString() ?? '')?.toLocal() ??
              DateTime.now(),
      status: map['status']?.toString() ?? 'placed',
      paymentMethod: map['payment_method']?.toString() ?? 'cod',
      paymentStatus: map['payment_status']?.toString() ?? 'pending',
      seller: InvoiceParty.fromMap(sellerMap),
      customer: InvoiceParty.fromMap(custMap),
      items: rawItems
          .whereType<Map>()
          .map((e) => InvoiceLineItem.fromMap(Map<String, dynamic>.from(e)))
          .toList(),
      subtotal: _d(map['subtotal']),
      deliveryFee: _d(map['delivery_fee']),
      handlingFee: _d(map['handling_fee']),
      taxableValue: _d(map['taxable_value']),
      cgst: _d(map['cgst']),
      sgst: _d(map['sgst']),
      totalTax: _d(map['total_tax']),
      total: _d(map['total']),
    );
  }
}

int _i(dynamic v, {int fallback = 0}) {
  if (v is num) return v.toInt();
  return int.tryParse('${v ?? ''}') ?? fallback;
}

double _d(dynamic v) {
  if (v is num) return v.toDouble();
  return double.tryParse('${v ?? ''}') ?? 0;
}
