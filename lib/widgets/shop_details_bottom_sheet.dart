import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/shop_model.dart';
import '../provider/shop_provider.dart';
import '../theme/app_theme.dart';
import 'app_snack_bar.dart';
import 'credit_limit_request_sheet.dart';
import 'register_shop_bottom_sheet.dart';

Future<void> openShopGoogleMapsDirections(
  BuildContext context,
  ShopModel shop,
) async {
  final hasCoordinates = shop.latitude != 0.0 || shop.longitude != 0.0;
  final trimmedAddress = shop.address.trim();

  if (!hasCoordinates && trimmedAddress.isEmpty) {
    if (context.mounted) {
      AppSnackBar.showError(
        context,
        title: 'Location Unavailable',
        message: 'No GPS coordinates or address available for this shop.',
      );
    }
    return;
  }

  final destination = hasCoordinates
      ? '${shop.latitude},${shop.longitude}'
      : trimmedAddress;

  final googleMapsWebUri = Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'destination': destination,
    'travelmode': 'driving',
  });

  try {
    bool launched = false;

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final iosGoogleMapsUri = Uri.parse(
        'comgooglemaps://?daddr=${Uri.encodeComponent(destination)}&directionsmode=driving',
      );
      if (await canLaunchUrl(iosGoogleMapsUri)) {
        launched = await launchUrl(
          iosGoogleMapsUri,
          mode: LaunchMode.externalApplication,
        );
      }
    }

    if (!launched) {
      launched = await launchUrl(
        googleMapsWebUri,
        mode: LaunchMode.externalApplication,
      );
    }

    if (!launched) {
      launched = await launchUrl(
        googleMapsWebUri,
        mode: LaunchMode.platformDefault,
      );
    }

    if (!launched && context.mounted) {
      AppSnackBar.showError(
        context,
        title: 'Unable to Open Maps',
        message: 'Could not open Google Maps on this device.',
      );
    }
  } catch (_) {
    if (context.mounted) {
      AppSnackBar.showError(
        context,
        title: 'Unable to Open Maps',
        message: 'Failed to launch Google Maps.',
      );
    }
  }
}

Future<void> _callShopPhone(BuildContext context, String phone) async {
  final cleaned = phone.trim();
  if (cleaned.isEmpty) return;
  final uri = Uri(scheme: 'tel', path: cleaned);
  try {
    final launched = await launchUrl(uri);
    if (!launched && context.mounted) {
      AppSnackBar.showError(
        context,
        title: 'Call Unavailable',
        message: 'Could not open the phone dialer.',
      );
    }
  } catch (_) {
    if (context.mounted) {
      AppSnackBar.showError(
        context,
        title: 'Call Failed',
        message: 'Could not start a phone call.',
      );
    }
  }
}

