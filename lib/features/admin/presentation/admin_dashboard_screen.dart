import 'package:flutter/material.dart';
import 'package:sheetal_icecream/core/network/supabase_retry.dart';
import 'package:sheetal_icecream/core/theme/app_colors.dart';
import 'package:sheetal_icecream/core/widgets/ice_cream_loader.dart';
import 'package:sheetal_icecream/data/admin/warehouse_reports_repository.dart';
import 'package:sheetal_icecream/data/models/sales_report.dart';
import 'package:sheetal_icecream/data/models/warehouse.dart';

enum _DashboardRange { today, week, month, all }

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({
    super.key,
    required this.onNavigateTab,
  });

  final ValueChanged<int> onNavigateTab;

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  final _repo = WarehouseReportsRepository.instance;

  _DashboardRange _range = _DashboardRange.all;
  List<Warehouse> _warehouses = [];
  AdminSalesReport? _report;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  DateTime? _fromFor(_DashboardRange r) {
    final now = DateTime.now();
    final startToday = DateTime(now.year, now.month, now.day);
    switch (r) {
      case _DashboardRange.today:
        return startToday;
      case _DashboardRange.week:
        return startToday.subtract(const Duration(days: 6));
      case _DashboardRange.month:
        return startToday.subtract(const Duration(days: 29));
      case _DashboardRange.all:
        return null;
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await withSupabaseRetry(
        () => Future.wait([
          _repo.fetchWarehouses(),
          _repo.fetchSalesReport(
            from: _fromFor(_range),
            to: DateTime.now(),
          ),
        ]),
        label: 'AdminDashboard',
        maxAttempts: 4,
      );
      if (!mounted) return;
      setState(() {
        _warehouses = results[0] as List<Warehouse>;
        _report = results[1] as AdminSalesReport;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      final friendly = isTransientNetworkError(e)
          ? 'Connection failed. Please check your internet connection and tap Retry.'
          : 'Could not load dashboard data. Please tap Retry.';
      setState(() {
        _error = friendly;
        _loading = false;
      });
    }
  }

  String _inr(double v) {
    if (v == v.roundToDouble()) return '₹${v.round()}';
    return '₹${v.toStringAsFixed(2)}';
  }

  WarehouseSalesRow? _salesFor(Warehouse w) {
    final list = _report?.byWarehouse ?? const [];
    for (final row in list) {
      if (row.warehouseId != null && row.warehouseId == w.id) return row;
    }
    for (final row in list) {
      if (row.warehouseName.trim().toLowerCase() ==
          w.name.trim().toLowerCase()) {
        return row;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final summary = _report?.summary;
    final activeStores = _warehouses.where((w) => w.isActive).length;

    // Sort stores by revenue desc, then active, then central, then name
    final sortedStores = List<Warehouse>.from(_warehouses)
      ..sort((a, b) {
        final ra = _salesFor(a)?.revenue ?? 0;
        final rb = _salesFor(b)?.revenue ?? 0;
        final cmp = rb.compareTo(ra);
        if (cmp != 0) return cmp;
        if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
        if (a.isCentral != b.isCentral) return a.isCentral ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    final maxRevenue = sortedStores.fold<double>(
      1,
      (prev, w) {
        final rev = _salesFor(w)?.revenue ?? 0;
        return rev > prev ? rev : prev;
      },
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Admin Dashboard',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w900,
                color: AppColors.royalPurple,
              ),
            ),
            Text(
              'All stores overview & sales performance',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.softMuted,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh Dashboard',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        color: AppColors.primary,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
          children: [
            // Date Range Filter
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final entry in const [
                    (_DashboardRange.today, 'Today'),
                    (_DashboardRange.week, 'Last 7 Days'),
                    (_DashboardRange.month, 'Last 30 Days'),
                    (_DashboardRange.all, 'All Time'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(entry.$2),
                        selected: _range == entry.$1,
                        backgroundColor: Colors.white,
                        selectedColor: AppColors.primary,
                        checkmarkColor: Colors.white,
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _range == entry.$1
                              ? Colors.white
                              : AppColors.royalPurple,
                        ),
                        side: BorderSide(
                          color: _range == entry.$1
                              ? AppColors.primary
                              : AppColors.linePink,
                        ),
                        onSelected: (_) {
                          if (_range == entry.$1) return;
                          setState(() => _range = entry.$1);
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            if (_loading && _report == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 64),
                child: Center(
                  child: IceCreamLoader(label: 'Loading dashboard…'),
                ),
              )
            else if (_error != null && _report == null)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.borderPink),
                ),
                child: Column(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: Color(0xFFDC2626),
                      size: 36,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.deepInk,
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _load,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                      ),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              )
            else ...[
              // 1. Overall Revenue & Stores Hero Card
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: AppColors.brandGradient,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.25),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'TOTAL STORE SALES',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: Colors.white70,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '$activeStores / ${_warehouses.length} Stores Active',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _inr(summary?.grossRevenue ?? 0),
                      style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        _HeroMetric(
                          label: 'Orders',
                          value: '${summary?.totalOrders ?? 0}',
                        ),
                        _HeroMetric(
                          label: 'Delivered',
                          value: '${summary?.deliveredOrders ?? 0}',
                        ),
                        _HeroMetric(
                          label: 'Active',
                          value: '${summary?.activeOrders ?? 0}',
                        ),
                        _HeroMetric(
                          label: 'Avg Order',
                          value: _inr(summary?.avgOrderValue ?? 0),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 2. Quick Jump Row
              Row(
                children: [
                  Expanded(
                    child: _QuickChip(
                      icon: Icons.receipt_long_rounded,
                      label: 'Orders',
                      color: AppColors.primary,
                      onTap: () => widget.onNavigateTab(1),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _QuickChip(
                      icon: Icons.storefront_rounded,
                      label: 'Manage Stores',
                      color: const Color(0xFF7C3AED),
                      onTap: () => widget.onNavigateTab(3),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _QuickChip(
                      icon: Icons.bar_chart_rounded,
                      label: 'Full Reports',
                      color: const Color(0xFF0F766E),
                      onTap: () => widget.onNavigateTab(4),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // 3. All Stores & Sales Breakdown
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'All Stores & Sales (${sortedStores.length})',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.royalPurple,
                    ),
                  ),
                  TextButton(
                    onPressed: () => widget.onNavigateTab(3),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: Size.zero,
                    ),
                    child: const Text(
                      'Manage',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              if (sortedStores.isEmpty)
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.borderPink),
                  ),
                  child: const Center(
                    child: Text(
                      'No stores found yet. Add a store from the Stores tab.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.softMuted,
                        fontSize: 13,
                      ),
                    ),
                  ),
                )
              else
                for (final store in sortedStores)
                  _StoreSalesCard(
                    store: store,
                    sales: _salesFor(store),
                    maxRevenue: maxRevenue,
                    formatInr: _inr,
                  ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HeroMetric extends StatelessWidget {
  const _HeroMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickChip extends StatelessWidget {
  const _QuickChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.borderPink),
          ),
          child: Column(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: AppColors.deepInk,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StoreSalesCard extends StatelessWidget {
  const _StoreSalesCard({
    required this.store,
    required this.sales,
    required this.maxRevenue,
    required this.formatInr,
  });

  final Warehouse store;
  final WarehouseSalesRow? sales;
  final double maxRevenue;
  final String Function(double) formatInr;

  @override
  Widget build(BuildContext context) {
    final revenue = sales?.revenue ?? 0;
    final totalOrders = sales?.totalOrders ?? 0;
    final deliveredOrders = sales?.deliveredOrders ?? 0;
    final share = maxRevenue > 0 ? (revenue / maxRevenue).clamp(0.0, 1.0) : 0.0;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: store.isCentral
              ? AppColors.primary.withValues(alpha: 0.45)
              : AppColors.borderPink,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Store Name + Badges
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.storefront_rounded,
                  color: AppColors.primary,
                  size: 21,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            store.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppColors.deepInk,
                            ),
                          ),
                        ),
                        if (store.isCentral) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFCE7F3),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'CENTRAL',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${store.code} · ${store.city} · Radius ${store.serviceRadiusKm.toStringAsFixed(0)} km',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.softMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: store.isActive
                      ? const Color(0xFFDCFCE7)
                      : const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  store.isActive ? 'Active' : 'Inactive',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: store.isActive
                        ? const Color(0xFF15803D)
                        : const Color(0xFF6B7280),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Address & Contact details
          if (store.address.isNotEmpty)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.location_on_outlined,
                  size: 14,
                  color: AppColors.softMuted,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '${store.address}${store.pincode != null && store.pincode!.isNotEmpty ? ' - ${store.pincode}' : ''}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.softMuted,
                    ),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Icon(
                Icons.phone_outlined,
                size: 13.5,
                color: AppColors.softMuted,
              ),
              const SizedBox(width: 4),
              Text(
                store.phone,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.deepInk,
                ),
              ),
              if (store.email != null && store.email!.isNotEmpty) ...[
                const SizedBox(width: 10),
                const Icon(
                  Icons.email_outlined,
                  size: 13.5,
                  color: AppColors.softMuted,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    store.email!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.softMuted,
                    ),
                  ),
                ),
              ],
            ],
          ),

          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.linePink),
          const SizedBox(height: 10),

          // Store Sales Metrics
          Row(
            children: [
              Expanded(
                child: _StoreMetric(
                  label: 'Sales Revenue',
                  value: formatInr(revenue),
                  highlight: true,
                ),
              ),
              Expanded(
                child: _StoreMetric(
                  label: 'Total Orders',
                  value: '$totalOrders',
                ),
              ),
              Expanded(
                child: _StoreMetric(
                  label: 'Delivered',
                  value: '$deliveredOrders',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: share,
              minHeight: 6,
              backgroundColor: const Color(0xFFFFEDF5),
              color: AppColors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _StoreMetric extends StatelessWidget {
  const _StoreMetric({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: AppColors.softMuted,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w900,
            color: highlight ? AppColors.primary : AppColors.royalPurple,
          ),
        ),
      ],
    );
  }
}
