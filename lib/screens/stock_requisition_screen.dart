import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../provider/auth_provider.dart';
import '../provider/item_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/other_screen header.dart';
import '../widgets/request_stock_screen.dart';

class StockRequisitionScreen extends StatefulWidget {
  const StockRequisitionScreen({super.key});

  @override
  State<StockRequisitionScreen> createState() => _StockRequisitionScreenState();
}

class _StockRequisitionScreenState extends State<StockRequisitionScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadStockData();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadStockData() async {
    final user = context.read<AuthProvider>().user;
    final repId = user?.id ?? 7;
    final itemProvider = context.read<ItemProvider>();
    await Future.wait([
      itemProvider.getRepStocks(repId),
      itemProvider.getStockRequests(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(60),
        child: OtherScreenHeader(
          title: 'Stock & Requisitions',
          isDarkMode: isDark,
          isKeepTheme: false,
          onToggleTheme: () {  },
        ),
      ),
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      body: SafeArea(
        child: NestedScrollView(
          headerSliverBuilder: (context, innerBoxIsScrolled) => [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Banner Card
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: isDark ? AppColors.darkCard : AppColors.lightCard,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Stock & Requisitions Hub',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: AppColors.darkYellow,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Manage Handheld Bag & Hub Orders',
                                style: TextStyle(fontSize: 8, color: AppColors.darkTextSub),
                              ),
                            ],
                          ),
                          ElevatedButton(
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => const RequestStockScreen(),
                                ),
                              ).then((_) => _loadStockData());
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.amberWarning,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                            child: const Text('+ Request', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    // Tab Bar
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(0),
                      ),
                      child: TabBar(
                        controller: _tabController,
                        labelColor: AppColors.darkYellow,
                        unselectedLabelColor: isDark ? AppColors.darkTextSub : AppColors.lightTextSub,
                        indicatorColor: AppColors.darkYellow,
                        tabs: const [
                          Tab(text: 'Handheld Stock Bag'),
                          Tab(text: 'Requisition History'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          body: TabBarView(
            controller: _tabController,
            children: [
              _buildHandheldStockTab(isDark),
              _buildRequisitionHistoryTab(isDark),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHandheldStockTab(bool isDark) {
    return Consumer<ItemProvider>(
      builder: (context, itemProvider, _) {
        if (itemProvider.isLoading && itemProvider.listRepStocks.isEmpty) {
          return const Center(child: CircularProgressIndicator(color: AppColors.cyanAccent));
        }

        final stocks = itemProvider.listRepStocks;

        if (stocks.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.inventory_2_outlined, size: 40, color: isDark ? AppColors.darkTextSub : AppColors.lightTextSub),
                  const SizedBox(height: 12),
                  const Text('No stock records found for this rep.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  const SizedBox(height: 6),
                  const Text('Pull down to refresh or request warehouse stock.', style: TextStyle(fontSize: 12, color: AppColors.darkTextSub)),
                ],
              ),
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: _loadStockData,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: stocks.length,
            separatorBuilder: (context, index) => Divider(height: 1, color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
            itemBuilder: (context, index) {
              final stock = stocks[index];
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkCard : AppColors.lightCard,
                  borderRadius: BorderRadius.circular(2),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            stock.itemName,
                            style: TextStyle(
                              fontSize: 14,
                              color: isDark ? AppColors.darkTextMain : AppColors.lightTextMain,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Code: ${stock.itemCode} • Category: ${stock.category}',
                            style: const TextStyle(fontSize: 11, color: AppColors.darkTextSub),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${stock.quantity} Units',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: AppColors.darkYellow,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'LKR ${stock.unitPrice.toStringAsFixed(2)} / u',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.darkTextMain,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  int _parseInt(dynamic val) {
    if (val == null) return 0;
    if (val is int) return val;
    if (val is num) return val.toInt();
    return int.tryParse(val.toString()) ?? 0;
  }

  int? _parseNullableInt(dynamic val) {
    if (val == null) return null;
    if (val is int) return val;
    if (val is num) return val.toInt();
    return int.tryParse(val.toString());
  }

  String _formatDate(dynamic raw) {
    if (raw == null) return '';
    final dt = DateTime.tryParse(raw.toString())?.toLocal();
    if (dt == null) return '';
    final d = dt.day.toString().padLeft(2, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$d/$mo/${dt.year} • $h:$m';
  }

  Widget _buildRequisitionHistoryTab(bool isDark) {
    final mainText = isDark ? AppColors.darkTextMain : AppColors.lightTextMain;
    final subText = isDark ? AppColors.darkTextSub : AppColors.lightTextSub;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return Consumer<ItemProvider>(
      builder: (context, itemProvider, _) {
        final requests = itemProvider.listStockRequests;

        if (requests.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.assignment_outlined, size: 40, color: subText),
                  const SizedBox(height: 12),
                  const Text(
                    'No stock requisition requests submitted.',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Tap "+ Request" to submit an order.',
                    style: TextStyle(fontSize: 12, color: subText),
                  ),
                ],
              ),
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: _loadStockData,
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            itemCount: requests.length,
            itemBuilder: (context, index) {
              final req = requests[index];
              final reqCode = (req['request_code'] ?? 'REQ-${req['id']}')
                  .toString();
              final status = (req['status'] ?? 'PENDING')
                  .toString()
                  .toUpperCase();
              final notes = (req['notes'] ?? '').toString().trim();
              final createdStr = _formatDate(req['created_at']);
              final items = req['items'] is List ? req['items'] as List : [];

              final bool hasAnyIssuedQty = items.any((line) {
                if (line is! Map) return false;
                return _parseNullableInt(
                      line['approved_quantity'] ??
                          line['issued_quantity'] ??
                          line['received_quantity'],
                    ) !=
                    null;
              });

              int totalRequested = 0;
              int totalGot = 0;
              bool hasAdjustedLine = false;

              final parsedLines = items.whereType<Map>().map((itemLine) {
                final itemObj = itemLine['item'] is Map
                    ? itemLine['item'] as Map
                    : const {};
                final itemName =
                    (itemObj['name'] ??
                            itemObj['item_name'] ??
                            'Item #${itemLine['item_id']}')
                        .toString();
                final requestedQty = _parseInt(
                  itemLine['requested_quantity'] ?? itemLine['quantity'],
                );
                final rawGot = _parseNullableInt(
                  itemLine['approved_quantity'] ??
                      itemLine['issued_quantity'] ??
                      itemLine['received_quantity'],
                );
                int? gotQty;
                if (rawGot != null) {
                  gotQty = rawGot;
                } else if (status == 'REJECTED' || hasAnyIssuedQty) {
                  gotQty = 0;
                }

                totalRequested += requestedQty;
                if (gotQty != null) {
                  totalGot += gotQty;
                  if (status != 'REJECTED' && gotQty != requestedQty) {
                    hasAdjustedLine = true;
                  }
                }

                return (
                  name: itemName,
                  requested: requestedQty,
                  got: gotQty,
                );
              }).toList();

              Color statusColor = AppColors.primaryOrange;
              String displayStatus = status;
              if (status == 'APPROVED' || status == 'ISSUED') {
                if (hasAdjustedLine) {
                  statusColor = AppColors.amberWarning;
                  displayStatus = 'PARTIAL / ADJUSTED';
                } else {
                  statusColor = AppColors.emeraldSuccess;
                }
              } else if (status == 'REJECTED') {
                statusColor = AppColors.roseDanger;
              }

              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkCard : AppColors.lightCard,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                reqCode,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: mainText,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (createdStr.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  createdStr,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: subText,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: statusColor.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Text(
                            displayStatus,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: statusColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (notes.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        notes,
                        style: TextStyle(fontSize: 11.5, color: subText),
                      ),
                    ],
                    const SizedBox(height: 10),

                    // Column headers: Item | Requested | Actually Got
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppColors.darkInput
                            : AppColors.lightInput,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'ITEM',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: subText,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 68,
                            child: Text(
                              'REQUESTED',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: subText,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 82,
                            child: Text(
                              'GOT',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: subText,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),

                    // Item rows
                    ...parsedLines.map((line) {
                      final int? got = line.got;
                      final int diff = (got ?? 0) - line.requested;
                      Color gotColor = subText;
                      String gotLabel = 'Pending';

                      if (got != null) {
                        if (status == 'REJECTED') {
                          gotColor = AppColors.roseDanger;
                          gotLabel = '0';
                        } else if (got == line.requested) {
                          gotColor = AppColors.emeraldSuccess;
                          gotLabel = '$got';
                        } else if (got < line.requested) {
                          gotColor = got == 0
                              ? AppColors.roseDanger
                              : AppColors.amberWarning;
                          gotLabel = '$got ($diff)';
                        } else {
                          gotColor = AppColors.cyanAccent;
                          gotLabel = '$got (+$diff)';
                        }
                      }

                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                line.name,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: mainText,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 68,
                              child: Text(
                                '${line.requested}',
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.darkYellow,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 82,
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: gotColor.withValues(alpha: 0.13),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    gotLabel,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: gotColor,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),

                    const Divider(height: 16),

                    // Totals summary row
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        if (hasAdjustedLine)
                          const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                size: 14,
                                color: AppColors.amberWarning,
                              ),
                              SizedBox(width: 4),
                              Text(
                                'Qty adjusted by agent',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.amberWarning,
                                ),
                              ),
                            ],
                          )
                        else
                          Text(
                            '${parsedLines.length} item(s)',
                            style: TextStyle(fontSize: 11, color: subText),
                          ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Req: $totalRequested',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: AppColors.darkYellow,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              hasAnyIssuedQty || status == 'REJECTED'
                                  ? 'Got: $totalGot'
                                  : 'Got: Pending',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: status == 'REJECTED'
                                    ? AppColors.roseDanger
                                    : hasAnyIssuedQty
                                    ? (totalGot == totalRequested
                                          ? AppColors.emeraldSuccess
                                          : AppColors.amberWarning)
                                    : subText,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}
