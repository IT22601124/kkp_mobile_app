import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import '../resources/image_resource.dart';

class ReceiptLineItem {
  final String name;
  final String? code;
  final int quantity;
  final double unitPrice;
  final String? unit;
  final double? lineTotal;

  const ReceiptLineItem({
    required this.name,
    this.code,
    required this.quantity,
    required this.unitPrice,
    this.unit,
    this.lineTotal,
  });

  double get total => lineTotal ?? (quantity * unitPrice);
}

class ReceiptData {
  final String saleCode;
  final String shopName;
  final String? ownerName;
  final String? shopPhone;
  final String? shopAddress;
  final double totalAmount;
  final double paidAmount;
  final double discount;
  final double tax;
  final String paymentType;
  final String? bankInfo;
  final String? refNo;
  final String? paymentDueDate;
  final String? notes;
  final DateTime dateTime;
  final String? repName;
  final String? repCode;
  final String? repPhone;
  final String? branchName;
  final List<ReceiptLineItem> items;

  const ReceiptData({
    required this.saleCode,
    required this.shopName,
    this.ownerName,
    this.shopPhone,
    this.shopAddress,
    required this.totalAmount,
    required this.paidAmount,
    this.discount = 0.0,
    this.tax = 0.0,
    required this.paymentType,
    this.bankInfo,
    this.refNo,
    this.paymentDueDate,
    this.notes,
    required this.dateTime,
    this.repName,
    this.repCode,
    this.repPhone,
    this.branchName,
    this.items = const [],
  });

  double get balanceDue => (totalAmount - paidAmount).clamp(0.0, double.infinity);

  double get subtotal {
    if (items.isNotEmpty) {
      return items.fold(0.0, (sum, item) => sum + item.total);
    }
    return totalAmount + discount - tax;
  }

  String get paymentStatus {
    if (balanceDue <= 0.009) return 'PAID IN FULL';
    if (paidAmount > 0) return 'PARTIAL PAYMENT';
    return 'CREDIT SALE';
  }
}

class ReceiptPdfService {
  static const PdfColor _brandOrange = PdfColor.fromInt(0xFFFF4700);
  static const PdfColor _darkNavy = PdfColor.fromInt(0xFF0F172A);
  static const PdfColor _slateText = PdfColor.fromInt(0xFF475569);
  static const PdfColor _mutedText = PdfColor.fromInt(0xFF64748B);
  static const PdfColor _lightSurface = PdfColor.fromInt(0xFFF8FAFC);
  static const PdfColor _borderColor = PdfColor.fromInt(0xFFE2E8F0);
  static const PdfColor _emerald = PdfColor.fromInt(0xFF059669);
  static const PdfColor _emeraldBg = PdfColor.fromInt(0xFFECFDF5);
  static const PdfColor _rose = PdfColor.fromInt(0xFFE11D48);
  static const PdfColor _roseBg = PdfColor.fromInt(0xFFFFF1F2);
  static const PdfColor _amber = PdfColor.fromInt(0xFFD97706);
  static const PdfColor _amberBg = PdfColor.fromInt(0xFFFFFBEB);

  static String _formatCurrency(double amount) {
    final fixed = amount.toStringAsFixed(2);
    final parts = fixed.split('.');
    final intPart = parts[0];
    final decPart = parts[1];
    final buffer = StringBuffer();
    for (int i = 0; i < intPart.length; i++) {
      final posFromEnd = intPart.length - i;
      if (i > 0 && posFromEnd % 3 == 0) {
        buffer.write(',');
      }
      buffer.write(intPart[i]);
    }
    return 'LKR ${buffer.toString()}.$decPart';
  }

  static String _formatDateTime(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = dt.year.toString();
    final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final min = dt.minute.toString().padLeft(2, '0');
    final amPm = dt.hour >= 12 ? 'PM' : 'AM';
    return '$d/$m/$y  $hour12:$min $amPm';
  }

