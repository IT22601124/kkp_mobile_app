import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../models/bank_account_model.dart';
import '../provider/auth_provider.dart';
import '../provider/bank_account_provider.dart';
import '../provider/sales_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/app_snack_bar.dart';
import 'daily_settlement_history_screen.dart';
import '../widgets/other_screen header.dart';

enum _CashTransferSheetOutcome { transferred, skipped, cancelled }

class EndOfDayScreen extends StatefulWidget {
  final VoidCallback onEndTripSuccess;

  const EndOfDayScreen({super.key, required this.onEndTripSuccess});

  @override
  State<EndOfDayScreen> createState() => _EndOfDayScreenState();
}

class _EndOfDayScreenState extends State<EndOfDayScreen> {
  Map<String, dynamic>? _settlementData;
  bool _isLoading = true;
  late DateTime _selectedDate;

  static DateTime _dateOnly(DateTime dt) =>
      DateTime(dt.year, dt.month, dt.day);

  static String _formatIsoDate(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  String get _selectedDateStr => _formatIsoDate(_selectedDate);
  DateTime get _todayDate => _dateOnly(DateTime.now());
  bool get _isViewingToday => _selectedDateStr == _formatIsoDate(_todayDate);

  @override
  void initState() {
    super.initState();
    _selectedDate = _dateOnly(DateTime.now());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _fetchSettlementData();
        _loadBranchBankAccounts();
      }
    });
  }

  Future<void> _selectDate(DateTime date) async {
    final normalized = _dateOnly(date);
    final clamped = normalized.isAfter(_todayDate) ? _todayDate : normalized;
    if (_formatIsoDate(clamped) == _selectedDateStr && _settlementData != null) {
      return;
    }
    setState(() => _selectedDate = clamped);
    await _fetchSettlementData();
  }

  Future<void> _pickDateFromCalendar() async {
    final today = _todayDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isAfter(today) ? today : _selectedDate,
      firstDate: DateTime(2025, 1, 1),
      lastDate: today,
      helpText: 'Select Settlement Sheet Date',
    );
    if (picked != null && mounted) {
      await _selectDate(picked);
    }
  }

  Future<void> _loadBranchBankAccounts() async {
    if (!mounted) return;
    final branchId = context.read<AuthProvider>().user?.repProfile?.branchId;
    final bankProvider = context.read<BankAccountProvider>();
    if (bankProvider.listBankAccounts.isEmpty ||
        bankProvider.loadedBranchId != branchId) {
      await bankProvider.getBankAccounts(branchId: branchId);
    }
  }

  Future<void> _fetchSettlementData() async {
    if (!mounted) return;
    final requestedDate = _selectedDateStr;
    setState(() {
      _isLoading = true;
      _settlementData = null;
    });
    final data = await context.read<SalesProvider>().getDailySettlement(
      date: requestedDate,
    );
    const requiredTotals = [
      'total_sales_value',
      'total_cash_collected',
      'total_cheques_collected',
      'total_online_collected',
      'total_credit_issued',
      'ending_shop_credit',
      'total_credit_collected',
    ];
    final valid =
        data != null &&
        data['date'] is String &&
        data['shops_visited_count'] is int &&
        data['items_matrix'] is List &&
        requiredTotals.every(
          (key) => num.tryParse(data[key]?.toString() ?? '')?.isFinite == true,
        );
    if (!mounted || requestedDate != _selectedDateStr) return;
    setState(() {
      _settlementData = valid ? data : null;
      _isLoading = false;
    });
  }

  double _parseDouble(dynamic val) {
    if (val == null) return 0.0;
    if (val is num) return val.toDouble();
    if (val is String) return double.tryParse(val) ?? 0.0;
    return 0.0;
  }

  int _parseInt(dynamic val) {
    if (val == null) return 0;
    if (val is int) return val;
    if (val is num) return val.toInt();
    return int.tryParse(val.toString()) ?? 0;
  }

  Color _depositStatusColor(String status) {
    switch (status.toUpperCase()) {
      case 'VERIFIED':
        return AppColors.emeraldSuccess;
      case 'REJECTED':
        return AppColors.roseDanger;
      default:
        return AppColors.amberWarning;
    }
  }

  String _depositStatusLabel(String status) {
    switch (status.toUpperCase()) {
      case 'VERIFIED':
        return 'VERIFIED';
      case 'REJECTED':
        return 'REJECTED';
      default:
        return 'PENDING VERIFY';
    }
  }

  Future<_CashTransferSheetOutcome> _showTransferCashToBankModal({
    required double remainingCashInHand,
    required String dateStr,
    bool isBeforeSettlementSubmit = false,
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bankProvider = context.read<BankAccountProvider>();
    final branchId = context.read<AuthProvider>().user?.repProfile?.branchId;

    if (bankProvider.listBankAccounts.isEmpty ||
        bankProvider.loadedBranchId != branchId) {
      await bankProvider.getBankAccounts(branchId: branchId);
    }

    if (!mounted) return _CashTransferSheetOutcome.cancelled;

    final accounts = bankProvider.listBankAccounts;
    BankAccountModel? selectedAccount =
        bankProvider.selectedBankAccount ??
        (accounts.isNotEmpty ? accounts.first : null);

    final amountController = TextEditingController(
      text: remainingCashInHand > 0
          ? remainingCashInHand.toStringAsFixed(2)
          : '',
    );
    final refController = TextEditingController();
    final notesController = TextEditingController();
    String? slipFilePath;
    String? inlineError;
    bool isSubmitting = false;

    final picker = ImagePicker();

    final result = await showModalBottomSheet<_CashTransferSheetOutcome>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.darkCard : AppColors.lightCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final currentAccounts = ctx
                .watch<BankAccountProvider>()
                .listBankAccounts;
            final isLoadingAccounts = ctx.watch<BankAccountProvider>().isLoading;
            if (selectedAccount == null && currentAccounts.isNotEmpty) {
              selectedAccount = currentAccounts.firstWhere(
                (a) => a.isDefault,
                orElse: () => currentAccounts.first,
              );
            } else if (selectedAccount != null &&
                !currentAccounts.any((a) => a.id == selectedAccount!.id)) {
              selectedAccount = currentAccounts.isNotEmpty
                  ? currentAccounts.first
                  : null;
            }

            final mainText = isDark
                ? AppColors.darkTextMain
                : AppColors.lightTextMain;
            final subText = isDark
                ? AppColors.darkTextSub
                : AppColors.lightTextSub;
            final inputBg = isDark ? AppColors.darkInput : AppColors.lightInput;
            final borderColor = isDark
                ? AppColors.darkBorder
                : AppColors.lightBorder;

            Future<void> pickSlip(ImageSource source) async {
              try {
                final picked = await picker.pickImage(
                  source: source,
                  imageQuality: 80,
                );
                if (picked != null) {
                  setModalState(() {
                    slipFilePath = picked.path;
                    inlineError = null;
                  });
                }
              } catch (e) {
                setModalState(() {
                  inlineError = 'Unable to pick deposit slip image: $e';
                });
              }
            }

            Future<void> submitTransfer() async {
              final rawAmt = double.tryParse(amountController.text.trim());
              if (selectedAccount == null) {
                setModalState(() {
                  inlineError = 'Please select a branch bank account.';
                });
                return;
              }
              if (rawAmt == null || rawAmt <= 0) {
                setModalState(() {
                  inlineError = 'Enter a valid amount greater than 0.';
                });
                return;
              }
              if ((rawAmt * 100).round() >
                  (remainingCashInHand * 100).round()) {
                setModalState(() {
                  inlineError =
                      'Amount exceeds available cash in hand (LKR ${remainingCashInHand.toStringAsFixed(2)}).';
                });
                return;
              }

              setModalState(() {
                isSubmitting = true;
                inlineError = null;
              });

              try {
                await context.read<SalesProvider>().transferCashToBank(
                  bankAccountId: selectedAccount!.id,
                  amount: rawAmt,
                  date: dateStr,
                  slipReference: refController.text,
                  slipFilePath: slipFilePath,
                  notes: notesController.text,
                );

                if (ctx.mounted) {
                  Navigator.pop(ctx, _CashTransferSheetOutcome.transferred);
                }
                if (mounted) {
                  AppSnackBar.showSuccess(
                    context,
                    title: 'Cash Transferred',
                    message:
                        'LKR ${rawAmt.toStringAsFixed(2)} deposited to ${selectedAccount!.bankName}.',
                  );
                  await _fetchSettlementData();
                }
              } catch (e) {
                final cleaned = e.toString().replaceFirst('Exception: ', '');
                setModalState(() {
                  isSubmitting = false;
                  inlineError = cleaned;
                });
              }
            }

            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  12,
                  20,
                  MediaQuery.of(ctx).viewInsets.bottom + 20,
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
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            color: subText.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Transfer Cash to Bank',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.primaryOrange,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isBeforeSettlementSubmit
                                      ? 'Reminder: Record any bank cash deposit before submitting, or skip'
                                      : 'Record cash deposited before submitting settlement',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: subText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: isSubmitting
                                ? null
                                : () => Navigator.pop(
                                    ctx,
                                    _CashTransferSheetOutcome.cancelled,
                                  ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      if (isBeforeSettlementSubmit) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: AppColors.amberWarning.withValues(
                              alpha: 0.12,
                            ),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.amberWarning.withValues(
                                alpha: 0.4,
                              ),
                            ),
                          ),
                          child: const Row(
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                size: 17,
                                color: AppColors.amberWarning,
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Did you deposit cash in hand to the bank today? Record it below or tap Skip to submit with remaining cash in hand.',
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

                      // Available Cash in Hand Banner
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.emeraldSuccess.withValues(
                            alpha: 0.12,
                          ),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppColors.emeraldSuccess.withValues(
                              alpha: 0.4,
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'AVAILABLE CASH IN HAND',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: subText,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'LKR ${remainingCashInHand.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                    color: AppColors.emeraldSuccess,
                                  ),
                                ),
                              ],
                            ),
                            Wrap(
                              spacing: 6,
                              children: [
                                ActionChip(
                                  label: const Text(
                                    'Full',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  onPressed: isSubmitting
                                      ? null
                                      : () {
                                          amountController.text =
                                              remainingCashInHand
                                                  .toStringAsFixed(2);
                                          setModalState(
                                            () => inlineError = null,
                                          );
                                        },
                                ),
                                ActionChip(
                                  label: const Text(
                                    '50%',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  onPressed: isSubmitting
                                      ? null
                                      : () {
                                          amountController.text =
                                              (remainingCashInHand / 2)
                                                  .toStringAsFixed(2);
                                          setModalState(
                                            () => inlineError = null,
                                          );
                                        },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Bank Account Dropdown
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Target Bank Account *',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: mainText,
                            ),
                          ),
                          if (isLoadingAccounts)
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          else
                            InkWell(
                              onTap: () => context
                                  .read<BankAccountProvider>()
                                  .getBankAccounts(branchId: branchId),
                              child: const Text(
                                'Refresh',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.cyanAccent,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (currentAccounts.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.amberWarning.withValues(
                              alpha: 0.12,
                            ),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.amberWarning.withValues(
                                alpha: 0.4,
                              ),
                            ),
                          ),
                          child: const Text(
                            'No active bank accounts found for your branch. Ask your branch admin to configure one.',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.amberWarning,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        )
                      else
                        DropdownButtonFormField<int>(
                          initialValue: selectedAccount?.id,
                          isExpanded: true,
                          dropdownColor: isDark
                              ? AppColors.darkCard
                              : AppColors.lightCard,
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: inputBg,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: borderColor),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: borderColor),
                            ),
                          ),
                          items: currentAccounts.map((acc) {
                            return DropdownMenuItem<int>(
                              value: acc.id,
                              child: Text(
                                '${acc.bankName} • ${acc.accountNumber}',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: mainText,
                                ),
                              ),
                            );
                          }).toList(),
                          onChanged: isSubmitting
                              ? null
                              : (val) {
                                  if (val == null) return;
                                  setModalState(() {
                                    selectedAccount = currentAccounts
                                        .firstWhere((a) => a.id == val);
                                    inlineError = null;
                                  });
                                },
                        ),
                      const SizedBox(height: 12),

                      // Amount Field
                      Text(
                        'Deposit Amount (LKR) *',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: mainText,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: amountController,
                        enabled: !isSubmitting,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp(r'^\d*\.?\d{0,2}'),
                          ),
                        ],
                        onChanged: (_) {
                          if (inlineError != null) {
                            setModalState(() => inlineError = null);
                          }
                        },
                        decoration: InputDecoration(
                          hintText: '0.00',
                          prefixText: 'LKR ',
                          filled: true,
                          fillColor: inputBg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Slip Reference Field
                      Text(
                        'Bank Slip / CDM Reference (Optional)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: mainText,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: refController,
                        enabled: !isSubmitting,
                        decoration: InputDecoration(
                          hintText: 'e.g. CDM-20261206-01',
                          filled: true,
                          fillColor: inputBg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Deposit Slip Photo Picker
                      Text(
                        'Deposit Slip Photo (Optional)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: mainText,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: isSubmitting
                                  ? null
                                  : () => pickSlip(ImageSource.camera),
                              icon: const Icon(
                                Icons.camera_alt_rounded,
                                size: 16,
                              ),
                              label: const Text(
                                'Camera',
                                style: TextStyle(fontSize: 12),
                              ),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                side: BorderSide(color: borderColor),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: isSubmitting
                                  ? null
                                  : () => pickSlip(ImageSource.gallery),
                              icon: const Icon(
                                Icons.photo_library_rounded,
                                size: 16,
                              ),
                              label: const Text(
                                'Gallery',
                                style: TextStyle(fontSize: 12),
                              ),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                side: BorderSide(color: borderColor),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (slipFilePath != null) ...[
                        const SizedBox(height: 10),
                        Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.file(
                                File(slipFilePath!),
                                height: 120,
                                width: double.infinity,
                                fit: BoxFit.cover,
                              ),
                            ),
                            Positioned(
                              top: 6,
                              right: 6,
                              child: GestureDetector(
                                onTap: isSubmitting
                                    ? null
                                    : () => setModalState(
                                        () => slipFilePath = null,
                                      ),
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: const BoxDecoration(
                                    color: Colors.black54,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.close,
                                    color: Colors.white,
                                    size: 16,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 12),

                      // Notes Field
                      Text(
                        'Notes (Optional)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: mainText,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: notesController,
                        enabled: !isSubmitting,
                        maxLines: 2,
                        decoration: InputDecoration(
                          hintText: 'e.g. Deposited day-end cash at BOC CDM',
                          filled: true,
                          fillColor: inputBg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                        ),
                      ),

                      if (inlineError != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.roseDanger.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: AppColors.roseDanger.withValues(
                                alpha: 0.4,
                              ),
                            ),
                          ),
                          child: Text(
                            inlineError!,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.roseDanger,
                            ),
                          ),
                        ),
                      ],

                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: isSubmitting || currentAccounts.isEmpty
                              ? null
                              : submitTransfer,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryOrange,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: isSubmitting
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.account_balance_rounded),
                          label: Text(
                            isSubmitting
                                ? 'Transferring...'
                                : (isBeforeSettlementSubmit
                                      ? 'Transfer & Continue to Submit'
                                      : 'Confirm Transfer to Bank'),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      if (isBeforeSettlementSubmit) ...[
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: isSubmitting
                                ? null
                                : () => Navigator.pop(
                                    ctx,
                                    _CashTransferSheetOutcome.skipped,
                                  ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: mainText,
                              side: BorderSide(color: borderColor),
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.skip_next_rounded, size: 19),
                            label: const Text(
                              'Skip & Submit Settlement',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    Future<void>.delayed(const Duration(milliseconds: 600), () {
      amountController.dispose();
      refController.dispose();
      notesController.dispose();
    });

    return result ?? _CashTransferSheetOutcome.cancelled;
  }

  double _computeDepositedToBank(Map<String, dynamic> data) {
    if (data['total_cash_deposited_to_bank'] != null) {
      return _parseDouble(data['total_cash_deposited_to_bank']);
    }
    final deposits = ((data['bank_deposits'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e));
    return deposits
        .where((d) => d['status']?.toString().toUpperCase() != 'REJECTED')
        .fold<double>(0.0, (sum, d) => sum + _parseDouble(d['amount']));
  }

  double _computeRemainingCashInHand(Map<String, dynamic> data) {
    if (data['remaining_cash_in_hand'] != null) {
      return _parseDouble(data['remaining_cash_in_hand']);
    }
    final totalCash =
        _parseDouble(data['total_cash_collected']) +
        _parseDouble(data['total_credit_collected']);
    return (totalCash - _computeDepositedToBank(data)).clamp(
      0.0,
      double.infinity,
    );
  }

  Future<void> _handleSubmitSettlementPressed() async {
    if (_isLoading || _settlementData == null) return;
    final rawStatus = _settlementData?['status']?.toString().toUpperCase();
    if (rawStatus == 'APPROVED') return;

    final remainingCash = _computeRemainingCashInHand(_settlementData!);
    final dateStr = _settlementData?['date']?.toString() ?? _selectedDateStr;

    if (remainingCash > 0) {
      final outcome = await _showTransferCashToBankModal(
        remainingCashInHand: remainingCash,
        dateStr: dateStr,
        isBeforeSettlementSubmit: true,
      );
      if (!mounted || outcome == _CashTransferSheetOutcome.cancelled) {
        return;
      }
    }

    if (!mounted || _settlementData == null) return;
    await _showSubmitSettlementConfirmDialog();
  }

  Future<void> _showSubmitSettlementConfirmDialog() async {
    final data = _settlementData;
    if (data == null || !mounted) return;

    final dateStr = data['date']?.toString() ?? _selectedDateStr;
    final shopsVisited = (data['shops_visited_count'] as int?) ?? 0;
    final totalSalesValue = _parseDouble(data['total_sales_value']);
    final cashCollected = _parseDouble(data['total_cash_collected']);
    final chequesCollected = _parseDouble(data['total_cheques_collected']);
    final onlineCollected = _parseDouble(data['total_online_collected']);
    final creditIssued = _parseDouble(data['total_credit_issued']);
    final endingCredit = _parseDouble(data['ending_shop_credit']);
    final itemsMatrix = (data['items_matrix'] as List?) ?? [];
    final depositedToBank = _computeDepositedToBank(data);
    final remainingCashInHand = _computeRemainingCashInHand(data);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Submit Settlement Sheet'),
        content: Text(
          'Submit settlement sheet for $dateStr?\n\n'
          '• Total Sales: LKR ${totalSalesValue.toStringAsFixed(2)}\n'
          '• Cash Deposited to Bank: LKR ${depositedToBank.toStringAsFixed(2)}\n'
          '• Remaining Cash in Hand: LKR ${remainingCashInHand.toStringAsFixed(2)}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryOrange,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              await _submitDailySettlementSheet(
                totalSalesValue,
                cashCollected,
                chequesCollected,
                onlineCollected,
                creditIssued,
                endingCredit,
                shopsVisited,
                dateStr,
                itemsMatrix,
              );
            },
            child: const Text(
              'Confirm & Submit',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmRemoveDeposit(Map<String, dynamic> deposit) async {
    final depositId = _parseInt(deposit['id']);
    if (depositId <= 0) return;
    final amount = _parseDouble(deposit['amount']);
    final bankName = (deposit['bank_account'] is Map)
        ? (deposit['bank_account']['bank_name']?.toString() ?? 'Bank')
        : 'Bank';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Remove Cash Deposit'),
        content: Text(
          'Remove deposit of LKR ${amount.toStringAsFixed(2)} to $bankName and restore it back to Cash in Hand?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.roseDanger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await context.read<SalesProvider>().deleteCashDeposit(depositId);
      if (!mounted) return;
      AppSnackBar.showSuccess(
        context,
        title: 'Deposit Removed',
        message: 'LKR ${amount.toStringAsFixed(2)} restored to Cash in Hand.',
      );
      await _fetchSettlementData();
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(
        context,
        title: 'Cannot Remove Deposit',
        message: e.toString().replaceFirst('Exception: ', ''),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mainText = isDark ? AppColors.darkTextMain : AppColors.lightTextMain;
    final subText = isDark ? AppColors.darkTextSub : AppColors.lightTextSub;

    final dateStr = _settlementData?['date']?.toString() ?? _selectedDateStr;
    final unsubmittedPastDates =
        ((_settlementData?['unsubmitted_past_dates'] as List?) ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
    final double totalSalesValue = _parseDouble(
      _settlementData?['total_sales_value'],
    );
    final double cashCollected = _parseDouble(
      _settlementData?['total_cash_collected'],
    );
    final double chequesCollected = _parseDouble(
      _settlementData?['total_cheques_collected'],
    );
    final double onlineCollected = _parseDouble(
      _settlementData?['total_online_collected'],
    );
    final double creditIssued = _parseDouble(
      _settlementData?['total_credit_issued'],
    );
    final double endingCredit = _parseDouble(
      _settlementData?['ending_shop_credit'],
    );
    final itemsMatrix = (_settlementData?['items_matrix'] as List?) ?? [];
    final creditCollected = _parseDouble(
      _settlementData?['total_credit_collected'],
    );
    final creditChequesCollected = _parseDouble(
      _settlementData?['credit_cheques_collected'],
    );
    final creditOnlineCollected = _parseDouble(
      _settlementData?['credit_online_collected'],
    );
    final bankDeposits = ((_settlementData?['bank_deposits'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    final double totalCashAvailable = cashCollected + creditCollected;
    final double depositedToBank =
        _settlementData?['total_cash_deposited_to_bank'] != null
        ? _parseDouble(_settlementData?['total_cash_deposited_to_bank'])
        : bankDeposits
              .where(
                (d) => d['status']?.toString().toUpperCase() != 'REJECTED',
              )
              .fold<double>(0.0, (sum, d) => sum + _parseDouble(d['amount']));
    final double remainingCashInHand =
        _settlementData?['remaining_cash_in_hand'] != null
        ? _parseDouble(_settlementData?['remaining_cash_in_hand'])
        : (totalCashAvailable - depositedToBank).clamp(0.0, double.infinity);

    final rawStatus = _settlementData?['status']?.toString().toUpperCase();
    final isApproved = rawStatus == 'APPROVED';
    final isSubmittedOrSaved =
        _settlementData?['is_saved'] == true ||
        rawStatus == 'SUBMITTED' ||
        rawStatus == 'APPROVED';
    final String statusBadgeText = rawStatus == 'APPROVED'
        ? 'APPROVED'
        : (rawStatus == 'REJECTED'
              ? 'REVISION NEEDED'
              : (isSubmittedOrSaved ? 'SUBMITTED' : 'Pre-Balanced Draft'));
    final Color statusBadgeColor = rawStatus == 'APPROVED' || isSubmittedOrSaved
        ? AppColors.emeraldSuccess
        : (rawStatus == 'REJECTED'
              ? AppColors.roseDanger
              : AppColors.primaryOrange);

    final double totalCollected =
        cashCollected + creditCollected + chequesCollected + onlineCollected;

    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(60),
        child: OtherScreenHeader(
          title: 'DSR Daily Settlement Sheet',
          isDarkMode: isDark,
          isKeepTheme: false,
          onToggleTheme: () {},
        ),
      ),
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _fetchSettlementData,
          color: AppColors.primaryOrange,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // DSR Daily Settlement Sheet Banner with Date Picker
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.darkCard : AppColors.lightCard,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: !_isViewingToday
                          ? AppColors.amberWarning.withValues(alpha: 0.7)
                          : (isDark
                                ? AppColors.darkBorder
                                : AppColors.lightBorder),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            onPressed: _isLoading
                                ? null
                                : () => _selectDate(
                                    _selectedDate.subtract(
                                      const Duration(days: 1),
                                    ),
                                  ),
                            icon: const Icon(Icons.chevron_left_rounded),
                            tooltip: 'Previous Day',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                          ),
                          Expanded(
                            child: InkWell(
                              onTap: _isLoading ? null : _pickDateFromCalendar,
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.primaryOrange.withValues(
                                    alpha: 0.1,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: AppColors.primaryOrange.withValues(
                                      alpha: 0.35,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(
                                      Icons.calendar_month_outlined,
                                      size: 16,
                                      color: AppColors.primaryOrange,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        dateStr,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.primaryOrange,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    const Icon(
                                      Icons.arrow_drop_down,
                                      size: 18,
                                      color: AppColors.primaryOrange,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: (_isLoading || _isViewingToday)
                                ? null
                                : () => _selectDate(
                                    _selectedDate.add(const Duration(days: 1)),
                                  ),
                            icon: const Icon(Icons.chevron_right_rounded),
                            tooltip: 'Next Day',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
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
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: statusBadgeColor.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: statusBadgeColor.withValues(alpha: 0.5),
                              ),
                            ),
                            child: Text(
                              statusBadgeText,
                              style: TextStyle(
                                color: statusBadgeColor,
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          if (!_isViewingToday) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.amberWarning.withValues(
                                  alpha: 0.16,
                                ),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'PAST DATE',
                                style: TextStyle(
                                  color: AppColors.amberWarning,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: _isLoading
                                  ? null
                                  : () => _selectDate(_todayDate),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.cyanAccent.withValues(
                                    alpha: 0.15,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Text(
                                  'Back to Today',
                                  style: TextStyle(
                                    color: AppColors.cyanAccent,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),

                if (unsubmittedPastDates.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: AppColors.roseDanger.withValues(alpha: 0.11),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.roseDanger.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              color: AppColors.roseDanger,
                              size: 19,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Unsubmitted Previous ${unsubmittedPastDates.length == 1 ? 'Day' : 'Days'} (${unsubmittedPastDates.length})',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.roseDanger,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Tap a date below to open and submit its missed settlement sheet so those sales and collections can be approved.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: subText,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: unsubmittedPastDates.map((entry) {
                            final missedDateStr =
                                entry['date']?.toString() ?? '';
                            final missedStatus =
                                entry['status']?.toString().toUpperCase() ??
                                'MISSING';
                            final isSelectedMissed =
                                missedDateStr == _selectedDateStr;
                            final salesCount = _parseInt(entry['sales_count']);
                            final statusTag = missedStatus == 'REJECTED'
                                ? 'Revision'
                                : 'Missed';
                            final label = salesCount > 0
                                ? '$missedDateStr • $statusTag ($salesCount)'
                                : '$missedDateStr • $statusTag';

                            return InkWell(
                              onTap: () {
                                final parsed = DateTime.tryParse(missedDateStr);
                                if (parsed != null) {
                                  _selectDate(parsed);
                                }
                              },
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: isSelectedMissed
                                      ? AppColors.roseDanger
                                      : (isDark
                                            ? AppColors.darkCard
                                            : Colors.white),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: AppColors.roseDanger.withValues(
                                      alpha: 0.7,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                    color: isSelectedMissed
                                        ? Colors.white
                                        : AppColors.roseDanger,
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),

                if (_isLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primaryOrange,
                      ),
                    ),
                  )
                else ...[
                  Text(
                    _isViewingToday
                        ? '1. Product Sales Matrix Today'
                        : '1. Product Sales Matrix ($dateStr)',
                    style: const TextStyle(
                      fontSize: 15,
                      color: AppColors.primaryOrange,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.darkCard : AppColors.lightCard,
                      borderRadius: BorderRadius.circular(0),
                    ),
                    child: Column(
                      children: [
                        const Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              flex: 3,
                              child: Text(
                                'ITEM NAME',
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
                                'SOLD QTY',
                                textAlign: TextAlign.center,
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
                                'REVENUE',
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
                        if (itemsMatrix.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12.0),
                            child: Text(
                              'No product sales recorded today.',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.darkTextSub,
                              ),
                            ),
                          )
                        else
                          ...itemsMatrix.map((item) {
                            final String name = item['name'] ?? 'Item';
                            final int soldQty =
                                (item['sold_qty'] as num?)?.toInt() ?? 0;
                            final double rev = _parseDouble(
                              item['total_revenue'],
                            );
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8.0),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: Text(
                                      name,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: mainText,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      '$soldQty',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.roseDanger,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      'LKR ${rev.toStringAsFixed(2)}',
                                      textAlign: TextAlign.end,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.emeraldSuccess,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // 2. Daily Collection Ledger
                  const Text(
                    '2. Daily Collections',
                    style: TextStyle(
                      fontSize: 15,
                      color: AppColors.cyanAccent,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.darkCard : AppColors.lightCard,
                      borderRadius: BorderRadius.circular(0),
                    ),
                    child: Column(
                      children: [
                        _buildCashRow(
                          'Cash Sales Collections',
                          'LKR ${cashCollected.toStringAsFixed(2)}',
                          isDark,
                        ),
                        if (creditCollected > 0) ...[
                          const SizedBox(height: 8),
                          _buildCashRow(
                            'Credit Collections (Cash)',
                            'LKR ${creditCollected.toStringAsFixed(2)}',
                            isDark,
                          ),
                        ],
                        const SizedBox(height: 8),
                        _buildCashRow(
                          'Cheque Collections',
                          'LKR ${chequesCollected.toStringAsFixed(2)}',
                          isDark,
                          subtitle: creditChequesCollected > 0
                              ? 'Includes Credit LKR ${creditChequesCollected.toStringAsFixed(2)}'
                              : null,
                        ),
                        const SizedBox(height: 8),
                        _buildCashRow(
                          creditOnlineCollected > 0
                              ? 'Online / Bank Collections'
                              : 'Online / Card Collections',
                          'LKR ${onlineCollected.toStringAsFixed(2)}',
                          isDark,
                          subtitle: creditOnlineCollected > 0
                              ? 'Includes Credit LKR ${creditOnlineCollected.toStringAsFixed(2)}'
                              : null,
                        ),
                        const Divider(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                _isViewingToday
                                    ? 'TOTAL PAYMENTS TODAY:'
                                    : 'TOTAL PAYMENTS ($dateStr):',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.emeraldSuccess,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'LKR ${totalCollected.toStringAsFixed(2)}',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppColors.emeraldSuccess,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // 3. Cash in Hand & Bank Deposit Transfer
                  const Text(
                    '3. Cash in Hand & Bank Deposit',
                    style: TextStyle(
                      fontSize: 15,
                      color: AppColors.amberWarning,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.darkCard : AppColors.lightCard,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.amberWarning.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildReconRow(
                          'Total Cash Collected Today:',
                          'LKR ${totalCashAvailable.toStringAsFixed(2)}',
                          isDark,
                          mainText,
                        ),
                        const SizedBox(height: 8),
                        _buildReconRow(
                          'Transferred / Deposited to Bank (-):',
                          '-LKR ${depositedToBank.toStringAsFixed(2)}',
                          isDark,
                          AppColors.amberWarning,
                        ),
                        const Divider(height: 20),
                        _buildReconRow(
                          'REMAINING CASH IN HAND:',
                          'LKR ${remainingCashInHand.toStringAsFixed(2)}',
                          isDark,
                          AppColors.emeraldSuccess,
                          isBold: true,
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed:
                                (_settlementData == null ||
                                    isApproved ||
                                    remainingCashInHand <= 0)
                                ? null
                                : () => _showTransferCashToBankModal(
                                    remainingCashInHand: remainingCashInHand,
                                    dateStr: dateStr,
                                  ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.cyanAccent,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: isDark
                                  ? AppColors.darkInput
                                  : AppColors.lightInput,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: const Icon(
                              Icons.account_balance_rounded,
                              size: 18,
                            ),
                            label: const Text(
                              'Transfer Cash in Hand to Bank',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        if (isApproved) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Settlement approved — cash deposits are locked.',
                            style: TextStyle(fontSize: 11, color: subText),
                          ),
                        ] else if (remainingCashInHand <= 0 &&
                            totalCashAvailable > 0) ...[
                          const SizedBox(height: 8),
                          const Row(
                            children: [
                              Icon(
                                Icons.check_circle_rounded,
                                size: 15,
                                color: AppColors.emeraldSuccess,
                              ),
                              SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'All collected cash today has been deposited to bank.',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.emeraldSuccess,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (bankDeposits.isNotEmpty) ...[
                          const Divider(height: 22),
                          Text(
                            'TODAY\'S BANK DEPOSITS (${bankDeposits.length})',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: subText,
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...bankDeposits.map((deposit) {
                            final bankMap = deposit['bank_account'] is Map
                                ? Map<String, dynamic>.from(
                                    deposit['bank_account'] as Map,
                                  )
                                : null;
                            final bankName =
                                bankMap?['bank_name']?.toString() ?? 'Bank';
                            final accountNo =
                                bankMap?['account_number']?.toString() ?? '';
                            final amt = _parseDouble(deposit['amount']);
                            final ref =
                                deposit['slip_reference']?.toString() ?? '';
                            final status =
                                deposit['status']?.toString().toUpperCase() ??
                                'CONFIRMED';
                            final hasSlip =
                                (deposit['deposit_slip_url']
                                        ?.toString()
                                        .isNotEmpty ??
                                    false) ||
                                (deposit['deposit_slip_image']
                                        ?.toString()
                                        .isNotEmpty ??
                                    false);
                            final canRemove =
                                !isApproved &&
                                status != 'VERIFIED' &&
                                status != 'REJECTED';
                            final statusColor = _depositStatusColor(status);

                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? AppColors.darkInput
                                    : AppColors.lightInput,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: statusColor.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: AppColors.amberWarning.withValues(
                                        alpha: 0.14,
                                      ),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Icon(
                                      Icons.account_balance_wallet_rounded,
                                      color: AppColors.amberWarning,
                                      size: 18,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                accountNo.isNotEmpty
                                                    ? '$bankName ($accountNo)'
                                                    : bankName,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.bold,
                                                  color: mainText,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              'LKR ${amt.toStringAsFixed(2)}',
                                              style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w800,
                                                color: AppColors.amberWarning,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 4,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 7,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: statusColor.withValues(
                                                  alpha: 0.15,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                _depositStatusLabel(status),
                                                style: TextStyle(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.bold,
                                                  color: statusColor,
                                                ),
                                              ),
                                            ),
                                            if (ref.isNotEmpty)
                                              Text(
                                                'Ref: $ref',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  color: subText,
                                                ),
                                              ),
                                            if (hasSlip)
                                              const Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    Icons.attachment_rounded,
                                                    size: 12,
                                                    color: AppColors.cyanAccent,
                                                  ),
                                                  SizedBox(width: 2),
                                                  Text(
                                                    'Slip attached',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      color:
                                                          AppColors.cyanAccent,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (canRemove) ...[
                                    const SizedBox(width: 4),
                                    IconButton(
                                      tooltip: 'Remove deposit',
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        color: AppColors.roseDanger,
                                        size: 19,
                                      ),
                                      onPressed: () =>
                                          _confirmRemoveDeposit(deposit),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          }),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // 4. Shop Credit Reconciliation
                  const Text(
                    '4. Shop Credit',
                    style: TextStyle(
                      fontSize: 15,
                      color: AppColors.purpleAccent,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.darkCard : AppColors.lightCard,
                      borderRadius: BorderRadius.circular(0),
                    ),
                    child: Column(
                      children: [
                        _buildReconRow(
                          _isViewingToday
                              ? 'Today Sales Revenue:'
                              : 'Sales Revenue ($dateStr):',
                          'LKR ${totalSalesValue.toStringAsFixed(2)}',
                          isDark,
                          mainText,
                        ),
                        const SizedBox(height: 8),
                        _buildReconRow(
                          _isViewingToday
                              ? 'Today Credit Issued (+):'
                              : 'Credit Issued ($dateStr) (+):',
                          '+LKR ${creditIssued.toStringAsFixed(2)}',
                          isDark,
                          AppColors.primaryOrange,
                        ),
                        const SizedBox(height: 8),
                        _buildReconRow(
                          _isViewingToday
                              ? 'Today Payments Collected (-):'
                              : 'Payments Collected ($dateStr) (-):',
                          '-LKR ${totalCollected.toStringAsFixed(2)}',
                          isDark,
                          AppColors.emeraldSuccess,
                        ),
                        const Divider(height: 20),
                        _buildReconRow(
                          'TOTAL CREDIT BALANCE:',
                          'LKR ${endingCredit.toStringAsFixed(2)}',
                          isDark,
                          AppColors.purpleAccent,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.all(16),
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) =>
                            const DailySettlementHistoryScreen(),
                      ),
                    );
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primaryOrange,
                    side: const BorderSide(color: AppColors.primaryOrange),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.history, size: 18),
                  label: const Text(
                    'View Previous Settlements & Status',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _isLoading || _settlementData == null || isApproved
                      ? null
                      : _handleSubmitSettlementPressed,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryOrange,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: Icon(
                    isApproved ? Icons.verified_rounded : Icons.send,
                    color: Colors.white,
                  ),
                  label: Text(
                    isApproved
                        ? 'Settlement Approved ($dateStr)'
                        : (_isViewingToday
                              ? 'Submit Settlement Sheet to Agent'
                              : 'Submit Missed Sheet ($dateStr)'),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submitDailySettlementSheet(
    double totalSalesValue,
    double cashCollected,
    double chequesCollected,
    double onlineCollected,
    double creditIssued,
    double endingCredit,
    int shopsVisited,
    String dateStr,
    List<dynamic> itemsMatrix,
  ) async {
    final salesProvider = Provider.of<SalesProvider>(context, listen: false);
    try {
      final payload = <String, dynamic>{
        'date': dateStr,
        'shops_visited_count': shopsVisited,
        'total_sales_value': totalSalesValue,
        'total_cash_collected': cashCollected,
        'total_cheques_collected': chequesCollected,
        'total_online_collected': onlineCollected,
        'total_credit_issued': creditIssued,
        'ending_shop_credit': endingCredit,
        'items': itemsMatrix,
      };

      final result = await salesProvider.submitDailySettlement(payload);
      if (result != null && mounted) {
        AppSnackBar.showSuccess(
          context,
          title: 'Settlement Submitted',
          message: 'Settlement sheet for $dateStr submitted to Agent!',
        );
        await _fetchSettlementData();
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          title: 'Settlement Error',
          message: 'Failed to save settlement sheet: $e',
        );
      }
    }
  }

  Widget _buildCashRow(
    String title,
    String amount,
    bool isDark, {
    String? subtitle,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  color: isDark ? AppColors.darkTextSub : AppColors.lightTextSub,
                ),
              ),
              if (subtitle != null && subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.cyanAccent,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          amount,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: AppColors.emeraldSuccess,
          ),
        ),
      ],
    );
  }

  Widget _buildReconRow(
    String title,
    String amount,
    bool isDark,
    Color color, {
    bool isBold = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
              color: isDark ? AppColors.darkTextSub : AppColors.lightTextSub,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          amount,
          style: TextStyle(
            fontSize: isBold ? 15 : 13,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }
}
