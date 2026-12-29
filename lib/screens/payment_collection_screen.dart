import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/shop_model.dart';
import '../provider/auth_provider.dart';
import '../provider/bank_account_provider.dart';
import '../provider/shop_provider.dart';
import '../provider/sales_provider.dart';
import '../services/offline_sync_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_snack_bar.dart';
import '../widgets/credit_limit_request_sheet.dart';

class PaymentCollectionScreen extends StatefulWidget {
  const PaymentCollectionScreen({super.key});

  @override
  State<PaymentCollectionScreen> createState() =>
      _PaymentCollectionScreenState();
}

class _PaymentCollectionScreenState extends State<PaymentCollectionScreen> {
  int? _sendingReminderShopId;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ShopProvider>().getCreditShops();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  double _parseDouble(dynamic val) {
    if (val == null) return 0.0;
    if (val is num) return val.toDouble();
    if (val is String) return double.tryParse(val) ?? 0.0;
    return 0.0;
  }

  String _formatDateOnly(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    final trimmed = raw.trim();
    return trimmed.length >= 10 ? trimmed.substring(0, 10) : trimmed;
  }

  bool _isOverdue(String? dateStr) {
    if (dateStr == null || dateStr.trim().isEmpty) return false;
    final parsed = DateTime.tryParse(_formatDateOnly(dateStr));
    if (parsed == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return parsed.isBefore(today);
  }

  Future<void> _sendWhatsAppReminder(
    ShopModel shop, {
    List<Map<String, dynamic>>? creditSales,
  }) async {
    if (_sendingReminderShopId == shop.id) return;

    final salesProvider = context.read<SalesProvider>();
    final user = context.read<AuthProvider>().user;

    List<Map<String, dynamic>> sales = creditSales ?? [];
    if (creditSales == null) {
      setState(() => _sendingReminderShopId = shop.id);
      try {
        sales = await salesProvider.getShopCreditSales(shop.id);
      } catch (_) {
        sales = [];
      } finally {
        if (mounted) {
          setState(() => _sendingReminderShopId = null);
        }
      }
    }

    final dueDates = sales
        .map((s) => _formatDateOnly(s['payment_due_date']?.toString()))
        .where((d) => d.isNotEmpty)
        .toList()
      ..sort();

    final earliestDueDate = dueDates.isNotEmpty
        ? dueDates.first
        : (shop.nextDueDate != null && shop.nextDueDate!.isNotEmpty
              ? _formatDateOnly(shop.nextDueDate)
              : null);

    final invoiceLines = <String>[];
    for (final s in sales) {
      final dueAmt = _parseDouble(s['effective_due_amount'] ?? s['due_amount']);
      if (dueAmt <= 0.009) continue;
      final code = (s['sale_code'] ?? 'SALE-${s['id']}').toString();
      final dDate = _formatDateOnly(s['payment_due_date']?.toString());
      final dueSuffix = dDate.isNotEmpty ? ' (Due: $dDate)' : '';
      invoiceLines.add('• $code: LKR ${dueAmt.toStringAsFixed(2)}$dueSuffix');
    }

    final greetingName = shop.ownerName.trim().isNotEmpty
        ? shop.ownerName.trim()
        : shop.shopName;
    final repName = (user?.repProfile?.name ?? user?.name ?? '').trim();
    final repPhone = (user?.repProfile?.phone ?? user?.phone ?? '').trim();

    final buffer = StringBuffer()
      ..writeln('*Payment Reminder - SB Distribution*')
      ..writeln()
      ..writeln('Dear $greetingName,')
      ..writeln(
        'This is a friendly reminder regarding the outstanding credit balance for *${shop.shopName}*.',
      )
      ..writeln()
      ..writeln(
        '*Total Credit Balance:* LKR ${shop.currentCreditBalance.toStringAsFixed(2)}',
      );

    if (earliestDueDate != null && earliestDueDate.isNotEmpty) {
      buffer.writeln('*Payment Due Date:* $earliestDueDate');
    }

    if (invoiceLines.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('*Pending Credit Invoices:*');
      for (final line in invoiceLines) {
        buffer.writeln(line);
      }
    }

    buffer
      ..writeln()
      ..writeln(
        'Kindly arrange the payment on or before the due date. Please ignore this message if already settled.',
      )
      ..writeln()
      ..writeln('Thank you!');

    if (repName.isNotEmpty) {
      buffer.writeln(repPhone.isNotEmpty ? '$repName ($repPhone)' : repName);
    }

    final encodedMsg = Uri.encodeComponent(buffer.toString().trim());

    String? formattedPhone;
    if (shop.phone.trim().isNotEmpty) {
      String cleanPhone = shop.phone.replaceAll(RegExp(r'\D'), '');
      if (cleanPhone.startsWith('0') && cleanPhone.length == 10) {
        cleanPhone = '94${cleanPhone.substring(1)}';
      } else if (!cleanPhone.startsWith('94') && cleanPhone.length == 9) {
        cleanPhone = '94$cleanPhone';
      }
      if (cleanPhone.isNotEmpty) {
        formattedPhone = cleanPhone;
      }
    }

    final appUri = formattedPhone != null
        ? Uri.parse('whatsapp://send?phone=$formattedPhone&text=$encodedMsg')
        : Uri.parse('whatsapp://send?text=$encodedMsg');
    final webUri = formattedPhone != null
        ? Uri.parse('https://wa.me/$formattedPhone?text=$encodedMsg')
        : Uri.parse('https://wa.me/?text=$encodedMsg');

    try {
      bool launched = await launchUrl(
        appUri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        launched = await launchUrl(
          webUri,
          mode: LaunchMode.externalApplication,
        );
      }
      if (!launched && mounted) {
        AppSnackBar.showError(
          context,
          title: 'WhatsApp Unavailable',
          message: 'Could not open WhatsApp. Please ensure it is installed.',
        );
      }
    } catch (_) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          title: 'WhatsApp Error',
          message: 'Failed to launch WhatsApp.',
        );
      }
    }
  }

  void _showShopCreditDetailsSheet(ShopModel shop) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Create the Future once so sheet drags/rebuilds do not re-fetch repeatedly
    final creditSalesFuture =
        context.read<SalesProvider>().getShopCreditSales(shop.id);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.darkCard : AppColors.lightCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.95,
          expand: false,
          builder: (context, scrollController) {
            return FutureBuilder<List<Map<String, dynamic>>>(
              future: creditSalesFuture,
              builder: (context, snapshot) {
                return Padding(
                  padding: const EdgeInsets.all(20.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  shop.shopName,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Owner: ${shop.ownerName.isNotEmpty ? shop.ownerName : "N/A"} | Phone: ${shop.phone.isNotEmpty ? shop.phone : "N/A"}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark
                                        ? AppColors.darkTextSub
                                        : AppColors.lightTextSub,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const Divider(height: 16),

                      // Credit Summary Banner
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.roseDanger.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppColors.roseDanger.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Current Credit Balance:',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  'LKR ${shop.currentCreditBalance.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 16,
                                    color: AppColors.roseDanger,
                                  ),
                                ),
                              ],
                            ),
                            if (shop.hasPendingSettlementCredit) ...[
                              const SizedBox(height: 6),
                              Text(
                                'Posted: LKR ${shop.postedCreditBalance.toStringAsFixed(2)}'
                                '${shop.pendingCreditIssued > 0.009 ? '  •  +Pending Credit: LKR ${shop.pendingCreditIssued.toStringAsFixed(2)}' : ''}'
                                '${shop.pendingCreditCollected > 0.009 ? '  •  -Pending Collected: LKR ${shop.pendingCreditCollected.toStringAsFixed(2)}' : ''}',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.amberWarning,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      const Text(
                        'Credit Sales History:',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primaryOrange,
                        ),
                      ),
                      const SizedBox(height: 8),

                      // Sales list
                      Expanded(
                        child: snapshot.connectionState ==
                                ConnectionState.waiting
                            ? Center(
                                child: LoadingAnimationWidget.hexagonDots(
                                  color: AppColors.primaryOrange,
                                  size: 38,
                                ),
                              )
                            : snapshot.hasError
                            ? Center(
                                child: Text(
                                  'Error: ${snapshot.error}',
                                  style: const TextStyle(
                                    color: AppColors.roseDanger,
                                  ),
                                ),
                              )
                            : (snapshot.data == null || snapshot.data!.isEmpty)
                            ? const Center(
                                child: Text(
                                  'No active credit sales records found.',
                                  style: TextStyle(
                                    color: AppColors.darkTextSub,
                                  ),
                                ),
                              )
                            : ListView.builder(
                                controller: scrollController,
                                itemCount: snapshot.data!.length,
                                itemBuilder: (context, index) {
                                  final sale = snapshot.data![index];
                                  final double total =
                                      _parseDouble(sale['total_amount']);
                                  final double paid =
                                      _parseDouble(sale['paid_amount']);
                                  final double due = _parseDouble(
                                    sale['effective_due_amount'] ??
                                        sale['due_amount'],
                                  );
                                  final double pendingCollected = _parseDouble(
                                    sale['pending_collected_amount'],
                                  );
                                  final bool isPendingSettlement =
                                      (sale['ledger_status'] ?? '')
                                          .toString()
                                          .toUpperCase() ==
                                      'PENDING_SETTLEMENT';
                                  final items = (sale['sales_items'] ??
                                      sale['items'] ??
                                      []) as List;
                                  final String saleCode =
                                      sale['sale_code'] ??
                                      'SALE-${sale['id']}';
                                  final String dateStr =
                                      sale['sale_date']?.toString() ?? '';
                                  final String? paymentDueDate =
                                      sale['payment_due_date']?.toString();

                                  return Card(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      side: BorderSide(
                                        color: isDark
                                            ? AppColors.darkBorder
                                            : AppColors.lightBorder,
                                      ),
                                    ),
                                    color: isDark
                                        ? AppColors.darkCard
                                        : AppColors.lightCard,
                                    child: Padding(
                                      padding: const EdgeInsets.all(12.0),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              Expanded(
                                                child: Row(
                                                  children: [
                                                    Flexible(
                                                      child: Text(
                                                        saleCode,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          fontSize: 13,
                                                          color: AppColors
                                                              .primaryOrange,
                                                        ),
                                                      ),
                                                    ),
                                                    if (isPendingSettlement) ...[
                                                      const SizedBox(width: 6),
                                                      Container(
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 6,
                                                              vertical: 2,
                                                            ),
                                                        decoration: BoxDecoration(
                                                          color: AppColors
                                                              .amberWarning
                                                              .withValues(
                                                                alpha: 0.16,
                                                              ),
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                6,
                                                              ),
                                                        ),
                                                        child: const Text(
                                                          'Pending Sheet',
                                                          style: TextStyle(
                                                            fontSize: 9.5,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                            color: AppColors
                                                                .amberWarning,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ),
                                              Text(
                                                dateStr.length >= 10
                                                    ? dateStr.substring(0, 10)
                                                    : dateStr,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: isDark
                                                      ? AppColors.darkTextSub
                                                      : AppColors.lightTextSub,
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),

                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              Text(
                                                'Total: LKR ${total.toStringAsFixed(2)}',
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                ),
                                              ),
                                              Text(
                                                'Paid: LKR ${paid.toStringAsFixed(2)}',
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  color:
                                                      AppColors.emeraldSuccess,
                                                ),
                                              ),
                                              Text(
                                                'Due: LKR ${due.toStringAsFixed(2)}',
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.bold,
                                                  color: AppColors.roseDanger,
                                                ),
                                              ),
                                            ],
                                          ),
                                          if (pendingCollected > 0.009) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              'Includes LKR ${pendingCollected.toStringAsFixed(2)} collected (awaiting settlement approval)',
                                              style: const TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.emeraldSuccess,
                                              ),
                                            ),
                                          ],
                                          if (paymentDueDate != null &&
                                              paymentDueDate.isNotEmpty) ...[
                                            const SizedBox(height: 6),
                                            Row(
                                              children: [
                                                Icon(
                                                  Icons.event,
                                                  size: 13,
                                                  color: _isOverdue(
                                                    paymentDueDate,
                                                  )
                                                      ? AppColors.roseDanger
                                                      : AppColors.amberWarning,
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  'Payment Due Date: ${paymentDueDate.length >= 10 ? paymentDueDate.substring(0, 10) : paymentDueDate}'
                                                  '${_isOverdue(paymentDueDate) ? ' (Overdue)' : ''}',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                    color: _isOverdue(
                                                      paymentDueDate,
                                                    )
                                                        ? AppColors.roseDanger
                                                        : AppColors
                                                              .amberWarning,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],

                                          if (items.isNotEmpty) ...[
                                            const Divider(height: 12),
                                            Text(
                                              'Items (${items.length}):',
                                              style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Column(
                                              children: items.map((i) {
                                                final itemObj = i['item'] ?? {};
                                                final name =
                                                    itemObj['name'] ??
                                                    itemObj['item_name'] ??
                                                    'Item #${i['item_id']}';
                                                final int qty =
                                                    (i['quantity'] is num)
                                                    ? (i['quantity'] as num)
                                                          .toInt()
                                                    : (int.tryParse(
                                                            i['quantity']
                                                                    ?.toString() ??
                                                                '1',
                                                          ) ??
                                                          1);
                                                final double price =
                                                    _parseDouble(
                                                      i['unit_price'],
                                                    );
                                                return Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        vertical: 2.0,
                                                      ),
                                                  child: Row(
                                                    mainAxisAlignment:
                                                        MainAxisAlignment
                                                            .spaceBetween,
                                                    children: [
                                                      Expanded(
                                                        child: Text(
                                                          '- $name (x$qty)',
                                                          style:
                                                              const TextStyle(
                                                                fontSize: 11,
                                                              ),
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                        ),
                                                      ),
                                                      const SizedBox(width: 8),
                                                      Text(
                                                        'LKR ${(qty * price).toStringAsFixed(2)}',
                                                        style: const TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.w500,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                );
                                              }).toList(),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),

                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 46,
                              child: ElevatedButton.icon(
                                onPressed: () => _sendWhatsAppReminder(
                                  shop,
                                  creditSales: snapshot.data ?? const [],
                                ),
                                icon: const Icon(
                                  Icons.chat,
                                  size: 18,
                                  color: Colors.white,
                                ),
                                label: const Text(
                                  'WhatsApp Reminder',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF25D366),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: SizedBox(
                              height: 46,
                              child: ElevatedButton.icon(
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _collectCashDialog(shop);
                                },
                                icon: const Icon(
                                  Icons.payments_outlined,
                                  size: 18,
                                  color: Colors.white,
                                ),
                                label: const Text(
                                  'Settle Credit',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.purpleAccent,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _collectCashDialog(ShopModel shop) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final result = await showModalBottomSheet<_CollectCashResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.darkCard : AppColors.lightCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _SettleCreditSheet(shop: shop),
    );

    if (!mounted || result == null) return;

    final methodLabel = result.paymentType == 'ONLINE'
        ? 'Bank Transfer'
        : (result.paymentType == 'CHEQUE' ? 'Cheque' : 'Cash');

    if (result.queuedOffline) {
      AppSnackBar.showWarning(
        context,
        title: 'No Signal — Saved Offline',
        message:
            'Recorded $methodLabel settlement of LKR ${result.amount.toStringAsFixed(2)} for ${shop.shopName}. Saved locally and will sync automatically when signal returns.',
        duration: const Duration(seconds: 4),
      );
    } else if (result.success) {
      AppSnackBar.showSuccess(
        context,
        title: 'Credit Settled ($methodLabel)',
        message:
            'Recorded LKR ${result.amount.toStringAsFixed(2)} via $methodLabel from ${shop.shopName}.',
      );
    } else if (result.errorMessage != null) {
      AppSnackBar.showError(
        context,
        title: 'Settlement Failed',
        message: result.errorMessage!,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      body: SafeArea(
        child: Consumer<ShopProvider>(
          builder: (context, shopProvider, _) {
            final allCreditShops = shopProvider.creditShops;
            final query = _searchQuery.trim().toLowerCase();
            final creditShops = query.isEmpty
                ? allCreditShops
                : allCreditShops.where((shop) {
                    return shop.shopName.toLowerCase().contains(query) ||
                        shop.shopCode.toLowerCase().contains(query) ||
                        shop.ownerName.toLowerCase().contains(query) ||
                        shop.phone.toLowerCase().contains(query);
                  }).toList();
            final double totalOutstanding = allCreditShops.fold(
              0.0,
              (sum, shop) => sum + shop.currentCreditBalance,
            );
            final int pendingSheetCount = allCreditShops
                .where((s) => s.hasPendingSettlementCredit)
                .length;

            return RefreshIndicator(
              onRefresh: () => shopProvider.getCreditShops(),
              color: AppColors.purpleAccent,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Total Shop Credit Outstanding Header Card
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: isDark ? AppColors.darkCard : AppColors.lightCard,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: AppColors.purpleAccent.withValues(alpha: 0.5),
                          width: 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.purpleAccent.withValues(
                              alpha: 0.15,
                            ),
                            blurRadius: 16,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'TOTAL SHOP CREDIT OUTSTANDING',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: isDark
                                            ? AppColors.darkTextSub
                                            : AppColors.lightTextSub,
                                        letterSpacing: 0.8,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'LKR ${totalOutstanding.toStringAsFixed(2)}',
                                      style: const TextStyle(
                                        fontSize: 25,
                                        fontWeight: FontWeight.w900,
                                        color: AppColors.purpleAccent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.refresh,
                                  color: AppColors.purpleAccent,
                                ),
                                onPressed: () => shopProvider.getCreditShops(),
                                tooltip: 'Refresh Credit Balance',
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.purpleAccent.withValues(
                                    alpha: 0.14,
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '${allCreditShops.length} ${allCreditShops.length == 1 ? 'Credit Shop' : 'Credit Shops'}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.purpleAccent,
                                  ),
                                ),
                              ),
                              if (pendingSheetCount > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.amberWarning.withValues(
                                      alpha: 0.15,
                                    ),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    '$pendingSheetCount Pending Sheet Approval',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.amberWarning,
                                    ),
                                  ),
                                ),
                              InkWell(
                                onTap: () =>
                                    showMyCreditLimitRequestsSheet(context),
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.cyanAccent.withValues(
                                      alpha: 0.14,
                                    ),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.verified_user_outlined,
                                        size: 13,
                                        color: AppColors.cyanAccent,
                                      ),
                                      SizedBox(width: 4),
                                      Text(
                                        'Limit Requests',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.cyanAccent,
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
                    ),
                    const SizedBox(height: 14),

                    if (allCreditShops.isNotEmpty) ...[
                      TextField(
                        controller: _searchController,
                        onChanged: (val) => setState(() => _searchQuery = val),
                        decoration: InputDecoration(
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          hintText:
                              'Search credit shops by name, code, owner...',
                          hintStyle: const TextStyle(fontSize: 12),
                          prefixIcon: const Icon(
                            Icons.search,
                            color: AppColors.darkTextSub,
                            size: 20,
                          ),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close, size: 18),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                )
                              : null,
                          border: const OutlineInputBorder(
                            borderRadius: BorderRadius.all(Radius.circular(12)),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // Credit Shops List
                    if (shopProvider.isLoading && allCreditShops.isEmpty)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 40),
                          child: LoadingAnimationWidget.hexagonDots(
                            color: AppColors.purpleAccent,
                            size: 38,
                          ),
                        ),
                      )
                    else if (allCreditShops.isEmpty)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 32),
                          child: Column(
                            children: [
                              const Icon(
                                Icons.check_circle_outline,
                                size: 56,
                                color: AppColors.emeraldSuccess,
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'No Outstanding Credit Balances!',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'All retail outlets on your route have zero credit due.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: isDark
                                      ? AppColors.darkTextSub
                                      : AppColors.lightTextSub,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else if (creditShops.isEmpty)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 32),
                          child: Text(
                            'No credit shops match "$_searchQuery".',
                            style: TextStyle(
                              color: isDark
                                  ? AppColors.darkTextSub
                                  : AppColors.lightTextSub,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      )
                    else
                      ListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: creditShops.length,
                        itemBuilder: (context, index) {
                          final shop = creditShops[index];
                          final due = shop.currentCreditBalance;
                          final dueDateText = _formatDateOnly(shop.nextDueDate);
                          final overdue = _isOverdue(shop.nextDueDate);

                          return Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.darkCard
                                  : AppColors.lightCard,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: overdue
                                    ? AppColors.roseDanger.withValues(
                                        alpha: 0.55,
                                      )
                                    : (isDark
                                          ? AppColors.darkBorder
                                          : AppColors.lightBorder),
                              ),
                            ),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => _showShopCreditDetailsSheet(shop),
                              child: Padding(
                                padding: const EdgeInsets.all(16.0),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  shop.shopName,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.bold,
                                                    color: isDark
                                                        ? AppColors.darkTextMain
                                                        : AppColors
                                                              .lightTextMain,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              const Icon(
                                                Icons.info_outline,
                                                size: 14,
                                                color: AppColors.purpleAccent,
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (shop.hasPendingSettlementCredit)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AppColors.amberWarning
                                                  .withValues(alpha: 0.16),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: const Text(
                                              'Pending Sheet',
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.bold,
                                                color: AppColors.amberWarning,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Code: ${shop.shopCode} | ${shop.address.isNotEmpty ? shop.address : "No Address"}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: isDark
                                            ? AppColors.darkTextSub
                                            : AppColors.lightTextSub,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 10,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          'Due Outstanding: LKR ${due.toStringAsFixed(2)}',
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold,
                                            color: AppColors.roseDanger,
                                          ),
                                        ),
                                        if (dueDateText.isNotEmpty)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: (overdue
                                                      ? AppColors.roseDanger
                                                      : AppColors.amberWarning)
                                                  .withValues(alpha: 0.14),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              overdue
                                                  ? 'Overdue: $dueDateText'
                                                  : 'Due: $dueDateText',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.bold,
                                                color: overdue
                                                    ? AppColors.roseDanger
                                                    : AppColors.amberWarning,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    if (shop.hasPendingSettlementCredit) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        shop.pendingCreditCollected > 0.009
                                            ? 'Pending sheet: +LKR ${shop.pendingCreditIssued.toStringAsFixed(2)} issued, -LKR ${shop.pendingCreditCollected.toStringAsFixed(2)} collected'
                                            : 'Includes LKR ${shop.pendingCreditIssued.toStringAsFixed(2)} awaiting settlement approval',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          color: isDark
                                              ? AppColors.darkTextSub
                                              : AppColors.lightTextSub,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 12),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: ElevatedButton.icon(
                                            onPressed:
                                                _sendingReminderShopId ==
                                                    shop.id
                                                ? null
                                                : () => _sendWhatsAppReminder(
                                                    shop,
                                                  ),
                                            icon:
                                                _sendingReminderShopId ==
                                                    shop.id
                                                ? const SizedBox(
                                                    width: 14,
                                                    height: 14,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                          color: Colors.white,
                                                        ),
                                                  )
                                                : const Icon(
                                                    Icons.chat,
                                                    size: 15,
                                                    color: Colors.white,
                                                  ),
                                            label: Text(
                                              _sendingReminderShopId == shop.id
                                                  ? 'Preparing...'
                                                  : 'Remind',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(
                                                0xFF25D366,
                                              ),
                                              foregroundColor: Colors.white,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                    vertical: 10,
                                                  ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: ElevatedButton.icon(
                                            onPressed: () =>
                                                _collectCashDialog(shop),
                                            icon: const Icon(
                                              Icons.payments_outlined,
                                              size: 15,
                                              color: Colors.white,
                                            ),
                                            label: const Text(
                                              'Settle Credit',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  AppColors.purpleAccent,
                                              foregroundColor: Colors.white,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                    vertical: 10,
                                                  ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    const SizedBox(height: 80),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _CollectCashResult {
  final bool success;
  final bool queuedOffline;
  final double amount;
  final String paymentType;
  final String? errorMessage;

  const _CollectCashResult({
    required this.success,
    required this.amount,
    required this.paymentType,
    this.queuedOffline = false,
    this.errorMessage,
  });
}

class _SettleCreditSheet extends StatefulWidget {
  final ShopModel shop;

  const _SettleCreditSheet({required this.shop});

  @override
  State<_SettleCreditSheet> createState() => _SettleCreditSheetState();
}

class _SettleCreditSheetState extends State<_SettleCreditSheet> {
  late final TextEditingController _amountController;
  final TextEditingController _referenceController = TextEditingController();
  final ImagePicker _imagePicker = ImagePicker();

  String _paymentType = 'CASH'; // CASH, ONLINE, CHEQUE
  int? _selectedBankAccountId;
  File? _selectedSlipFile;
  String? _uploadedSlipPath;
  bool _isUploadingSlip = false;
  bool _submitting = false;

  String? _amountError;
  String? _methodError;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(
      text: widget.shop.currentCreditBalance.toStringAsFixed(2),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadBankAccounts());
  }

  Future<void> _loadBankAccounts() async {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    final bankProvider = context.read<BankAccountProvider>();
    final branchId = auth.user?.repProfile?.branchId;
    if (bankProvider.listBankAccounts.isEmpty ||
        bankProvider.loadedBranchId != branchId) {
      await bankProvider.getBankAccounts(branchId: branchId);
    }
    if (!mounted) return;
    if (_selectedBankAccountId == null &&
        bankProvider.listBankAccounts.isNotEmpty) {
      final preferred =
          bankProvider.selectedBankAccount ??
          bankProvider.listBankAccounts.first;
      setState(() {
        _selectedBankAccountId = preferred.id;
      });
    }
  }

  Future<void> _pickSlipImage(ImageSource source) async {
    try {
      final picked = await _imagePicker.pickImage(
        source: source,
        imageQuality: 70,
        maxWidth: 1200,
      );
      if (picked == null || !mounted) return;

      setState(() {
        _selectedSlipFile = File(picked.path);
        _uploadedSlipPath = null;
        _isUploadingSlip = true;
        _methodError = null;
      });

      try {
        final uploaded = await context.read<SalesProvider>().uploadBankSlip(
          picked.path,
        );
        if (!mounted) return;
        setState(() {
          _uploadedSlipPath = uploaded;
          _isUploadingSlip = false;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _isUploadingSlip = false;
        });
        if (!OfflineSyncService.isNetworkError(e)) {
          setState(() {
            _methodError =
                'Could not upload slip right now. You can retry or continue with local photo.';
          });
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isUploadingSlip = false;
          _methodError = 'Unable to pick image from device.';
        });
      }
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _referenceController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || _isUploadingSlip) return;
    final amount = double.tryParse(_amountController.text.trim()) ?? 0.0;
    if (amount <= 0) {
      setState(() {
        _amountError = 'Please enter a valid positive amount.';
        _methodError = null;
      });
      return;
    }
    if (amount > widget.shop.currentCreditBalance + 0.009) {
      setState(() {
        _amountError =
            'Amount cannot exceed outstanding LKR ${widget.shop.currentCreditBalance.toStringAsFixed(2)}.';
        _methodError = null;
      });
      return;
    }

    final bankProvider = context.read<BankAccountProvider>();
    final trimmedRef = _referenceController.text.trim();

    if (_paymentType == 'ONLINE') {
      final validBank = bankProvider.listBankAccounts.any(
        (b) => b.id == _selectedBankAccountId,
      );
      if (_selectedBankAccountId == null || !validBank) {
        setState(() {
          _amountError = null;
          _methodError =
              'Please select a valid branch bank account for this bank transfer.';
        });
        return;
      }
    } else if (_paymentType == 'CHEQUE') {
      if (trimmedRef.isEmpty) {
        setState(() {
          _amountError = null;
          _methodError = 'Please enter the cheque number / reference.';
        });
        return;
      }
    }

    setState(() {
      _amountError = null;
      _methodError = null;
      _submitting = true;
    });

    final shopProvider = context.read<ShopProvider>();
    final success = await shopProvider.settleCredit(
      shopId: widget.shop.id,
      amount: amount,
      shopName: widget.shop.shopName,
      paymentType: _paymentType,
      bankAccountId: _paymentType == 'ONLINE' ? _selectedBankAccountId : null,
      referenceNumber: _paymentType == 'CASH' ? null : trimmedRef,
      bankSlip: _paymentType == 'CASH' ? null : _uploadedSlipPath,
      bankSlipFilePath: _paymentType == 'CASH' ? null : _selectedSlipFile?.path,
    );

    if (!mounted) return;
    Navigator.pop(
      context,
      _CollectCashResult(
        success: success,
        queuedOffline: success && shopProvider.lastOperationQueuedOffline,
        amount: amount,
        paymentType: _paymentType,
        errorMessage: success
            ? null
            : (shopProvider.lastCreditError ??
                  'Failed to record credit settlement.'),
      ),
    );
  }

  Widget _buildMethodTile({
    required bool isDark,
    required String type,
    required String label,
    required IconData icon,
    required Color activeColor,
  }) {
    final selected = _paymentType == type;
    return Expanded(
      child: InkWell(
        onTap: _submitting
            ? null
            : () {
                setState(() {
                  _paymentType = type;
                  _methodError = null;
                });
                if (type == 'ONLINE') {
                  _loadBankAccounts();
                }
              },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            color: selected
                ? activeColor.withValues(alpha: 0.16)
                : (isDark ? AppColors.darkInput : AppColors.lightInput),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? activeColor
                  : (isDark ? AppColors.darkBorder : AppColors.lightBorder),
              width: selected ? 1.6 : 1.0,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 20,
                color: selected
                    ? activeColor
                    : (isDark ? AppColors.darkTextSub : AppColors.lightTextSub),
              ),
              const SizedBox(height: 5),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w600,
                  color: selected
                      ? activeColor
                      : (isDark
                            ? AppColors.darkTextMain
                            : AppColors.lightTextMain),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bankProvider = context.watch<BankAccountProvider>();
    final accounts = bankProvider.listBankAccounts;
    final selectedAccount = accounts
        .where((b) => b.id == _selectedBankAccountId)
        .firstOrNull;
    final confirmLabel = _paymentType == 'ONLINE'
        ? 'Confirm Bank Transfer'
        : (_paymentType == 'CHEQUE'
              ? 'Confirm Cheque Settlement'
              : 'Confirm Cash Settlement');
    final confirmColor = _paymentType == 'ONLINE'
        ? AppColors.cyanAccent
        : (_paymentType == 'CHEQUE'
              ? AppColors.amberWarning
              : AppColors.purpleAccent);

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.darkBorder
                        : AppColors.lightBorder,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Header
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Settle Credit - ${widget.shop.shopName}',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Code: ${widget.shop.shopCode}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primaryOrange,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: _submitting ? null : () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Outstanding banner
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.roseDanger.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.roseDanger.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Outstanding Credit:',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'LKR ${widget.shop.currentCreditBalance.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: AppColors.roseDanger,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Payment Method Selector
              Text(
                'SELECT PAYMENT METHOD',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                  color: isDark
                      ? AppColors.darkTextSub
                      : AppColors.lightTextSub,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _buildMethodTile(
                    isDark: isDark,
                    type: 'CASH',
                    label: 'Cash',
                    icon: Icons.payments_outlined,
                    activeColor: AppColors.emeraldSuccess,
                  ),
                  const SizedBox(width: 8),
                  _buildMethodTile(
                    isDark: isDark,
                    type: 'ONLINE',
                    label: 'Bank Transfer',
                    icon: Icons.account_balance_outlined,
                    activeColor: AppColors.cyanAccent,
                  ),
                  const SizedBox(width: 8),
                  _buildMethodTile(
                    isDark: isDark,
                    type: 'CHEQUE',
                    label: 'Cheque',
                    icon: Icons.receipt_long_outlined,
                    activeColor: AppColors.amberWarning,
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Amount Input
              TextField(
                controller: _amountController,
                enabled: !_submitting,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) {
                  if (_amountError != null) {
                    setState(() => _amountError = null);
                  }
                },
                decoration: InputDecoration(
                  labelText: 'Settlement Amount (LKR)',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  isDense: true,
                  errorText: _amountError,
                  suffixIcon: TextButton(
                    onPressed: _submitting
                        ? null
                        : () {
                            _amountController.text = widget
                                .shop
                                .currentCreditBalance
                                .toStringAsFixed(2);
                            setState(() => _amountError = null);
                          },
                    child: const Text(
                      'FULL',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Method-Specific Details
              if (_paymentType == 'CASH')
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.emeraldSuccess.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppColors.emeraldSuccess.withValues(alpha: 0.3),
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: 16,
                        color: AppColors.emeraldSuccess,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Cash collected will be added to your Cash in Hand on today\'s Daily Settlement Sheet.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppColors.emeraldSuccess,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              if (_paymentType == 'ONLINE') ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.darkInput : AppColors.lightInput,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.cyanAccent.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Select Branch Bank Account',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: AppColors.cyanAccent,
                            ),
                          ),
                          if (bankProvider.isLoading)
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          else
                            InkWell(
                              onTap: () {
                                final branchId = context
                                    .read<AuthProvider>()
                                    .user
                                    ?.repProfile
                                    ?.branchId;
                                bankProvider.getBankAccounts(
                                  branchId: branchId,
                                );
                              },
                              child: const Icon(
                                Icons.refresh,
                                size: 16,
                                color: AppColors.cyanAccent,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (accounts.isEmpty && !bankProvider.isLoading)
                        const Text(
                          'No active branch bank accounts available. Please contact admin.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppColors.roseDanger,
                          ),
                        )
                      else
                        DropdownButtonFormField<int>(
                          initialValue: selectedAccount?.id,
                          isExpanded: true,
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          hint: const Text(
                            'Choose bank account',
                            style: TextStyle(fontSize: 12),
                          ),
                          items: accounts.map((acc) {
                            return DropdownMenuItem<int>(
                              value: acc.id,
                              child: Text(
                                '${acc.bankName} - ${acc.accountNumber}',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12),
                              ),
                            );
                          }).toList(),
                          onChanged: _submitting
                              ? null
                              : (val) {
                                  setState(() {
                                    _selectedBankAccountId = val;
                                    _methodError = null;
                                  });
                                },
                        ),
                      if (selectedAccount != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppColors.darkCard
                                : AppColors.lightCard,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isDark
                                  ? AppColors.darkBorder
                                  : AppColors.lightBorder,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Account Name: ${selectedAccount.accountName}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Branch: ${selectedAccount.branchName}',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: isDark
                                            ? AppColors.darkTextSub
                                            : AppColors.lightTextSub,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'A/C: ${selectedAccount.accountNumber}',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.primaryOrange,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      TextField(
                        controller: _referenceController,
                        enabled: !_submitting,
                        style: const TextStyle(fontSize: 12),
                        decoration: InputDecoration(
                          labelText: 'Bank Transfer Ref / Slip Number',
                          hintText: 'e.g. TXN-998841',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildSlipPickerSection(
                        isDark: isDark,
                        title: 'Bank Transfer Slip (Optional)',
                      ),
                    ],
                  ),
                ),
              ],

              if (_paymentType == 'CHEQUE') ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.darkInput : AppColors.lightInput,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.amberWarning.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Cheque Payment Details',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: AppColors.amberWarning,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _referenceController,
                        enabled: !_submitting,
                        style: const TextStyle(fontSize: 12),
                        onChanged: (_) {
                          if (_methodError != null) {
                            setState(() => _methodError = null);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: 'Cheque Number / Reference *',
                          hintText: 'e.g. CHQ-448210',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildSlipPickerSection(
                        isDark: isDark,
                        title: 'Cheque Photo (Optional)',
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Cheque will be recorded under today\'s Cheque Collections (not Cash in Hand).',
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark
                              ? AppColors.darkTextSub
                              : AppColors.lightTextSub,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              if (_methodError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _methodError!,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.roseDanger,
                  ),
                ),
              ],

              const SizedBox(height: 16),

              // Action Buttons
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _submitting
                          ? null
                          : () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: confirmColor,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: (_submitting || _isUploadingSlip)
                          ? null
                          : _submit,
                      child: _submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              confirmLabel,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSlipPickerSection({
    required bool isDark,
    required String title,
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isDark
            ? AppColors.darkCard.withValues(alpha: 0.65)
            : AppColors.lightCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: isDark ? AppColors.darkTextSub : AppColors.lightTextSub,
            ),
          ),
          const SizedBox(height: 8),
          if (_selectedSlipFile != null)
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.file(
                    _selectedSlipFile!,
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isUploadingSlip
                            ? 'Uploading photo...'
                            : (_uploadedSlipPath != null
                                  ? 'Photo uploaded'
                                  : 'Photo attached (will upload on submit)'),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: _uploadedSlipPath != null
                              ? AppColors.emeraldSuccess
                              : AppColors.amberWarning,
                        ),
                      ),
                      const SizedBox(height: 4),
                      InkWell(
                        onTap: (_submitting || _isUploadingSlip)
                            ? null
                            : () {
                                setState(() {
                                  _selectedSlipFile = null;
                                  _uploadedSlipPath = null;
                                });
                              },
                        child: const Text(
                          'Remove photo',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: AppColors.roseDanger,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_isUploadingSlip)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _submitting
                        ? null
                        : () => _pickSlipImage(ImageSource.camera),
                    icon: const Icon(
                      Icons.camera_alt,
                      size: 14,
                      color: AppColors.primaryOrange,
                    ),
                    label: const Text(
                      'Take Photo',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.primaryOrange,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppColors.primaryOrange),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _submitting
                        ? null
                        : () => _pickSlipImage(ImageSource.gallery),
                    icon: Icon(
                      Icons.photo_library,
                      size: 14,
                      color: isDark
                          ? AppColors.darkTextMain
                          : AppColors.lightTextMain,
                    ),
                    label: Text(
                      'Upload Slip',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark
                            ? AppColors.darkTextMain
                            : AppColors.lightTextMain,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(
                        color: isDark
                            ? AppColors.darkBorder
                            : AppColors.lightBorder,
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