  static List<ReceiptLineItem> parseItemsFromSaleMap(Map<String, dynamic> sale) {
    final rawItems = sale['items'] ?? sale['sale_items'];
    if (rawItems is! List) return const [];

    double parseDouble(dynamic val) {
      if (val == null) return 0.0;
      if (val is num) return val.toDouble();
      return double.tryParse(val.toString()) ?? 0.0;
    }

    int parseInt(dynamic val) {
      if (val == null) return 0;
      if (val is int) return val;
      if (val is num) return val.toInt();
      return int.tryParse(val.toString()) ?? 0;
    }

    final List<ReceiptLineItem> parsed = [];
    for (final entry in rawItems) {
      if (entry is! Map) continue;
      final itemObj = entry['item'] is Map ? entry['item'] as Map : null;
      final itemName = (entry['item_name'] ??
              entry['itemName'] ??
              itemObj?['item_name'] ??
              itemObj?['name'] ??
              entry['name'] ??
              'Item #${entry['item_id'] ?? ''}')
          .toString()
          .trim();
      final itemCode = (entry['item_code'] ??
              entry['code'] ??
              itemObj?['item_code'] ??
              itemObj?['code'])
          ?.toString()
          .trim();
      final qty = parseInt(entry['quantity'] ?? entry['qty'] ?? 1);
      final unitPrice = parseDouble(
        entry['unit_price'] ?? entry['unitPrice'] ?? entry['price'] ?? itemObj?['unit_price'],
      );
      final lineTotalRaw = entry['total'] ?? entry['line_total'] ?? entry['subtotal'];
      final lineTotal = lineTotalRaw != null ? parseDouble(lineTotalRaw) : null;
      final unit = (entry['unit'] ?? itemObj?['unit'])?.toString();

      parsed.add(
        ReceiptLineItem(
          name: itemName.isEmpty ? 'Product' : itemName,
          code: (itemCode != null && itemCode.isNotEmpty) ? itemCode : null,
          quantity: qty > 0 ? qty : 1,
          unitPrice: unitPrice,
          unit: unit,
          lineTotal: lineTotal,
        ),
      );
    }
    return parsed;
  }