/// Shows a rich, live bottom sheet with shop details, credit limit status,
/// quick actions (Directions, Edit, Request Credit Limit), and contact info.
void showShopDetailsBottomSheet(BuildContext context, ShopModel initialShop) {
  final isDark = Theme.of(context).brightness == Brightness.dark;

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: isDark ? AppColors.darkCard : AppColors.lightCard,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return Consumer<ShopProvider>(
        builder: (context, shopProvider, _) {
          // Keep displayed shop data fresh if edited or credit request submitted
          ShopModel shop = initialShop;
          final idx = shopProvider.listShops.indexWhere(
            (s) => s.id == initialShop.id,
          );
          if (idx != -1) {
            shop = shopProvider.listShops[idx];
          }

          final double availableCredit =
              (shop.creditLimit - shop.currentCreditBalance).clamp(
                0.0,
                double.infinity,
              );

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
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
                    const SizedBox(height: 14),
                    // Header Row
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.primaryOrange.withValues(
                              alpha: 0.15,
                            ),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.storefront,
                            color: AppColors.primaryOrange,
                            size: 28,
                          ),
                        ),
                        const SizedBox(width: 12),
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
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.primaryOrange.withValues(
                                        alpha: 0.15,
                                      ),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      shop.shopCode.isNotEmpty
                                          ? shop.shopCode
                                          : 'SH-${shop.id}',
                                      style: const TextStyle(
                                        color: AppColors.primaryOrange,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.emeraldSuccess
                                          .withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      shop.status,
                                      style: const TextStyle(
                                        color: AppColors.emeraldSuccess,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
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
                    const Divider(height: 24),

                    // Financial Overview Cards
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.darkInput
                                  : AppColors.lightInput,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isDark
                                    ? AppColors.darkBorder
                                    : AppColors.lightBorder,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Credit Limit',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'LKR ${shop.creditLimit.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.primaryOrange,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Avail: LKR ${availableCredit.toStringAsFixed(0)}',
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
                        const SizedBox(width: 10),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.darkInput
                                  : AppColors.lightInput,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: shop.currentCreditBalance > 0
                                    ? AppColors.roseDanger.withValues(
                                        alpha: 0.4,
                                      )
                                    : (isDark
                                          ? AppColors.darkBorder
                                          : AppColors.lightBorder),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Outstanding Due',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'LKR ${shop.currentCreditBalance.toStringAsFixed(2)}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: shop.currentCreditBalance > 0
                                        ? AppColors.roseDanger
                                        : AppColors.emeraldSuccess,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  shop.hasPendingSettlementCredit
                                      ? 'Includes pending sheet activity'
                                      : (shop.currentCreditBalance > 0
                                            ? 'Credit balance due'
                                            : 'No pending due'),
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: shop.hasPendingSettlementCredit
                                        ? AppColors.amberWarning
                                        : (isDark
                                              ? AppColors.darkTextSub
                                              : AppColors.lightTextSub),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Credit Limit Request Status / Action
                    if (shop.hasPendingCreditLimitRequest)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.amberWarning.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppColors.amberWarning.withValues(
                              alpha: 0.45,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.hourglass_top_rounded,
                              size: 17,
                              color: AppColors.amberWarning,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Credit Limit Request Pending: LKR ${(shop.pendingRequestedCreditLimit ?? 0).toStringAsFixed(2)} (Awaiting Admin Approval)',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.amberWarning,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else if (shop.id > 0)
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            showCreditLimitRequestSheet(context, shop);
                          },
                          icon: const Icon(
                            Icons.request_quote_outlined,
                            size: 18,
                          ),
                          label: const Text(
                            'Request Credit Limit Change',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.primaryOrange,
                            side: const BorderSide(
                              color: AppColors.primaryOrange,
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),

                    // Shop Information Details List
                    const Text(
                      'Outlet Information',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppColors.amberWarning,
                      ),
                    ),
                    const SizedBox(height: 8),

                    _buildInfoTile(
                      Icons.person_outline,
                      'Owner Name',
                      shop.ownerName.isNotEmpty
                          ? shop.ownerName
                          : 'Not Specified',
                      isDark,
                    ),
                    _buildInfoTile(
                      Icons.phone_outlined,
                      'Contact Number',
                      shop.phone.isNotEmpty ? shop.phone : 'Not Specified',
                      isDark,
                      trailing: shop.phone.trim().isNotEmpty
                          ? IconButton(
                              onPressed: () =>
                                  _callShopPhone(context, shop.phone),
                              icon: const Icon(
                                Icons.call_rounded,
                                size: 18,
                                color: AppColors.emeraldSuccess,
                              ),
                              tooltip: 'Call shop',
                              visualDensity: VisualDensity.compact,
                            )
                          : null,
                    ),
                    _buildInfoTile(
                      Icons.location_on_outlined,
                      'Address',
                      shop.address.isNotEmpty ? shop.address : 'Not Specified',
                      isDark,
                    ),
                    _buildInfoTile(
                      Icons.alt_route,
                      'Assigned Route',
                      'Route #${shop.routeId}',
                      isDark,
                    ),
                    if (shop.latitude != 0.0 || shop.longitude != 0.0)
                      _buildInfoTile(
                        Icons.my_location,
                        'GPS Coordinates',
                        'Lat: ${shop.latitude.toStringAsFixed(5)}, Lng: ${shop.longitude.toStringAsFixed(5)}',
                        isDark,
                      ),

                    const SizedBox(height: 18),

                    // Action Buttons
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              openShopGoogleMapsDirections(context, shop);
                            },
                            icon: const Icon(Icons.directions, size: 18),
                            label: const Text('Directions'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.cyanAccent,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              RegisterShopBottomSheet.show(
                                context,
                                shopToEdit: shop,
                              );
                            },
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: const Text('Edit'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.primaryOrange,
                              side: const BorderSide(
                                color: AppColors.primaryOrange,
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.check, size: 18),
                            label: const Text('Close'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primaryOrange,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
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
      );
    },
  );
}

Widget _buildInfoTile(
  IconData icon,
  String label,
  String value,
  bool isDark, {
  Widget? trailing,
}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 10.0),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AppColors.primaryOrange),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: isDark ? AppColors.darkTextSub : AppColors.lightTextSub,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: isDark
                      ? AppColors.darkTextMain
                      : AppColors.lightTextMain,
                ),
              ),
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
}
