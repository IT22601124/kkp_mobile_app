import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:kkp_rep_mobile_app/dio/dio_client.dart';
import 'package:kkp_rep_mobile_app/models/dsr_rep_profile.dart';
import 'package:kkp_rep_mobile_app/provider/sales_provider.dart';
import 'package:kkp_rep_mobile_app/resources/api_routes.dart';
import '../theme/app_theme.dart';
import '../widgets/app_snack_bar.dart';

class ProfileSettingsScreen extends StatefulWidget {
  final DsrRepProfile profile;
  final VoidCallback onToggleTheme;
  final bool isDarkMode;
  final VoidCallback onLogout;

  const ProfileSettingsScreen({
    super.key,
    required this.profile,
    required this.onToggleTheme,
    required this.isDarkMode,
    required this.onLogout,
  });

  @override
  State<ProfileSettingsScreen> createState() => _ProfileSettingsScreenState();
}

class _ProfileSettingsScreenState extends State<ProfileSettingsScreen> {
  String _selectedFilter = 'Today';
  DateTimeRange? _selectedDateRange;

  final ScrollController _scrollController = ScrollController();
  final GlobalKey _reportSectionKey = GlobalKey();

  bool _isLoadingKpis = false;
  double _totalRevenue = 0.0;
  int _completedBills = 0;
  double _totalCommission = 0.0;
  double _targetAmount = 0.0;
  Map<String, dynamic>? _targetGoals;
  List<Map<String, dynamic>> _fetchedTransactions = [];

