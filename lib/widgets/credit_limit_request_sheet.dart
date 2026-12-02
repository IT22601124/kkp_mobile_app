import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/credit_limit_request_model.dart';
import '../models/shop_model.dart';
import '../provider/shop_provider.dart';
import '../theme/app_theme.dart';
import 'app_snack_bar.dart';

/// Opens a bottom sheet allowing the sales rep to request a shop credit limit
/// change for Admin approval.
Future<bool> showCreditLimitRequestSheet(
  BuildContext context,
  ShopModel shop,
) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: isDark ? AppColors.darkCard : AppColors.lightCard,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _CreditLimitRequestFormSheet(shop: shop),
  );
  return result == true;
}

class _CreditLimitRequestFormSheet extends StatefulWidget {
  final ShopModel shop;

  const _CreditLimitRequestFormSheet({required this.shop});

  @override
  State<_CreditLimitRequestFormSheet> createState() =>
      _CreditLimitRequestFormSheetState();
}

class _CreditLimitRequestFormSheetState
    extends State<_CreditLimitRequestFormSheet> {
  final _amountController = TextEditingController();
  final _reasonController = TextEditingController();
  bool _isSubmitting = false;

  @override
  void dispose() {
    _amountController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    final parsed = double.tryParse(_amountController.text.trim());
    if (parsed == null || parsed < 0) {
      AppSnackBar.showError(
        context,
        title: 'Invalid Amount',
        message: 'Please enter a valid requested credit limit (LKR).',
      );
      return;
    }

    if ((parsed - widget.shop.creditLimit).abs() < 0.005) {
      AppSnackBar.showWarning(
        context,
        title: 'No Change',
        message:
            'Requested credit limit must be different from the current limit.',
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      await context.read<ShopProvider>().requestCreditLimitChange(
        shopId: widget.shop.id,
        requestedCreditLimit: parsed,
        reason: _reasonController.text.trim(),
      );
      if (mounted) {
        Navigator.pop(context, true);
        AppSnackBar.showSuccess(
          context,
          title: 'Request Submitted',
          message:
              'Credit limit request (LKR ${parsed.toStringAsFixed(2)}) sent to Admin for approval.',
        );
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          title: 'Request Failed',
          message: e.toString().replaceAll('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final subText = isDark ? AppColors.darkTextSub : AppColors.lightTextSub;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, bottomInset + 20),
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
                  color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.amberWarning.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.verified_user_outlined,
                    color: AppColors.amberWarning,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Request Credit Limit Change',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        widget.shop.shopName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: subText),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context, false),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkInput : AppColors.lightInput,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Current Limit',
                          style: TextStyle(fontSize: 11, color: subText),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'LKR ${widget.shop.creditLimit.toStringAsFixed(2)}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primaryOrange,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 30,
                    color: isDark
                        ? AppColors.darkBorder
                        : AppColors.lightBorder,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Current Credit Due',
                          style: TextStyle(fontSize: 11, color: subText),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'LKR ${widget.shop.currentCreditBalance.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: widget.shop.currentCreditBalance > 0
                                ? AppColors.roseDanger
                                : AppColors.emeraldSuccess,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Requested Credit Limit (LKR)',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                hintText: 'e.g. 50000',
                prefixText: 'LKR ',
                filled: true,
                fillColor: isDark ? AppColors.darkInput : AppColors.lightInput,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Reason for Request (Optional)',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _reasonController,
              maxLines: 3,
              decoration: InputDecoration(
                hintText:
                    'e.g. Regular buyer with strong weekly order volume...',
                filled: true,
                fillColor: isDark ? AppColors.darkInput : AppColors.lightInput,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(
                  Icons.info_outline,
                  size: 15,
                  color: AppColors.amberWarning,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'The shop credit limit will update automatically once Admin accepts this request.',
                    style: TextStyle(fontSize: 11.5, color: subText),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _isSubmitting ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryOrange,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: _isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.send_rounded, size: 18),
                label: Text(
                  _isSubmitting
                      ? 'Submitting Request...'
                      : 'Submit Request to Admin',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens a bottom sheet showing the sales rep's submitted credit limit
/// requests and their admin approval status.
Future<void> showMyCreditLimitRequestsSheet(BuildContext context) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final shopProvider = context.read<ShopProvider>();
  shopProvider.getCreditLimitRequests();

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: isDark ? AppColors.darkCard : AppColors.lightCard,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => const _MyCreditLimitRequestsSheet(),
  );
}

class _MyCreditLimitRequestsSheet extends StatelessWidget {
  const _MyCreditLimitRequestsSheet();

  String _formatDate(DateTime? dt) {
    if (dt == null) return '';
    final d = dt.day.toString().padLeft(2, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$d/$mo $h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final subText = isDark ? AppColors.darkTextSub : AppColors.lightTextSub;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Consumer<ShopProvider>(
            builder: (context, provider, _) {
              final List<CreditLimitRequestModel> requests =
                  provider.creditLimitRequests;

              return Column(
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
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'My Credit Limit Requests',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.refresh_rounded,
                          color: AppColors.cyanAccent,
                        ),
                        onPressed: () => provider.getCreditLimitRequests(),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  Text(
                    'Track approval status for shop credit limit requests sent to Admin.',
                    style: TextStyle(fontSize: 12, color: subText),
                  ),
                  const SizedBox(height: 14),
                  if (provider.isLoadingCreditLimitRequests && requests.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 36),
                      child: Center(
                        child: CircularProgressIndicator(
                          color: AppColors.primaryOrange,
                        ),
                      ),
                    )
                  else if (requests.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(26),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppColors.darkInput
                            : AppColors.lightInput,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isDark
                              ? AppColors.darkBorder
                              : AppColors.lightBorder,
                        ),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            Icons.verified_user_outlined,
                            size: 40,
                            color: subText,
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'No Credit Limit Requests Yet',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Open any shop and tap "Request Credit Limit" to submit a request for admin approval.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, color: subText),
                          ),
                        ],
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: requests.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, idx) {
                          final req = requests[idx];
                          final statusColor = switch (req.status) {
                            'APPROVED' => AppColors.emeraldSuccess,
                            'REJECTED' => AppColors.roseDanger,
                            _ => AppColors.amberWarning,
                          };

                          return Container(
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
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        req.shopName,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.bold,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: statusColor.withValues(
                                          alpha: 0.16,
                                        ),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        req.status,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: statusColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'LKR ${req.currentCreditLimit.toStringAsFixed(0)}  →  LKR ${req.requestedCreditLimit.toStringAsFixed(0)}'
                                  '${req.status == 'APPROVED' && req.approvedCreditLimit != null ? '  (Approved: LKR ${req.approvedCreditLimit!.toStringAsFixed(0)})' : ''}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: statusColor,
                                  ),
                                ),
                                if (req.reason.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    'Reason: ${req.reason}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: subText,
                                    ),
                                  ),
                                ],
                                if (req.reviewNotes.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    'Admin Note: ${req.reviewNotes}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: statusColor,
                                    ),
                                  ),
                                ],
                                if (req.createdAt != null) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    'Submitted ${_formatDate(req.createdAt)}',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: subText,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
