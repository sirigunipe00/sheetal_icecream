import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:sheetal_icecream/core/theme/app_colors.dart';
import 'package:sheetal_icecream/core/widgets/ice_cream_loader.dart';
import 'package:sheetal_icecream/data/admin/warehouse_reports_repository.dart';
import 'package:sheetal_icecream/data/models/order.dart';
import 'package:sheetal_icecream/data/models/sales_report.dart';

/// Shared Tax Invoice screen for both Customers and Admins.
class OrderInvoiceScreen extends StatefulWidget {
  const OrderInvoiceScreen({
    super.key,
    required this.orderId,
    this.fallbackOrder,
  });

  final String orderId;
  final CustomerOrder? fallbackOrder;

  @override
  State<OrderInvoiceScreen> createState() => _OrderInvoiceScreenState();
}

class _OrderInvoiceScreenState extends State<OrderInvoiceScreen> {
  OrderInvoice? _invoice;
  bool _loading = true;
  bool _exportingPdf = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final inv = await WarehouseReportsRepository.instance
          .fetchOrderInvoice(widget.orderId);
      if (!mounted) return;
      setState(() {
        _invoice = inv;
        _loading = false;
      });
    } catch (e) {
      // Fallback to local CustomerOrder if remote RPC fails (e.g. offline/local order)
      final o = widget.fallbackOrder;
      if (o != null && mounted) {
        final gst = double.parse((o.total * 5.0 / 105.0).toStringAsFixed(2));
        final taxable = double.parse((o.total - gst).toStringAsFixed(2));
        setState(() {
          _invoice = OrderInvoice(
            invoiceNumber: o.invoiceNumber ?? 'INV-${o.orderNumber}',
            orderId: o.id,
            orderNumber: o.orderNumber,
            createdAt: o.createdAt,
            status: o.status,
            paymentMethod: o.paymentMethod,
            paymentStatus: o.paymentStatus,
            seller: InvoiceParty(
              name: o.warehouseName ?? 'Sheetal Central Store',
              address: 'Sheetal Food World, Hyderabad',
              phone: '+91 73000 51000',
              gstin: '36AABCS1429B1ZB',
            ),
            customer: InvoiceParty(
              name: o.customerName,
              phone: o.customerPhone,
              address: o.addressText,
            ),
            items: o.items
                .map(
                  (i) => InvoiceLineItem(
                    name: i.productName,
                    unitLabel: i.unitLabel,
                    quantity: i.quantity,
                    unitPrice: i.unitPrice.toDouble(),
                    lineTotal: i.lineTotal.toDouble(),
                  ),
                )
                .toList(),
            subtotal: o.subtotal.toDouble(),
            deliveryFee: o.deliveryFee.toDouble(),
            handlingFee: o.handlingFee.toDouble(),
            taxableValue: taxable,
            cgst: double.parse((gst / 2).toStringAsFixed(2)),
            sgst: double.parse((gst / 2).toStringAsFixed(2)),
            totalTax: gst,
            total: o.total.toDouble(),
          );
          _loading = false;
        });
        return;
      }
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _copyInvoiceText() async {
    final inv = _invoice;
    if (inv == null) return;
    final b = StringBuffer()
      ..writeln('TAX INVOICE — ${inv.seller.name}')
      ..writeln('Invoice No: ${inv.invoiceNumber}')
      ..writeln('Order No:   #${inv.orderNumber}')
      ..writeln('Date:       ${_fmtDate(inv.createdAt)}')
      ..writeln('Seller:     ${inv.seller.address}')
      ..writeln('GSTIN:      ${inv.seller.gstin ?? "-"}')
      ..writeln('--------------------------------')
      ..writeln('Billed To:  ${inv.customer.name}')
      ..writeln('Phone:      ${inv.customer.phone}')
      ..writeln('Address:    ${inv.customer.address}')
      ..writeln('--------------------------------');
    for (final item in inv.items) {
      b.writeln(
        '${item.quantity}x ${item.name} ${item.unitLabel} — ₹${item.lineTotal.toStringAsFixed(0)}',
      );
    }
    b
      ..writeln('--------------------------------')
      ..writeln('Subtotal:      ₹${inv.subtotal.toStringAsFixed(2)}')
      ..writeln('Delivery Fee:  ₹${inv.deliveryFee.toStringAsFixed(2)}')
      ..writeln('Handling Fee:  ₹${inv.handlingFee.toStringAsFixed(2)}')
      ..writeln('Taxable Value: ₹${inv.taxableValue.toStringAsFixed(2)}')
      ..writeln('CGST (2.5%):   ₹${inv.cgst.toStringAsFixed(2)}')
      ..writeln('SGST (2.5%):   ₹${inv.sgst.toStringAsFixed(2)}')
      ..writeln('GRAND TOTAL:   ₹${inv.total.toStringAsFixed(2)}')
      ..writeln(
        'Payment:       ${inv.paymentMethod.toUpperCase()} (${inv.paymentStatus.toUpperCase()})',
      );
    await Clipboard.setData(ClipboardData(text: b.toString()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Invoice copied to clipboard')),
    );
  }

  Future<Uint8List> _buildInvoicePdf(OrderInvoice inv) async {
    final doc = pw.Document(
      title: 'Invoice ${inv.invoiceNumber}',
      author: 'Sheetal Ice Cream',
    );

    const brandPink = PdfColor.fromInt(0xFFEE1373);
    const softPink = PdfColor.fromInt(0xFFFFF0F7);
    const borderPink = PdfColor.fromInt(0xFFF3C6DB);
    const darkInk = PdfColor.fromInt(0xFF1F1630);
    const mutedInk = PdfColor.fromInt(0xFF6B5E7A);

    String rs(double v) => 'Rs. ${v.toStringAsFixed(2)}';

    pw.Widget pdfRow(String label, String value, {bool bold = false}) {
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              label,
              style: pw.TextStyle(
                fontSize: bold ? 11.5 : 10,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                color: bold ? darkInk : mutedInk,
              ),
            ),
            pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: bold ? 12.5 : 10,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.bold,
                color: bold ? brandPink : darkInk,
              ),
            ),
          ],
        ),
      );
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => [
          // Brand Header
          pw.Container(
            padding: const pw.EdgeInsets.all(16),
            decoration: pw.BoxDecoration(
              color: softPink,
              borderRadius: pw.BorderRadius.circular(10),
              border: pw.Border.all(color: borderPink),
            ),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'SHEETAL ICE CREAM',
                        style: pw.TextStyle(
                          fontSize: 18,
                          fontWeight: pw.FontWeight.bold,
                          color: brandPink,
                        ),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        inv.seller.name,
                        style: pw.TextStyle(
                          fontSize: 11.5,
                          fontWeight: pw.FontWeight.bold,
                          color: darkInk,
                        ),
                      ),
                      pw.Text(
                        inv.seller.address,
                        style: const pw.TextStyle(
                          fontSize: 9.5,
                          color: mutedInk,
                        ),
                      ),
                      if (inv.seller.phone.isNotEmpty)
                        pw.Text(
                          'Phone: ${inv.seller.phone}',
                          style: const pw.TextStyle(
                            fontSize: 9.5,
                            color: mutedInk,
                          ),
                        ),
                      if (inv.seller.gstin != null &&
                          inv.seller.gstin!.isNotEmpty)
                        pw.Text(
                          'GSTIN: ${inv.seller.gstin}',
                          style: pw.TextStyle(
                            fontSize: 9.5,
                            fontWeight: pw.FontWeight.bold,
                            color: darkInk,
                          ),
                        ),
                    ],
                  ),
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'TAX INVOICE',
                      style: pw.TextStyle(
                        fontSize: 14,
                        fontWeight: pw.FontWeight.bold,
                        color: darkInk,
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: pw.BoxDecoration(
                        color: brandPink,
                        borderRadius: pw.BorderRadius.circular(6),
                      ),
                      child: pw.Text(
                        inv.paymentStatus.toUpperCase(),
                        style: pw.TextStyle(
                          fontSize: 8.5,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 16),

          // Invoice Meta & Customer
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'BILLED TO',
                      style: pw.TextStyle(
                        fontSize: 9,
                        fontWeight: pw.FontWeight.bold,
                        color: mutedInk,
                      ),
                    ),
                    pw.SizedBox(height: 3),
                    pw.Text(
                      inv.customer.name,
                      style: pw.TextStyle(
                        fontSize: 11.5,
                        fontWeight: pw.FontWeight.bold,
                        color: darkInk,
                      ),
                    ),
                    if (inv.customer.phone.isNotEmpty)
                      pw.Text(
                        inv.customer.phone,
                        style: const pw.TextStyle(fontSize: 9.5, color: mutedInk),
                      ),
                    pw.Text(
                      inv.customer.address,
                      style: const pw.TextStyle(fontSize: 9.5, color: mutedInk),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 20),
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'Invoice No: ${inv.invoiceNumber}',
                      style: pw.TextStyle(
                        fontSize: 10,
                        fontWeight: pw.FontWeight.bold,
                        color: darkInk,
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      'Order No: #${inv.orderNumber}',
                      style: const pw.TextStyle(fontSize: 9.5, color: mutedInk),
                    ),
                    pw.Text(
                      'Date: ${_fmtDate(inv.createdAt)}',
                      style: const pw.TextStyle(fontSize: 9.5, color: mutedInk),
                    ),
                    pw.Text(
                      'Payment: Online (Razorpay)',
                      style: const pw.TextStyle(fontSize: 9.5, color: mutedInk),
                    ),
                  ],
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 18),

          // Items Table
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              fontSize: 9.5,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(color: brandPink),
            cellStyle: const pw.TextStyle(fontSize: 9.5, color: darkInk),
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 6,
            ),
            border: pw.TableBorder.all(color: borderPink, width: 0.6),
            columnWidths: {
              0: const pw.FlexColumnWidth(4),
              1: const pw.FlexColumnWidth(1),
              2: const pw.FlexColumnWidth(1.6),
              3: const pw.FlexColumnWidth(1.8),
            },
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.center,
              2: pw.Alignment.centerRight,
              3: pw.Alignment.centerRight,
            },
            headers: const ['Item', 'Qty', 'Rate', 'Amount'],
            data: [
              for (final item in inv.items)
                [
                  item.unitLabel.isNotEmpty
                      ? '${item.name} (${item.unitLabel})'
                      : item.name,
                  '${item.quantity}',
                  rs(item.unitPrice),
                  rs(item.lineTotal),
                ],
            ],
          ),
          pw.SizedBox(height: 16),

          // Totals Box
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Container(
              width: 240,
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                color: softPink,
                borderRadius: pw.BorderRadius.circular(8),
                border: pw.Border.all(color: borderPink),
              ),
              child: pw.Column(
                children: [
                  pdfRow('Items Subtotal', rs(inv.subtotal)),
                  pdfRow('Delivery Fee', rs(inv.deliveryFee)),
                  pdfRow('Handling Fee', rs(inv.handlingFee)),
                  pw.Divider(color: borderPink),
                  pdfRow('Taxable Value', rs(inv.taxableValue)),
                  pdfRow('CGST (2.5%)', rs(inv.cgst)),
                  pdfRow('SGST (2.5%)', rs(inv.sgst)),
                  pw.Divider(color: brandPink),
                  pdfRow('Grand Total', rs(inv.total), bold: true),
                ],
              ),
            ),
          ),
          pw.SizedBox(height: 24),

          pw.Center(
            child: pw.Text(
              'Thank you for ordering from Sheetal Ice Cream! (100% Pure Milk)',
              style: const pw.TextStyle(fontSize: 9.5, color: mutedInk),
            ),
          ),
        ],
      ),
    );

    return doc.save();
  }

  Future<void> _downloadInvoicePdf() async {
    final inv = _invoice;
    if (inv == null || _exportingPdf) return;
    setState(() => _exportingPdf = true);
    try {
      final bytes = await _buildInvoicePdf(inv);
      final safeName = inv.invoiceNumber.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      await Printing.sharePdf(
        bytes: bytes,
        filename: 'Sheetal_Invoice_$safeName.pdf',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not export PDF: $e')),
      );
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  Future<void> _printInvoicePdf() async {
    final inv = _invoice;
    if (inv == null || _exportingPdf) return;
    setState(() => _exportingPdf = true);
    try {
      await Printing.layoutPdf(
        name: 'Sheetal_Invoice_${inv.invoiceNumber}',
        onLayout: (_) => _buildInvoicePdf(inv),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open print preview: $e')),
      );
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFF8FC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.deepInk,
        elevation: 0,
        title: const Text(
          'Tax Invoice',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          if (_invoice != null) ...[
            IconButton(
              tooltip: 'Download Invoice PDF',
              onPressed: _exportingPdf ? null : _downloadInvoicePdf,
              icon: const Icon(
                Icons.picture_as_pdf_rounded,
                color: AppColors.primary,
              ),
            ),
            IconButton(
              tooltip: 'Copy Invoice',
              onPressed: _copyInvoiceText,
              icon: const Icon(Icons.copy_rounded, color: AppColors.primary),
            ),
          ],
        ],
      ),
      body: _loading
          ? const Center(
              child: IceCreamLoader(label: 'Preparing invoice…'),
            )
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Could not load invoice:\n$_error',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _load,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : _buildBody(_invoice!),
    );
  }

  Widget _buildBody(OrderInvoice inv) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.borderPink),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'SHEETAL ICE CREAM',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: AppColors.primary,
                            letterSpacing: 0.4,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          inv.seller.name,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.deepInk,
                          ),
                        ),
                        Text(
                          inv.seller.address,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.softMuted,
                          ),
                        ),
                        if (inv.seller.gstin != null &&
                            inv.seller.gstin!.isNotEmpty)
                          Text(
                            'GSTIN: ${inv.seller.gstin}',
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
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      inv.paymentStatus.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 24),

              // Meta
              Row(
                children: [
                  Expanded(
                    child: _Meta('Invoice No.', inv.invoiceNumber),
                  ),
                  Expanded(
                    child: _Meta('Order No.', '#${inv.orderNumber}'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _Meta('Date', _fmtDate(inv.createdAt)),
                  ),
                  Expanded(
                    child: _Meta(
                      'Payment',
                      'Online (Razorpay)',
                    ),
                  ),
                ],
              ),
              const Divider(height: 24),

              // Billed to
              const Text(
                'BILLED TO',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: AppColors.softMuted,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                inv.customer.name,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppColors.deepInk,
                ),
              ),
              if (inv.customer.phone.isNotEmpty)
                Text(
                  inv.customer.phone,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.softMuted,
                  ),
                ),
              Text(
                inv.customer.address,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.softMuted,
                  height: 1.35,
                ),
              ),
              const Divider(height: 24),

              // Items table header
              const Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: Text(
                      'ITEM',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: AppColors.softMuted,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      'QTY',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: AppColors.softMuted,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      'AMOUNT',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: AppColors.softMuted,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              for (final item in inv.items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 5,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.deepInk,
                              ),
                            ),
                            if (item.unitLabel.isNotEmpty)
                              Text(
                                item.unitLabel,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.softMuted,
                                ),
                              ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          '${item.quantity}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(
                          '₹${item.lineTotal.toStringAsFixed(2)}',
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const Divider(height: 24),

              // Totals & Tax
              _AmtRow('Items Subtotal', inv.subtotal),
              _AmtRow('Delivery Fee', inv.deliveryFee),
              _AmtRow('Handling Fee', inv.handlingFee),
              const SizedBox(height: 6),
              _AmtRow('Taxable Value', inv.taxableValue, subtle: true),
              _AmtRow('CGST (2.5%)', inv.cgst, subtle: true),
              _AmtRow('SGST (2.5%)', inv.sgst, subtle: true),
              const Divider(height: 20),
              Row(
                children: [
                  const Text(
                    'Grand Total (incl. GST)',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: AppColors.deepInk,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '₹${inv.total.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: FilledButton.icon(
            onPressed: _exportingPdf ? null : _downloadInvoicePdf,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: _exportingPdf
                ? const IceCreamLoader.small(size: 22)
                : const Icon(Icons.download_rounded, size: 20),
            label: Text(
              _exportingPdf ? 'Generating PDF…' : 'Download Invoice PDF',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _exportingPdf ? null : _printInvoicePdf,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.royalPurple,
                  side: const BorderSide(color: AppColors.borderPink),
                  minimumSize: const Size.fromHeight(44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.print_outlined, size: 18),
                label: const Text(
                  'Print / Save',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _copyInvoiceText,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.royalPurple,
                  side: const BorderSide(color: AppColors.borderPink),
                  minimumSize: const Size.fromHeight(44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.copy_rounded, size: 17),
                label: const Text(
                  'Copy Text',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  String _fmtDate(DateTime d) {
    const m = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final min = d.minute.toString().padLeft(2, '0');
    final ap = d.hour >= 12 ? 'PM' : 'AM';
    return '${d.day} ${m[d.month - 1]} ${d.year}, $h:$min $ap';
  }
}

class _Meta extends StatelessWidget {
  const _Meta(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: AppColors.softMuted,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: AppColors.deepInk,
          ),
        ),
      ],
    );
  }
}

class _AmtRow extends StatelessWidget {
  const _AmtRow(this.label, this.amount, {this.subtle = false});

  final String label;
  final double amount;
  final bool subtle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: subtle ? 12 : 13,
              color: AppColors.softMuted,
            ),
          ),
          const Spacer(),
          Text(
            '₹${amount.toStringAsFixed(2)}',
            style: TextStyle(
              fontSize: subtle ? 12 : 13,
              fontWeight: subtle ? FontWeight.w600 : FontWeight.w700,
              color: subtle ? AppColors.softMuted : AppColors.deepInk,
            ),
          ),
        ],
      ),
    );
  }
}