  static Future<File> generateReceiptPdf(ReceiptData data) async {
    final pdf = pw.Document(
      title: 'Sale Receipt - ${data.saleCode}',
      author: 'SB Distribution',
    );

    pw.MemoryImage? logoImage;
    try {
      final byteData = await rootBundle.load(ImageResource.logo);
      logoImage = pw.MemoryImage(byteData.buffer.asUint8List());
    } catch (_) {
      logoImage = null;
    }

    final statusColor = data.balanceDue <= 0.009
        ? _emerald
        : (data.paidAmount > 0 ? _amber : _rose);
    final statusBg = data.balanceDue <= 0.009
        ? _emeraldBg
        : (data.paidAmount > 0 ? _amberBg : _roseBg);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(32, 32, 32, 32),
        footer: (context) => pw.Column(
          children: [
            pw.Divider(color: _borderColor, thickness: 0.8),
            pw.SizedBox(height: 6),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'This is a computer-generated receipt and requires no physical signature.',
                  style: const pw.TextStyle(fontSize: 8.5, color: _mutedText),
                ),
                pw.Text(
                  'Page ${context.pageNumber} of ${context.pagesCount}',
                  style: const pw.TextStyle(fontSize: 8.5, color: _mutedText),
                ),
              ],
            ),
          ],
        ),
        build: (context) => [
          // Top Brand Accent Bar
          pw.Container(
            height: 5,
            decoration: const pw.BoxDecoration(
              color: _brandOrange,
              borderRadius: pw.BorderRadius.all(pw.Radius.circular(3)),
            ),
          ),
          pw.SizedBox(height: 18),

          // Header: Logo + Company Name + Receipt Badge
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    if (logoImage != null) ...[
                      pw.Container(
                        width: 48,
                        height: 48,
                        padding: const pw.EdgeInsets.all(4),
                        decoration: pw.BoxDecoration(
                          color: _lightSurface,
                          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(10)),
                          border: pw.Border.all(color: _borderColor, width: 0.8),
                        ),
                        child: pw.Image(logoImage, fit: pw.BoxFit.contain),
                      ),
                      pw.SizedBox(width: 12),
                    ],
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            'SB DISTRIBUTION',
                            style: pw.TextStyle(
                              fontSize: 18,
                              fontWeight: pw.FontWeight.bold,
                              color: _darkNavy,
                              letterSpacing: 0.6,
                            ),
                          ),
                          pw.SizedBox(height: 2),
                          pw.Text(
                            (data.branchName != null && data.branchName!.trim().isNotEmpty)
                                ? 'Branch: ${data.branchName}'
                                : 'Official Sales Receipt',
                            style: const pw.TextStyle(
                              fontSize: 10,
                              color: _slateText,
                            ),
                          ),
                          if (data.repName != null && data.repName!.trim().isNotEmpty) ...[
                            pw.SizedBox(height: 2),
                            pw.Text(
                              'Sales Rep: ${data.repName}${(data.repCode != null && data.repCode!.isNotEmpty) ? ' (${data.repCode})' : ''}',
                              style: const pw.TextStyle(
                                fontSize: 9.5,
                                color: _mutedText,
                              ),
                            ),
                          ],
                          if (data.repPhone != null && data.repPhone!.trim().isNotEmpty)
                            pw.Text(
                              'Tel: ${data.repPhone}',
                              style: const pw.TextStyle(
                                fontSize: 9.5,
                                color: _mutedText,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 16),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    'SALES RECEIPT',
                    style: pw.TextStyle(
                      fontSize: 16,
                      fontWeight: pw.FontWeight.bold,
                      color: _brandOrange,
                      letterSpacing: 1.0,
                    ),
                  ),
                  pw.SizedBox(height: 6),
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: pw.BoxDecoration(
                      color: statusBg,
                      borderRadius: const pw.BorderRadius.all(pw.Radius.circular(12)),
                      border: pw.Border.all(color: statusColor, width: 0.8),
                    ),
                    child: pw.Text(
                      data.paymentStatus,
                      style: pw.TextStyle(
                        fontSize: 8.5,
                        fontWeight: pw.FontWeight.bold,
                        color: statusColor,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),

          pw.SizedBox(height: 20),

          // Customer & Receipt Meta Info Card
          pw.Container(
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
              color: _lightSurface,
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
              border: pw.Border.all(color: _borderColor, width: 0.8),
            ),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                // Billed To
                pw.Expanded(
                  flex: 5,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'BILLED TO',
                        style: pw.TextStyle(
                          fontSize: 8.5,
                          fontWeight: pw.FontWeight.bold,
                          color: _mutedText,
                          letterSpacing: 0.8,
                        ),
                      ),
                      pw.SizedBox(height: 5),
                      pw.Text(
                        data.shopName,
                        style: pw.TextStyle(
                          fontSize: 13,
                          fontWeight: pw.FontWeight.bold,
                          color: _darkNavy,
                        ),
                      ),
                      if (data.ownerName != null && data.ownerName!.trim().isNotEmpty) ...[
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'Owner: ${data.ownerName}',
                          style: const pw.TextStyle(fontSize: 9.5, color: _slateText),
                        ),
                      ],
                      if (data.shopPhone != null && data.shopPhone!.trim().isNotEmpty) ...[
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'Phone: ${data.shopPhone}',
                          style: const pw.TextStyle(fontSize: 9.5, color: _slateText),
                        ),
                      ],
                      if (data.shopAddress != null && data.shopAddress!.trim().isNotEmpty) ...[
                        pw.SizedBox(height: 2),
                        pw.Text(
                          data.shopAddress!,
                          style: const pw.TextStyle(fontSize: 9.5, color: _slateText),
                        ),
                      ],
                    ],
                  ),
                ),
                pw.SizedBox(width: 16),
                // Receipt Metadata
                pw.Expanded(
                  flex: 5,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'RECEIPT DETAILS',
                        style: pw.TextStyle(
                          fontSize: 8.5,
                          fontWeight: pw.FontWeight.bold,
                          color: _mutedText,
                          letterSpacing: 0.8,
                        ),
                      ),
                      pw.SizedBox(height: 5),
                      _metaRow('Receipt No', data.saleCode, isBold: true),
                      _metaRow('Date & Time', _formatDateTime(data.dateTime)),
                      _metaRow('Payment Method', data.paymentType),
                      if (data.bankInfo != null && data.bankInfo!.trim().isNotEmpty)
                        _metaRow('Bank', data.bankInfo!),
                      if (data.refNo != null && data.refNo!.trim().isNotEmpty)
                        _metaRow('Reference No', data.refNo!),
                      if (data.paymentDueDate != null && data.paymentDueDate!.trim().isNotEmpty)
                        _metaRow('Payment Due', data.paymentDueDate!, isBold: true),
                    ],
                  ),
                ),
              ],
            ),
          ),

          pw.SizedBox(height: 20),

          // Line Items Table (if available)
          if (data.items.isNotEmpty) ...[
            pw.Text(
              'ITEMIZED SUMMARY',
              style: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: _mutedText,
                letterSpacing: 0.8,
              ),
            ),
            pw.SizedBox(height: 8),
            pw.Table(
              border: pw.TableBorder.symmetric(
                outside: const pw.BorderSide(color: _borderColor, width: 0.8),
                inside: const pw.BorderSide(color: _borderColor, width: 0.5),
              ),
              columnWidths: {
                0: const pw.FixedColumnWidth(28),
                1: const pw.FlexColumnWidth(4.2),
                2: const pw.FlexColumnWidth(1.3),
                3: const pw.FlexColumnWidth(2.0),
                4: const pw.FlexColumnWidth(2.2),
              },
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: _darkNavy),
                  children: [
                    _tableHeaderCell('#', align: pw.TextAlign.center),
                    _tableHeaderCell('Item Description'),
                    _tableHeaderCell('Qty', align: pw.TextAlign.center),
                    _tableHeaderCell('Unit Price', align: pw.TextAlign.right),
                    _tableHeaderCell('Total', align: pw.TextAlign.right),
                  ],
                ),
                ...List.generate(data.items.length, (index) {
                  final item = data.items[index];
                  final isEven = index % 2 == 1;
                  final qtyText = (item.unit != null && item.unit!.isNotEmpty)
                      ? '${item.quantity} ${item.unit}'
                      : '${item.quantity}';
                  final description = (item.code != null && item.code!.isNotEmpty)
                      ? '${item.name} (${item.code})'
                      : item.name;
                  return pw.TableRow(
                    decoration: pw.BoxDecoration(
                      color: isEven ? _lightSurface : PdfColors.white,
                    ),
                    children: [
                      _tableCell('${index + 1}', align: pw.TextAlign.center),
                      _tableCell(description, isBold: true),
                      _tableCell(qtyText, align: pw.TextAlign.center),
                      _tableCell(_formatCurrency(item.unitPrice), align: pw.TextAlign.right),
                      _tableCell(_formatCurrency(item.total), align: pw.TextAlign.right, isBold: true),
                    ],
                  );
                }),
              ],
            ),
            pw.SizedBox(height: 18),
          ],

          // Payment Totals Summary Box
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Left side: Notes & Thank You
              pw.Expanded(
                flex: 5,
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    if (data.notes != null && data.notes!.trim().isNotEmpty) ...[
                      pw.Container(
                        width: double.infinity,
                        padding: const pw.EdgeInsets.all(10),
                        decoration: pw.BoxDecoration(
                          color: _lightSurface,
                          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
                          border: pw.Border.all(color: _borderColor, width: 0.7),
                        ),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(
                              'NOTES',
                              style: pw.TextStyle(
                                fontSize: 8,
                                fontWeight: pw.FontWeight.bold,
                                color: _mutedText,
                                letterSpacing: 0.6,
                              ),
                            ),
                            pw.SizedBox(height: 4),
                            pw.Text(
                              data.notes!.trim(),
                              style: const pw.TextStyle(fontSize: 9.5, color: _slateText),
                            ),
                          ],
                        ),
                      ),
                      pw.SizedBox(height: 12),
                    ],
                    pw.Text(
                      'Thank you for your business!',
                      style: pw.TextStyle(
                        fontSize: 11,
                        fontWeight: pw.FontWeight.bold,
                        color: _darkNavy,
                      ),
                    ),
                    pw.SizedBox(height: 3),
                    pw.Text(
                      'Please retain this receipt for your records and future inquiries.',
                      style: const pw.TextStyle(fontSize: 9, color: _mutedText),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 20),
              // Right side: Totals Box
              pw.Expanded(
                flex: 5,
                child: pw.Container(
                  padding: const pw.EdgeInsets.all(14),
                  decoration: pw.BoxDecoration(
                    color: _lightSurface,
                    borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
                    border: pw.Border.all(color: _borderColor, width: 0.9),
                  ),
                  child: pw.Column(
                    children: [
                      if (data.items.isNotEmpty || data.discount > 0 || data.tax > 0) ...[
                        _summaryRow('Subtotal', _formatCurrency(data.subtotal)),
                        pw.SizedBox(height: 5),
                      ],
                      if (data.discount > 0) ...[
                        _summaryRow('Discount', '- ${_formatCurrency(data.discount)}', valueColor: _emerald),
                        pw.SizedBox(height: 5),
                      ],
                      if (data.tax > 0) ...[
                        _summaryRow('Tax', _formatCurrency(data.tax)),
                        pw.SizedBox(height: 5),
                      ],
                      if (data.items.isNotEmpty || data.discount > 0 || data.tax > 0) ...[
                        pw.Divider(color: _borderColor, thickness: 0.8),
                        pw.SizedBox(height: 4),
                      ],
                      _summaryRow(
                        'Total Amount',
                        _formatCurrency(data.totalAmount),
                        isBold: true,
                        fontSize: 12,
                        valueColor: _darkNavy,
                      ),
                      pw.SizedBox(height: 6),
                      _summaryRow(
                        'Paid Amount',
                        _formatCurrency(data.paidAmount),
                        isBold: true,
                        valueColor: _emerald,
                      ),
                      pw.SizedBox(height: 8),
                      pw.Container(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: pw.BoxDecoration(
                          color: data.balanceDue > 0 ? _roseBg : _emeraldBg,
                          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
                        ),
                        child: _summaryRow(
                          'Balance Due',
                          _formatCurrency(data.balanceDue),
                          isBold: true,
                          fontSize: 11,
                          labelColor: data.balanceDue > 0 ? _rose : _emerald,
                          valueColor: data.balanceDue > 0 ? _rose : _emerald,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    final safeCode = data.saleCode.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final outputDir = await getTemporaryDirectory();
    final file = File('${outputDir.path}/Receipt_$safeCode.pdf');
    await file.writeAsBytes(await pdf.save());
    return file;
  }

  static Future<void> shareReceiptPdf(ReceiptData data) async {
    final file = await generateReceiptPdf(data);
    final fileName = file.uri.pathSegments.last;

    // ignore: deprecated_member_use
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/pdf', name: fileName)],
      subject: 'Sale Receipt - ${data.saleCode}',
      text:
          'Sale Receipt (${data.saleCode}) for ${data.shopName} | Total: ${_formatCurrency(data.totalAmount)} | Paid: ${_formatCurrency(data.paidAmount)}',
    );
  }

  static pw.Widget _metaRow(String label, String value, {bool isBold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 3),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 80,
            child: pw.Text(
              '$label:',
              style: const pw.TextStyle(fontSize: 9, color: _mutedText),
            ),
          ),
          pw.Expanded(
            child: pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: 9.5,
                fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
                color: _darkNavy,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _tableHeaderCell(String text, {pw.TextAlign align = pw.TextAlign.left}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 9,
          fontWeight: pw.FontWeight.bold,
          color: PdfColors.white,
        ),
      ),
    );
  }

  static pw.Widget _tableCell(
    String text, {
    pw.TextAlign align = pw.TextAlign.left,
    bool isBold = false,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 9,
          fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: _darkNavy,
        ),
      ),
    );
  }

  static pw.Widget _summaryRow(
    String label,
    String value, {
    bool isBold = false,
    double fontSize = 10,
    PdfColor labelColor = _slateText,
    PdfColor valueColor = _darkNavy,
  }) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(
          label,
          style: pw.TextStyle(
            fontSize: fontSize,
            fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: labelColor,
          ),
        ),
        pw.SizedBox(width: 8),
        pw.Text(
          value,
          style: pw.TextStyle(
            fontSize: fontSize,
            fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: valueColor,
          ),
        ),
      ],
    );
  }
}
