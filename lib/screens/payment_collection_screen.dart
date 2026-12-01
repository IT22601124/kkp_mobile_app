import 'package:flutter/material.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/shop_model.dart';
import '../provider/auth_provider.dart';
import '../provider/shop_provider.dart';
import '../provider/sales_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/app_snack_bar.dart';

class PaymentCollectionScreen extends StatefulWidget {
  const PaymentCollectionScreen({super.key});

  @override
  State<PaymentCollectionScreen> createState() => _PaymentCollectionScreenState();
}

class _PaymentCollectionScreenState extends State<PaymentCollectionScreen> {
  int? _sendingReminderShopId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ShopProvider>().getCreditShops();
    });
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

    final earliestDueDate = dueDates.isNotEmpty ? dueDates.first : null;

    final invoiceLines = <String>[];
    for (final s in sales) {
      final dueAmt = _parseDouble(s['due_amount']);
      if (dueAmt <= 0) continue;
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

    if (earliestDueDate != null) {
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

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.darkCard : AppColors.lightCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.7,
          minChildSize: 0.4,
          maxChildSize: 0.95,
          expand: false,
          builder: (context, scrollController) {
            return FutureBuilder<List<Map<String, dynamic>>>(
              future: context.read<SalesProvider>().getShopCreditSales(shop.id),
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
                                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Owner: ${shop.ownerName.isNotEmpty ? shop.ownerName : "N/A"} | Phone: ${shop.phone.isNotEmpty ? shop.phone : "N/A"}',
                                  style: TextStyle(fontSize: 11, color: isDark ? AppColors.darkTextSub : AppColors.lightTextSub),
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
                          color: AppColors.roseDanger.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.roseDanger.withOpacity(0.3)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Current Credit Balance:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            Text(
                              'LKR ${shop.currentCreditBalance.toStringAsFixed(2)}',
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: AppColors.roseDanger),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      const Text('Credit Sales History:', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.primaryOrange)),
                      const SizedBox(height: 8),

                      // Sales list
                      Expanded(
                        child: snapshot.connectionState == ConnectionState.waiting
                            ?  Center(child:
                        LoadingAnimationWidget.hexagonDots(
                          color: AppColors.primaryOrange,
                          size: 38,
                        ),
                        )
                            : snapshot.hasError
                                ? Center(child: Text('Error: ${snapshot.error}', style: const TextStyle(color: AppColors.roseDanger)))
                                : (snapshot.data == null || snapshot.data!.isEmpty)
                                    ? const Center(
                                        child: Text('No active credit sales records found.', style: TextStyle(color: AppColors.darkTextSub)),
                                      )
                                    : ListView.builder(
                                        controller: scrollController,
                                        itemCount: snapshot.data!.length,
                                        itemBuilder: (context, index) {
                                          final sale = snapshot.data![index];
                                          final double total = _parseDouble(sale['total_amount']);
                                          final double paid = _parseDouble(sale['paid_amount']);
                                          final double due = _parseDouble(sale['due_amount']);
                                          final items = (sale['sales_items'] ?? sale['items'] ?? []) as List;
                                          final String saleCode = sale['sale_code'] ?? 'SALE-${sale['id']}';
                                          final String dateStr = sale['sale_date'] ?? '';
                                          final String? paymentDueDate = sale['payment_due_date']?.toString();

                                          return Card(
                                            margin: const EdgeInsets.only(bottom: 10),
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(12),
                                              side: BorderSide(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
                                            ),
                                            color: isDark ? AppColors.darkCard : AppColors.lightCard,
                                            child: Padding(
                                              padding: const EdgeInsets.all(12.0),
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                    children: [
                                                      Text(
                                                        saleCode,
                                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primaryOrange),
                                                      ),
                                                      Text(
                                                        dateStr.length >= 10 ? dateStr.substring(0, 10) : dateStr,
                                                        style: TextStyle(fontSize: 11, color: isDark ? AppColors.darkTextSub : AppColors.lightTextSub),
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 6),

                                                  Row(
                                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                    children: [
                                                      Text('Total: LKR ${total.toStringAsFixed(2)}', style: const TextStyle(fontSize: 12)),
                                                      Text('Paid: LKR ${paid.toStringAsFixed(2)}', style: const TextStyle(fontSize: 12, color: AppColors.emeraldSuccess)),
                                                      Text(
                                                        'Due: LKR ${due.toStringAsFixed(2)}',
                                                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.roseDanger),
                                                      ),
                                                    ],
                                                  ),
                                                  if (paymentDueDate != null && paymentDueDate.isNotEmpty) ...[
                                                    const SizedBox(height: 6),
                                                    Row(
                                                      children: [
                                                        const Icon(Icons.event, size: 13, color: AppColors.amberWarning),
                                                        const SizedBox(width: 4),
                                                        Text(
                                                          'Payment Due Date: ${paymentDueDate.length >= 10 ? paymentDueDate.substring(0, 10) : paymentDueDate}',
                                                          style: const TextStyle(
                                                            fontSize: 11,
                                                            fontWeight: FontWeight.bold,
                                                            color: AppColors.amberWarning,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ],

                                                  if (items.isNotEmpty) ...[
                                                    const Divider(height: 12),
                                                    Text('Items (${items.length}):', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                                    const SizedBox(height: 4),
                                                    Column(
                                                      children: items.map((i) {
                                                        final itemObj = i['item'] ?? {};
                                                        final name = itemObj['name'] ?? itemObj['item_name'] ?? 'Item #${i['item_id']}';
                                                        final int qty = (i['quantity'] is num) ? (i['quantity'] as num).toInt() : (int.tryParse(i['quantity']?.toString() ?? '1') ?? 1);
                                                        final double price = _parseDouble(i['unit_price']);
                                                        return Padding(
                                                          padding: const EdgeInsets.symmetric(vertical: 2.0),
                                                          child: Row(
                                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                            children: [
                                                              Text('- $name (x$qty)', style: const TextStyle(fontSize: 11)),
                                                              Text('LKR ${(qty * price).toStringAsFixed(2)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500)),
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
                                icon: const Icon(Icons.chat, size: 18, color: Colors.white),
                                label: const Text(
                                  'WhatsApp Reminder',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF25D366),
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
                                icon: const Icon(Icons.payments_outlined, size: 18, color: Colors.white),
                                label: const Text(
                                  'Collect Cash',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.purpleAccent,
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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

  void _collectCashDialog(ShopModel shop) {
    final amountController = TextEditingController(text: shop.currentCreditBalance.toStringAsFixed(2));

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Settle Credit - ${shop.shopName}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Shop Code: ${shop.shopCode}', style: const TextStyle(fontSize: 12, color: AppColors.primaryOrange)),
            const SizedBox(height: 6),
            Text('Current Credit Outstanding: LKR ${shop.currentCreditBalance.toStringAsFixed(2)}',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.roseDanger)),
            const SizedBox(height: 14),
            TextField(
              controller: amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Collected Amount (LKR)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('CANCEL'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.purpleAccent),
            onPressed: () async {
              final double amount = double.tryParse(amountController.text) ?? 0.0;
              if (amount <= 0) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Please enter a valid amount'), backgroundColor: AppColors.roseDanger),
                );
                return;
              }

              Navigator.pop(ctx);
              final shopProvider = context.read<ShopProvider>();
              final success = await shopProvider.settleCredit(
                shopId: shop.id,
                amount: amount,
                shopName: shop.shopName,
              );

              if (mounted) {
                if (success && shopProvider.lastOperationQueuedOffline) {
                  AppSnackBar.showWarning(
                    context,
                    title: 'No Signal — Saved Offline',
                    message:
                        'Collected LKR ${amount.toStringAsFixed(2)} from ${shop.shopName}. Saved locally and will sync automatically when signal returns.',
                    duration: const Duration(seconds: 4),
                  );
                } else if (success) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Successfully collected LKR ${amount.toStringAsFixed(2)} from ${shop.shopName}!'),
                      backgroundColor: AppColors.emeraldSuccess,
                    ),
                  );
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Failed to record credit settlement'),
                      backgroundColor: AppColors.roseDanger,
                    ),
                  );
                }
              }
            },
            child: const Text('CONFIRM SETTLEMENT', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      body: SafeArea(
        child: Consumer<ShopProvider>(
          builder: (context, shopProvider, _) {
            final creditShops = shopProvider.creditShops;
            final double totalOutstanding = creditShops.fold(0.0, (sum, shop) => sum + shop.currentCreditBalance);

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
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: isDark ? AppColors.darkCard : AppColors.lightCard,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppColors.purpleAccent.withOpacity(0.5), width: 1.5),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.purpleAccent.withOpacity(0.15),
                            blurRadius: 16,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'TOTAL SHOP CREDIT OUTSTANDING',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: isDark ? AppColors.darkTextSub : AppColors.lightTextSub,
                                  letterSpacing: 1.0,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'LKR ${totalOutstanding.toStringAsFixed(2)}',
                                style: const TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.purpleAccent,
                                ),
                              ),
                            ],
                          ),
                          IconButton(
                            icon: const Icon(Icons.refresh, color: AppColors.purpleAccent),
                            onPressed: () => shopProvider.getCreditShops(),
                            tooltip: 'Refresh Credit Balance',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Credit Shops List
                    if (shopProvider.isLoading && creditShops.isEmpty)
                       Center(
                        child: LoadingAnimationWidget.hexagonDots(
                          color: AppColors.purpleAccent,
                          size: 38,
                        ),
                      )
                    else if (creditShops.isEmpty)
                      Center(
                        child: Column(
                          children: [
                            const Icon(Icons.check_circle_outline, size: 56, color: AppColors.emeraldSuccess),
                            const SizedBox(height: 12),
                            const Text('No Outstanding Credit Balances!',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 4),
                            Text('All retail outlets have zero credit due balance.',
                                style: TextStyle(color: isDark ? AppColors.darkTextSub : AppColors.lightTextSub, fontSize: 12)),
                          ],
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

                          return Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: isDark ? AppColors.darkCard : AppColors.lightCard,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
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
                                        Flexible(
                                          child: Text(
                                            shop.shopName,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.bold,
                                              color: isDark ? AppColors.darkTextMain : AppColors.lightTextMain,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        const Icon(Icons.info_outline, size: 14, color: AppColors.purpleAccent),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Code: ${shop.shopCode} | ${shop.address.isNotEmpty ? shop.address : "No Address"}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: isDark ? AppColors.darkTextSub : AppColors.lightTextSub,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'Due Outstanding: LKR ${due.toStringAsFixed(2)}',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.roseDanger,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: ElevatedButton.icon(
                                            onPressed: _sendingReminderShopId == shop.id
                                                ? null
                                                : () => _sendWhatsAppReminder(shop),
                                            icon: _sendingReminderShopId == shop.id
                                                ? const SizedBox(
                                                    width: 14,
                                                    height: 14,
                                                    child: CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: Colors.white,
                                                    ),
                                                  )
                                                : const Icon(Icons.chat, size: 15, color: Colors.white),
                                            label: Text(
                                              _sendingReminderShopId == shop.id ? 'Preparing...' : 'Remind',
                                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                            ),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(0xFF25D366),
                                              foregroundColor: Colors.white,
                                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                              shape: RoundedRectangleBorder(
                                                borderRadius: BorderRadius.circular(12),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: ElevatedButton.icon(
                                            onPressed: () => _collectCashDialog(shop),
                                            icon: const Icon(Icons.payments_outlined, size: 15, color: Colors.white),
                                            label: const Text(
                                              'Collect Cash',
                                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                            ),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: AppColors.purpleAccent,
                                              foregroundColor: Colors.white,
                                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                              shape: RoundedRectangleBorder(
                                                borderRadius: BorderRadius.circular(12),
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