  double _parseDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? 0.0;
  }

  int _parseInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString()) ?? 0;
  }

  Future<Map<String, dynamic>?> _fetchTargetGoals({String? targetMonth}) async {
    final now = DateTime.now();
    final monthStr =
        targetMonth ??
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';

    try {
      final response = await DioClient().get(
        ApiRoutes.mobileTargetUrl,
        queryParameters: {'target_month': monthStr},
      );
      final body = response.data;
      if (body is Map) {
        Map<String, dynamic>? goalsMap;
        if (body['goals'] is Map) {
          goalsMap = Map<String, dynamic>.from(body['goals'] as Map);
        } else if (body['data'] is Map) {
          final data = Map<String, dynamic>.from(body['data'] as Map);
          final targetAmt = _parseDouble(
            data['target_amount'] ?? data['targetAmount'],
          );
          final achievedAmt = _parseDouble(
            data['achieved_amount'] ?? data['achievedAmount'],
          );
          final commRate = _parseDouble(
            data['commission_rate_percent'] ?? data['commissionRatePercent'],
          );
          final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
          goalsMap = {
            'target_month': data['target_month'] ?? monthStr,
            'has_target': true,
            'status': data['status'] ?? 'ACTIVE',
            'days_in_month': daysInMonth,
            'monthly_target_amount': targetAmt,
            'monthly_achieved_amount': achievedAmt,
            'daily_target_amount':
                daysInMonth > 0 ? targetAmt / daysInMonth : 0.0,
            'weekly_target_amount':
                daysInMonth > 0 ? (targetAmt / daysInMonth) * 7 : 0.0,
            'today_achieved_amount': 0.0,
            'monthly_target_units': _parseDouble(
              data['target_units'] ?? data['targetUnits'],
            ),
            'monthly_achieved_units': _parseDouble(
              data['achieved_units'] ?? data['achievedUnits'],
            ),
            'commission_rate_percent': commRate,
            'estimated_commission': achievedAmt * (commRate / 100.0),
            'route_shops_count': 0,
            'visited_shops_today': 0,
            'category_breakdown': const [],
          };
        }

        if (mounted) {
          setState(() {
            _targetGoals = goalsMap;
          });
        }
        return goalsMap;
      }
    } catch (e) {
      debugPrint('Error fetching target goals: $e');
    }
    return _targetGoals;
  }

  double _computeFilterTargetAmount(
    Map<String, dynamic>? goals,
    DateTime startDate,
    DateTime endDate,
  ) {
    final monthlyTarget = _parseDouble(goals?['monthly_target_amount']);
    if (monthlyTarget <= 0) return 0.0;
    final daysInMonth = _parseInt(goals?['days_in_month']);
    final effectiveDays = daysInMonth > 0
        ? daysInMonth
        : DateTime(startDate.year, startDate.month + 1, 0).day;
    final dailyTarget = _parseDouble(goals?['daily_target_amount']) > 0
        ? _parseDouble(goals?['daily_target_amount'])
        : (monthlyTarget / effectiveDays);

    switch (_selectedFilter) {
      case 'Today':
        return dailyTarget;
      case 'Weekly':
        return _parseDouble(goals?['weekly_target_amount']) > 0
            ? _parseDouble(goals?['weekly_target_amount'])
            : dailyTarget * 7;
      case 'Monthly':
        return monthlyTarget;
      case 'Yearly':
        return monthlyTarget * 12;
      case 'Date Range':
        final rangeDays = endDate.difference(startDate).inDays.abs() + 1;
        return dailyTarget * rangeDays;
      default:
        return dailyTarget;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchSalesData();
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  final List<String> _filterOptions = [
    'Today',
    'Weekly',
    'Monthly',
    'Yearly',
    'Date Range',
  ];

  Future<void> _fetchSalesData() async {
    if (!mounted) return;
    setState(() {
      _isLoadingKpis = true;
    });

    try {
      final salesProvider = Provider.of<SalesProvider>(context, listen: false);

      DateTime now = DateTime.now();
      DateTime startDate;
      DateTime endDate = now;

      switch (_selectedFilter) {
        case 'Today':
          startDate = DateTime(now.year, now.month, now.day);
          break;
        case 'Weekly':
          startDate = now.subtract(Duration(days: now.weekday - 1));
          startDate = DateTime(startDate.year, startDate.month, startDate.day);
          break;
        case 'Monthly':
          startDate = DateTime(now.year, now.month, 1);
          endDate = DateTime(now.year, now.month + 1, 0);
          break;
        case 'Yearly':
          startDate = DateTime(now.year, 1, 1);
          endDate = DateTime(now.year, 12, 31);
          break;
        case 'Date Range':
          if (_selectedDateRange != null) {
            startDate = _selectedDateRange!.start;
            endDate = _selectedDateRange!.end;
          } else {
            startDate = DateTime(now.year, now.month, now.day);
          }
          break;
        default:
          startDate = DateTime(now.year, now.month, now.day);
      }

      final startStr = startDate.toIso8601String().split('T').first;
      final endStr = endDate.toIso8601String().split('T').first;
      final targetMonth =
          '${startDate.year.toString().padLeft(4, '0')}-${startDate.month.toString().padLeft(2, '0')}';

      final results = await Future.wait([
        salesProvider.getSales(startDate: startStr, endDate: endStr),
        _fetchTargetGoals(targetMonth: targetMonth),
      ]);

      final sales = results[0] as List<Map<String, dynamic>>;
      final goals = results[1] as Map<String, dynamic>?;

      double revenue = 0.0;
      int bills = 0;
      List<Map<String, dynamic>> updatedTransactions = [];

      for (var sale in sales) {
        // Verify sale date falls strictly within [startDate, endDate] range
        final rawDateStr = (sale['sale_date'] ?? sale['created_at'])
            ?.toString()
            .split('T')
            .first;
        if (rawDateStr != null && rawDateStr.isNotEmpty) {
          try {
            final saleDate = DateTime.parse(rawDateStr);
            final saleDay = DateTime(
              saleDate.year,
              saleDate.month,
              saleDate.day,
            );
            final sDay = DateTime(
              startDate.year,
              startDate.month,
              startDate.day,
            );
            final eDay = DateTime(endDate.year, endDate.month, endDate.day);

            if (saleDay.isBefore(sDay) || saleDay.isAfter(eDay)) {
              continue; // Skip sales outside selected filter date range
            }
          } catch (_) {}
        }

        final amount =
            (sale['paid_amount'] ?? sale['total_amount'] ?? 0.0) is num
            ? (sale['paid_amount'] ?? sale['total_amount'] ?? 0.0).toDouble()
            : double.tryParse(
                    (sale['paid_amount'] ?? sale['total_amount'] ?? '0.0')
                        .toString(),
                  ) ??
                  0.0;

        if (sale['status'] != 'CANCELLED') {
          revenue += amount;
          bills++;
        }

        String shopName = 'Shop ID: ${sale['shop_id'] ?? 'Unknown'}';
        if (sale['shop'] != null && sale['shop']['name'] != null) {
          shopName = sale['shop']['name'];
        }

        String timeStr = 'Unknown';
        if (sale['created_at'] != null) {
          try {
            final parsedDate = DateTime.parse(sale['created_at'].toString());
            timeStr =
                '${parsedDate.hour.toString().padLeft(2, '0')}:${parsedDate.minute.toString().padLeft(2, '0')}';
          } catch (_) {
            timeStr = sale['created_at'].toString().split('T').first;
          }
        }

        updatedTransactions.add({
          'shop': shopName,
          'time': timeStr,
          'items': 'Items: ${sale['items']?.length ?? 0}',
          'amount': 'LKR ${amount.toStringAsFixed(2)}',
          'payment': sale['payment_type'] ?? 'Unknown',
          'color': AppColors.emeraldSuccess,
        });
      }

      if (mounted) {
        final computedTarget = _computeFilterTargetAmount(
          goals,
          startDate,
          endDate,
        );
        final rate = _parseDouble(goals?['commission_rate_percent']);
        setState(() {
          _totalRevenue = revenue;
          _completedBills = bills;
          _targetAmount = computedTarget;
          _totalCommission = revenue * (rate / 100.0);
          _fetchedTransactions = updatedTransactions.take(15).toList();
        });
      }
    } catch (e) {
      debugPrint('Error fetching KPIs: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingKpis = false;
        });
      }
    }
  }

  void _selectFilter(String filter) async {
    if (filter == 'Date Range') {
      final now = DateTime.now();
      final pickedRange = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2025, 1, 1),
        lastDate: DateTime.now(),
        initialDateRange:
            _selectedDateRange ??
            DateTimeRange(
              start: now.subtract(const Duration(days: 7)),
              end: now,
            ),
        builder: (context, child) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          return Theme(
            data: Theme.of(context).copyWith(
              colorScheme: ColorScheme.fromSeed(
                seedColor: AppColors.primaryOrange,
                brightness: isDark ? Brightness.dark : Brightness.light,
                primary: AppColors.primaryOrange,
              ),
            ),
            child: child!,
          );
        },
      );

      if (pickedRange != null) {
        if (!mounted) return;
        setState(() {
          _selectedFilter = 'Date Range';
          _selectedDateRange = pickedRange;
        });
        AppSnackBar.showSuccess(
          context,
          message:
              'Filtered sales report from ${_formatDate(pickedRange.start)} to ${_formatDate(pickedRange.end)}',
        );
        _fetchSalesData();
      }
    } else {
      setState(() {
        _selectedFilter = filter;
        _selectedDateRange = null;
      });
      AppSnackBar.showInfo(
        context,
        message: 'Sales data filtered for "$filter"',
      );
      _fetchSalesData();
    }
  }

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  Map<String, String> get _kpis {
    final double percentage = _targetAmount > 0
        ? (_totalRevenue / _targetAmount * 100)
        : 0.0;
    String billsLabel = '$_completedBills Completed Bills';
    if (_selectedFilter == 'Date Range' && _selectedDateRange != null) {
      billsLabel =
          '$_completedBills Bills (${_formatDate(_selectedDateRange!.start)} - ${_formatDate(_selectedDateRange!.end)})';
    }

    return {
      'revenue': 'LKR ${_totalRevenue.toStringAsFixed(2)}',
      'bills': billsLabel,
      'commission': 'LKR ${_totalCommission.toStringAsFixed(2)}',
      'target': _targetAmount > 0
          ? 'LKR ${_targetAmount.toStringAsFixed(2)} (${percentage.toStringAsFixed(0)}% Met)'
          : 'Not Assigned',
    };
  }

  void _showTargetModal() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final now = DateTime.now();
    final currentMonth =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';

    Future<Map<String, dynamic>?> goalsFuture = _fetchTargetGoals(
      targetMonth: currentMonth,
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.darkCard : AppColors.lightCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.85,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: FutureBuilder<Map<String, dynamic>?>(
                future: goalsFuture,
                builder: (context, snapshot) {
                  final goals = snapshot.data ?? _targetGoals;
                  final isLoading =
                      snapshot.connectionState == ConnectionState.waiting &&
                      goals == null;

                  final hasTarget = goals?['has_target'] == true;
                  final targetMonth =
                      goals?['target_month']?.toString() ?? currentMonth;
                  final status = goals?['status']?.toString() ?? 'UNASSIGNED';

                  final monthlyTarget = _parseDouble(
                    goals?['monthly_target_amount'],
                  );
                  final monthlyAchieved = _parseDouble(
                    goals?['monthly_achieved_amount'],
                  );
                  final dailyTarget = _parseDouble(
                    goals?['daily_target_amount'],
                  );
                  final todayAchieved = _parseDouble(
                    goals?['today_achieved_amount'],
                  );
                  final todayBills = _parseInt(goals?['today_bills_count']);
                  final monthlyBills = _parseInt(goals?['monthly_bills_count']);
                  final targetUnits = _parseDouble(
                    goals?['monthly_target_units'],
                  );
                  final achievedUnits = _parseDouble(
                    goals?['monthly_achieved_units'],
                  );
                  final routeShops = _parseInt(goals?['route_shops_count']);
                  final visitedShopsToday = _parseInt(
                    goals?['visited_shops_today'],
                  );
                  final commissionRate = _parseDouble(
                    goals?['commission_rate_percent'],
                  );
                  final estimatedCommission = _parseDouble(
                    goals?['estimated_commission'],
                  );
                  final rawCategories = goals?['category_breakdown'];
                  final categories = rawCategories is List
                      ? rawCategories
                            .whereType<Map>()
                            .map((e) => Map<String, dynamic>.from(e))
                            .toList()
                      : <Map<String, dynamic>>[];

                  final remainingMonthly = (monthlyTarget - monthlyAchieved)
                      .clamp(0.0, double.infinity);

                  return SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Sales Targets & Goals',
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.primaryOrange,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Period: $targetMonth • Status: $status',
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
                              icon: const Icon(
                                Icons.refresh,
                                size: 20,
                                color: AppColors.cyanAccent,
                              ),
                              tooltip: 'Refresh targets',
                              onPressed: () {
                                setModalState(() {
                                  goalsFuture = _fetchTargetGoals(
                                    targetMonth: currentMonth,
                                  );
                                });
                              },
                            ),
                            IconButton(
                              icon: const Icon(Icons.close),
                              onPressed: () => Navigator.pop(ctx),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        if (isLoading)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 40),
                            child: Center(
                              child: CircularProgressIndicator(
                                color: AppColors.primaryOrange,
                              ),
                            ),
                          )
                        else ...[
                          if (!hasTarget) ...[
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              margin: const EdgeInsets.only(bottom: 12),
                              decoration: BoxDecoration(
                                color: AppColors.amberWarning.withValues(
                                  alpha: 0.12,
                                ),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: AppColors.amberWarning.withValues(
                                    alpha: 0.45,
                                  ),
                                ),
                              ),
                              child: const Row(
                                children: [
                                  Icon(
                                    Icons.info_outline,
                                    size: 18,
                                    color: AppColors.amberWarning,
                                  ),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'No monthly sales target has been assigned for this month yet. Live sales progress is shown below.',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.amberWarning,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],

                          _buildTargetProgressItem(
                            'Monthly Revenue Target ($monthlyBills bills)',
                            monthlyAchieved,
                            monthlyTarget,
                            AppColors.primaryOrange,
                            isDark,
                            isCurrency: true,
                            footerNote: monthlyTarget > 0
                                ? 'Remaining: LKR ${remainingMonthly.toStringAsFixed(2)}'
                                : null,
                          ),
                          const SizedBox(height: 12),

                          _buildTargetProgressItem(
                            'Today Sales Pace ($todayBills bills today)',
                            todayAchieved,
                            dailyTarget,
                            AppColors.cyanAccent,
                            isDark,
                            isCurrency: true,
                          ),
                          const SizedBox(height: 12),

                          if (targetUnits > 0 || achievedUnits > 0) ...[
                            _buildTargetProgressItem(
                              'Monthly Units Target',
                              achievedUnits,
                              targetUnits,
                              AppColors.emeraldSuccess,
                              isDark,
                              unitSuffix: ' units',
                            ),
                            const SizedBox(height: 12),
                          ],

                          if (routeShops > 0) ...[
                            _buildTargetProgressItem(
                              'Today Route Shop Coverage',
                              visitedShopsToday.toDouble(),
                              routeShops.toDouble(),
                              AppColors.purpleAccent,
                              isDark,
                              unitSuffix: ' shops',
                            ),
                            const SizedBox(height: 12),
                          ],

                          // Commission Summary Card
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.darkInput
                                  : AppColors.lightInput,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: AppColors.amberWarning.withValues(
                                  alpha: 0.35,
                                ),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Estimated Monthly Commission',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Rate: ${commissionRate.toStringAsFixed(1)}%',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: isDark
                                            ? AppColors.darkTextSub
                                            : AppColors.lightTextSub,
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  'LKR ${estimatedCommission.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.amberWarning,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          if (categories.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            const Text(
                              'Category Performance (This Month)',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primaryOrange,
                              ),
                            ),
                            const SizedBox(height: 8),
                            ...categories.map((cat) {
                              final catName =
                                  cat['category_name']?.toString() ??
                                  'Uncategorized';
                              final units = _parseInt(cat['units_sold']);
                              final rev = _parseDouble(cat['revenue']);
                              final shareTarget = monthlyAchieved > 0
                                  ? monthlyAchieved
                                  : rev;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: _buildTargetProgressItem(
                                  '$catName ($units units sold)',
                                  rev,
                                  shareTarget,
                                  AppColors.cyanAccent,
                                  isDark,
                                  isCurrency: true,
                                  targetLabel: 'Share of Monthly Sales',
                                ),
                              );
                            }),
                          ],
                          const SizedBox(height: 12),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTargetProgressItem(
    String title,
    double current,
    double target,
    Color color,
    bool isDark, {
    bool isCurrency = false,
    String unitSuffix = '',
    String? footerNote,
    String? targetLabel,
  }) {
    final hasTarget = target > 0;
    final ratio = hasTarget ? (current / target).clamp(0.0, 1.0) : 0.0;
    final percentage = hasTarget ? ((current / target) * 100).round() : 0;

    String formatVal(double val) {
      if (isCurrency) return 'LKR ${val.toStringAsFixed(2)}';
      return '${val.toStringAsFixed(0)}$unitSuffix';
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkInput : AppColors.lightInput,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withAlpha((0.3 * 255).toInt())),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                hasTarget ? '$percentage%' : 'No target',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: color,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 6,
              backgroundColor: color.withAlpha((0.15 * 255).toInt()),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Achieved: ${formatVal(current)}',
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark
                        ? AppColors.darkTextSub
                        : AppColors.lightTextSub,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  targetLabel ??
                      (hasTarget
                          ? 'Target: ${formatVal(target)}'
                          : 'Target: Not set'),
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark
                        ? AppColors.darkTextSub
                        : AppColors.lightTextSub,
                  ),
                ),
              ),
            ],
          ),
          if (footerNote != null) ...[
            const SizedBox(height: 4),
            Text(
              footerNote,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _exportPdf() async {
    if (_fetchedTransactions.isEmpty) {
      AppSnackBar.showError(context, message: 'No sales data to export.');
      return;
    }

    try {
      final pdf = pw.Document();

      pdf.addPage(
        pw.Page(
          build: (pw.Context context) {
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'Sales Report - $_selectedFilter',
                  style: pw.TextStyle(
                    fontSize: 24,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 10),
                pw.Text(
                  'Total Revenue: LKR ${_totalRevenue.toStringAsFixed(2)}',
                ),
                pw.Text('Completed Bills: $_completedBills'),
                pw.SizedBox(height: 20),
                pw.TableHelper.fromTextArray(
                  context: context,
                  data: <List<String>>[
                    <String>['Shop', 'Time', 'Items', 'Amount', 'Payment'],
                    ..._fetchedTransactions.map(
                      (tx) => [
                        tx['shop'].toString(),
                        tx['time'].toString(),
                        tx['items'].toString(),
                        tx['amount'].toString(),
                        tx['payment'].toString(),
                      ],
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      );

      final output = await getTemporaryDirectory();
      final file = File('${output.path}/sales_report.pdf');
      await file.writeAsBytes(await pdf.save());

      // ignore: deprecated_member_use
      await Share.shareXFiles([
        XFile(file.path),
      ], text: 'Sales Report - $_selectedFilter');
    } catch (e) {
      if (mounted)
        AppSnackBar.showError(context, message: 'Failed to export PDF: $e');
    }
  }

  Future<void> _exportCsv() async {
    if (_fetchedTransactions.isEmpty) {
      AppSnackBar.showError(context, message: 'No sales data to export.');
      return;
    }

    try {
      List<List<dynamic>> rows = [
        ['Shop', 'Time', 'Items', 'Amount', 'Payment'],
      ];

      for (var tx in _fetchedTransactions) {
        rows.add([
          tx['shop'],
          tx['time'],
          tx['items'],
          tx['amount'],
          tx['payment'],
        ]);
      }

      String csvData = rows
          .map(
            (row) => row
                .map((e) => '"${e.toString().replaceAll('"', '""')}"')
                .join(','),
          )
          .join('\n');

      final output = await getTemporaryDirectory();
      final file = File('${output.path}/sales_report.csv');
      await file.writeAsString(csvData);

      // ignore: deprecated_member_use
      await Share.shareXFiles([
        XFile(file.path),
      ], text: 'Sales Report - $_selectedFilter');
    } catch (e) {
      if (mounted)
        AppSnackBar.showError(context, message: 'Failed to export CSV: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final kpis = _kpis;

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      body: SafeArea(
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Quick Action Buttons Grid (Reports, Targets, Inventory, Commissions)
              const Text(
                'QUICK ACTIONS & MODULES:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primaryOrange,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 10),

              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () {
                        if (_reportSectionKey.currentContext != null) {
                          Scrollable.ensureVisible(
                            _reportSectionKey.currentContext!,
                            duration: const Duration(milliseconds: 600),
                            curve: Curves.easeInOut,
                            alignment: 0.0,
                          );
                        }
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.darkCard
                              : AppColors.lightCard,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppColors.cyanAccent.withAlpha(
                              (0.4 * 255).toInt(),
                            ),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppColors.cyanAccent.withAlpha(
                                  (0.15 * 255).toInt(),
                                ),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.bar_chart_rounded,
                                color: AppColors.cyanAccent,
                                size: 20,
                              ),
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              'Sales Reports',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Audit & exports',
                              style: TextStyle(
                                fontSize: 10,
                                color: isDark
                                    ? AppColors.darkTextSub
                                    : AppColors.lightTextSub,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),

                  // 2. Targets Button
                  Expanded(
                    child: InkWell(
                      onTap: _showTargetModal,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.darkCard
                              : AppColors.lightCard,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppColors.primaryOrange.withAlpha(
                              (0.4 * 255).toInt(),
                            ),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppColors.primaryOrange.withAlpha(
                                  (0.15 * 255).toInt(),
                                ),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.track_changes,
                                color: AppColors.primaryOrange,
                                size: 20,
                              ),
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              'Sales Targets',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Goal vs progress',
                              style: TextStyle(
                                fontSize: 10,
                                color: isDark
                                    ? AppColors.darkTextSub
                                    : AppColors.lightTextSub,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              Row(children: [const SizedBox(width: 12)]),
              const SizedBox(height: 20),

              // Sales Period Filter Options (Today, Weekly, Monthly, Yearly, Date Range)
              Row(
                key: _reportSectionKey,
                children: const [
                  Icon(
                    Icons.filter_list,
                    color: AppColors.primaryOrange,
                    size: 18,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'SALES TIME PERIOD FILTER:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primaryOrange,
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _filterOptions.map((option) {
                    final isSelected = _selectedFilter == option;
                    return Container(
                      margin: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (option == 'Date Range') ...[
                              const Icon(Icons.date_range, size: 14),
                              const SizedBox(width: 4),
                            ],
                            Text(
                              option == 'Date Range' &&
                                      _selectedDateRange != null
                                  ? '${_formatDate(_selectedDateRange!.start)} - ${_formatDate(_selectedDateRange!.end)}'
                                  : option,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: isSelected
                                    ? Colors.white
                                    : (isDark
                                          ? AppColors.darkTextMain
                                          : AppColors.lightTextMain),
                              ),
                            ),
                          ],
                        ),
                        selected: isSelected,
                        selectedColor: AppColors.primaryOrange,
                        backgroundColor: isDark
                            ? AppColors.darkCard
                            : AppColors.lightCard,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                          side: BorderSide(
                            color: isSelected
                                ? AppColors.primaryOrange
                                : (isDark
                                      ? AppColors.darkBorder
                                      : AppColors.lightBorder),
                          ),
                        ),
                        onSelected: (_) => _selectFilter(option),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 16),

              // KPI Cards Row (Filtered Total Sales Revenue & Rep Commissions)
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppColors.darkCard
                            : AppColors.lightCard,
                        borderRadius: BorderRadius.circular(16),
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
                            'TOTAL REVENUE ($_selectedFilter)',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? AppColors.darkTextSub
                                  : AppColors.lightTextSub,
                            ),
                          ),
                          const SizedBox(height: 8),
                          _isLoadingKpis
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(
                                  kpis['revenue']!,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                    color: AppColors.primaryOrange,
                                  ),
                                ),
                          const SizedBox(height: 4),
                          Text(
                            kpis['bills']!,
                            style: TextStyle(
                              fontSize: 10,
                              color: isDark
                                  ? AppColors.darkTextSub
                                  : AppColors.lightTextSub,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Export PDF / Excel CSV Buttons Row
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _exportPdf,
                      icon: const Icon(Icons.picture_as_pdf, size: 16),
                      label: const Text(
                        'Export PDF Report',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.roseDanger,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _exportCsv,
                      icon: const Icon(Icons.table_chart, size: 16),
                      label: const Text(
                        'Export Excel CSV',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.emeraldSuccess,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Sales Transaction History Section
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkCard : AppColors.lightCard,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isDark
                        ? AppColors.darkBorder
                        : AppColors.lightBorder,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Sales History ($_selectedFilter)',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppColors.darkInput
                                : AppColors.lightInput,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isDark
                                  ? AppColors.darkBorder
                                  : AppColors.lightBorder,
                            ),
                          ),
                          child: Text(
                            _selectedFilter,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          flex: 2,
                          child: Text(
                            'TIME / SHOP',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: AppColors.darkTextSub,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                            'ITEMS SOLD',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: AppColors.darkTextSub,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            'AMOUNT',
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: AppColors.darkTextSub,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                            'PAYMENT',
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: AppColors.darkTextSub,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 16),
                    _isLoadingKpis
                        ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(20.0),
                              child: CircularProgressIndicator(),
                            ),
                          )
                        : _fetchedTransactions.isEmpty
                        ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(20.0),
                              child: Text('No sales found for this period.'),
                            ),
                          )
                        : ListView.separated(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: _fetchedTransactions.length,
                            separatorBuilder: (context, index) => Divider(
                              height: 16,
                              color: isDark
                                  ? AppColors.darkBorder
                                  : AppColors.lightBorder,
                            ),
                            itemBuilder: (context, index) {
                              final tx = _fetchedTransactions[index];
                              return Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    flex: 2,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          tx['shop'] as String,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            color: isDark
                                                ? AppColors.darkTextMain
                                                : AppColors.lightTextMain,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          tx['time'] as String,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            color: AppColors.darkTextSub,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      tx['items'] as String,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppColors.darkTextSub,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      tx['amount'] as String,
                                      textAlign: TextAlign.end,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: tx['color'] as Color,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      tx['payment'] as String,
                                      textAlign: TextAlign.end,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: tx['color'] as Color,
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Logout Button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    showDialog(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        title: const Row(
                          children: [
                            Icon(Icons.logout, color: AppColors.roseDanger),
                            SizedBox(width: 8),
                            Text(
                              'Confirm Logout',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        content: const Text(
                          'Are you sure you want to log out of your account? Any unsaved changes will be lost.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Cancel'),
                          ),
                          ElevatedButton(
                            onPressed: () {
                              Navigator.of(context).popUntil((route) => route.isFirst);
                              widget.onLogout();
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.roseDanger,
                              foregroundColor: Colors.white,
                            ),
                            child: const Text('Log Out'),
                          ),
                        ],
                      ),
                    );
                  },
                  icon: const Icon(Icons.logout, size: 18),
                  label: const Text(
                    'LOG OUT FROM APP',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.roseDanger,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 80),
            ],
          ),
        ),
      ),
    );
  }
}
