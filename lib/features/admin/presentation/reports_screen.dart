import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sheetal_icecream/core/theme/app_colors.dart';
import 'package:sheetal_icecream/core/widgets/ice_cream_loader.dart';
import 'package:sheetal_icecream/data/admin/warehouse_reports_repository.dart';
import 'package:sheetal_icecream/data/models/sales_report.dart';
import 'package:sheetal_icecream/data/models/warehouse.dart';

enum _ReportRange { today, week, month, all }

class AdminReportsScreen extends StatefulWidget {
  const AdminReportsScreen({super.key});

  @override
  State<AdminReportsScreen> createState() => _AdminReportsScreenState();
}

class _AdminReportsScreenState extends State<AdminReportsScreen> {
  final _repo = WarehouseReportsRepository.instance;

  _ReportRange _range = _ReportRange.month;
  String? _warehouseId;

  List<Warehouse> _warehouses = [];
  AdminSalesReport? _report;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    try {
      final wh = await _repo.fetchWarehouses();
      if (mounted) setState(() => _warehouses = wh);
    } catch (_) {}
    await _loadReport();
  }

  DateTime? _fromFor(_ReportRange r) {
    final now = DateTime.now();
    final startToday = DateTime(now.year, now.month, now.day);
    switch (r) {
      case _ReportRange.today:
        return startToday;
      case _ReportRange.week:
        return startToday.subtract(const Duration(days: 6));
      case _ReportRange.month:
        return startToday.subtract(const Duration(days: 29));
      case _ReportRange.all:
        return null;
    }
  }

  Future<void> _loadReport() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _repo.fetchSalesReport(
        from: _fromFor(_range),
        to: DateTime.now(),
        warehouseId: _warehouseId,
      );
      if (!mounted) return;
      setState(() {
        _report = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _copyCsv() async {
    final r = _report;
    if (r == null) return;
    final s = r.summary;
    final buf = StringBuffer()
      ..writeln('Sheetal Ice Cream - Sales & Financial Report')
      ..writeln('Metric,Value')
      ..writeln('Total Orders,${s.totalOrders}')
      ..writeln('Delivered Orders,${s.deliveredOrders}')
      ..writeln('Cancelled Orders,${s.cancelledOrders}')
      ..writeln('Gross Revenue (INR),${s.grossRevenue.toStringAsFixed(2)}')
      ..writeln('Delivered Revenue (INR),${s.deliveredRevenue.toStringAsFixed(2)}')
      ..writeln('Subtotal (INR),${s.subtotalSum.toStringAsFixed(2)}')
      ..writeln('Delivery Fees (INR),${s.deliveryFeeSum.toStringAsFixed(2)}')
      ..writeln('Handling Fees (INR),${s.handlingFeeSum.toStringAsFixed(2)}')
      ..writeln('Estimated GST 5% (INR),${s.taxEstimate.toStringAsFixed(2)}')
      ..writeln('Online Revenue (INR),${s.onlineRevenue.toStringAsFixed(2)}')
      ..writeln('Average Order Value (INR),${s.avgOrderValue.toStringAsFixed(2)}')
      ..writeln('')
      ..writeln('Date,Orders,Revenue (INR)');
    for (final d in r.dailyTrend) {
      buf.writeln('${d.day},${d.orders},${d.revenue.toStringAsFixed(2)}');
    }
    await Clipboard.setData(ClipboardData(text: buf.toString()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('CSV report copied to clipboard')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Sales & Finance',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: AppColors.royalPurple,
          ),
        ),
        actions: [
          if (_report != null)
            IconButton(
              tooltip: 'Copy CSV Report',
              onPressed: _copyCsv,
              icon: const Icon(Icons.download_rounded, color: AppColors.primary),
            ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadReport,
            icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadReport,
        color: AppColors.primary,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
          children: [
            // Date filter chips
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final entry in const [
                    (_ReportRange.today, 'Today'),
                    (_ReportRange.week, 'Last 7 Days'),
                    (_ReportRange.month, 'Last 30 Days'),
                    (_ReportRange.all, 'All Time'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(entry.$2),
                        selected: _range == entry.$1,
                        backgroundColor: Colors.white,
                        selectedColor: AppColors.primary,
                        checkmarkColor: Colors.white,
                        side: BorderSide(
                          color: _range == entry.$1
                              ? AppColors.primary
                              : AppColors.borderPink,
                        ),
                        labelStyle: TextStyle(
                          color: _range == entry.$1
                              ? Colors.white
                              : AppColors.deepInk,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                        onSelected: (_) {
                          setState(() => _range = entry.$1);
                          _loadReport();
                        },
                      ),
                    ),
                ],
              ),
            ),
            if (_warehouses.isNotEmpty) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<String?>(
                initialValue: _warehouseId,
                decoration: InputDecoration(
                  labelText: 'Filter by Warehouse / Store',
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: AppColors.borderPink),
                  ),
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('All Warehouses'),
                  ),
                  for (final w in _warehouses)
                    DropdownMenuItem<String?>(
                      value: w.id,
                      child: Text('${w.name} (${w.code})'),
                    ),
                ],
                onChanged: (v) {
                  setState(() => _warehouseId = v);
                  _loadReport();
                },
              ),
            ],
            const SizedBox(height: 14),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(
                  child: IceCreamLoader(label: 'Building report…'),
                ),
              )
            else if (_error != null)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.borderPink),
                ),
                child: Column(
                  children: [
                    Text(
                      'Could not load report:\n$_error',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.softMuted),
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: _loadReport,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              )
            else if (_report != null) ...[
              _buildSummaryGrid(_report!.summary),
              const SizedBox(height: 14),
              _buildFinancialBreakdown(_report!.summary),
              if (_report!.byWarehouse.isNotEmpty) ...[
                const SizedBox(height: 14),
                _buildWarehouseSection(_report!.byWarehouse),
              ],
              if (_report!.topProducts.isNotEmpty) ...[
                const SizedBox(height: 14),
                _buildTopProducts(_report!.topProducts),
              ],
              if (_report!.dailyTrend.isNotEmpty) ...[
                const SizedBox(height: 14),
                _buildDailyTrend(_report!.dailyTrend),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryGrid(SalesReportSummary s) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.65,
      children: [
        _KpiTile(
          label: 'Gross Sales',
          value: _inr(s.grossRevenue),
          sub: '${s.totalOrders} total orders',
          color: AppColors.primary,
        ),
        _KpiTile(
          label: 'Delivered Revenue',
          value: _inr(s.deliveredRevenue),
          sub: '${s.deliveredOrders} delivered',
          color: const Color(0xFF16A34A),
        ),
        _KpiTile(
          label: 'Online Payments',
          value: _inr(s.onlineRevenue),
          sub: '${s.onlineOrders} online orders',
          color: const Color(0xFF7C3AED),
        ),
        _KpiTile(
          label: 'Avg Order Value',
          value: _inr(s.avgOrderValue),
          sub: '${s.cancelledOrders} cancelled',
          color: const Color(0xFFD97706),
        ),
      ],
    );
  }

  Widget _buildFinancialBreakdown(SalesReportSummary s) {
    return _SectionCard(
      title: 'Financial & Tax Breakdown',
      child: Column(
        children: [
          _FinRow('Items Subtotal', _inr(s.subtotalSum)),
          _FinRow('Delivery Fees Collected', _inr(s.deliveryFeeSum)),
          _FinRow('Handling Fees Collected', _inr(s.handlingFeeSum)),
          _FinRow('Estimated GST (5% incl.)', _inr(s.taxEstimate)),
          const Divider(height: 18),
          _FinRow('Verified Paid (Online)', _inr(s.paidRevenue), bold: true),
          _FinRow('Cancelled Order Value', _inr(s.cancelledValue)),
        ],
      ),
    );
  }

  Widget _buildWarehouseSection(List<WarehouseSalesRow> rows) {
    return _SectionCard(
      title: 'Sales by Warehouse / Store',
      child: Column(
        children: [
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.warehouseName,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.deepInk,
                          ),
                        ),
                        Text(
                          '${r.totalOrders} orders · ${r.deliveredOrders} delivered',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.softMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    _inr(r.revenue),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTopProducts(List<TopProductRow> rows) {
    return _SectionCard(
      title: 'Top Selling Products',
      child: Column(
        children: [
          for (final p in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      p.productName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppColors.deepInk,
                      ),
                    ),
                  ),
                  Text(
                    '${p.qtySold} qty',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.softMuted,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    _inr(p.revenue),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppColors.deepInk,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDailyTrend(List<DailySalesRow> rows) {
    final maxRev = rows.fold<double>(
      1,
      (prev, e) => e.revenue > prev ? e.revenue : prev,
    );
    return _SectionCard(
      title: 'Daily Sales Trend',
      child: Column(
        children: [
          for (final d in rows.take(14))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        d.day,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.deepInk,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${d.orders} ord · ${_inr(d.revenue)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (d.revenue / maxRev).clamp(0.04, 1.0),
                      minHeight: 6,
                      backgroundColor: AppColors.linePink,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _inr(double v) {
    if (v == v.roundToDouble()) return '₹${v.round()}';
    return '₹${v.toStringAsFixed(2)}';
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.label,
    required this.value,
    required this.sub,
    required this.color,
  });

  final String label;
  final String value;
  final String sub;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderPink),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: AppColors.softMuted,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
          ),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.softMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.borderPink),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: AppColors.royalPurple,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _FinRow extends StatelessWidget {
  const _FinRow(this.label, this.value, {this.bold = false});

  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
              color: bold ? AppColors.deepInk : AppColors.softMuted,
            ),
          ),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
              color: bold ? AppColors.primary : AppColors.deepInk,
            ),
          ),
        ],
      ),
    );
  }
}
