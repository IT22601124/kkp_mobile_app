import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/shop_model.dart';
import '../provider/auth_provider.dart';
import '../provider/shop_provider.dart';
import '../theme/app_theme.dart';
import 'package:kkp_rep_mobile_app/widgets/app_snack_bar.dart';
import '../widgets/all_shops_map_screen.dart';
import '../widgets/credit_limit_request_sheet.dart';
import '../widgets/location_status_chip.dart';
import '../widgets/register_shop_bottom_sheet.dart';

class AllShopsScreen extends StatefulWidget {
  const AllShopsScreen({super.key});

  @override
  State<AllShopsScreen> createState() => _AllShopsScreenState();
}

class _AllShopsScreenState extends State<AllShopsScreen> {
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchShops();
    });
  }

  Future<void> _fetchShops() async {
    final authProvider = context.read<AuthProvider>();
    final shopProvider = context.read<ShopProvider>();
    int? routeId = authProvider.user?.repProfile?.assignedRouteId;
    try {
      await shopProvider.getShopsByRoute(routeId: routeId);
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          title: 'No Route Assigned',
          message: 'You are not assigned to a route, please contact admin',
        );
      }
    }
  }

  void _deleteShop(int id, String name) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Shop'),
        content: Text('Are you sure you want to delete "$name"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.roseDanger),
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final success = await context.read<ShopProvider>().deleteShop(id);
      if (mounted) {
        if (success) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Shop "$name" deleted successfully'), backgroundColor: AppColors.emeraldSuccess),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Failed to delete shop'), backgroundColor: AppColors.roseDanger),
          );
        }
      }
    }
  }

  Future<void> _openGoogleMapsDirections(ShopModel shop) async {
    final hasCoordinates = shop.latitude != 0.0 || shop.longitude != 0.0;
    final trimmedAddress = shop.address.trim();

    if (!hasCoordinates && trimmedAddress.isEmpty) {
      if (mounted) {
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

    final googleMapsWebUri = Uri.https(
      'www.google.com',
      '/maps/dir/',
      {
        'api': '1',
        'destination': destination,
        'travelmode': 'driving',
      },
    );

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

      if (!launched && mounted) {
        AppSnackBar.showError(
          context,
          title: 'Unable to Open Maps',
          message: 'Could not open Google Maps on this device.',
        );
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          title: 'Unable to Open Maps',
          message: 'Failed to launch Google Maps.',
        );
      }
    }
  }

  void _showShopDetailsModal(ShopModel shop) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.darkCard : AppColors.lightCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header Row
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.primaryOrange.withOpacity(0.15),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.storefront, color: AppColors.primaryOrange, size: 28),
                    ),
                    const SizedBox(width: 12),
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
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.primaryOrange.withOpacity(0.15),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  shop.shopCode,
                                  style: const TextStyle(
                                    color: AppColors.primaryOrange,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.emeraldSuccess.withOpacity(0.15),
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
                          color: isDark ? AppColors.darkInput : AppColors.lightInput,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Credit Limit', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 4),
                            Text(
                              'LKR ${shop.creditLimit.toStringAsFixed(2)}',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.primaryOrange),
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
                          color: isDark ? AppColors.darkInput : AppColors.lightInput,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: shop.currentCreditBalance > 0 ? AppColors.roseDanger.withOpacity(0.4) : (isDark ? AppColors.darkBorder : AppColors.lightBorder)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Outstanding Due', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 4),
                            Text(
                              'LKR ${shop.currentCreditBalance.toStringAsFixed(2)}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: shop.currentCreditBalance > 0 ? AppColors.roseDanger : AppColors.emeraldSuccess,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                if (shop.hasPendingCreditLimitRequest)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.amberWarning.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppColors.amberWarning.withValues(alpha: 0.45),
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
                        side: const BorderSide(color: AppColors.primaryOrange),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),

                // Shop Information Details List
                const Text('Outlet Information', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.amberWarning)),
                const SizedBox(height: 8),

                _buildInfoTile(Icons.person_outline, 'Owner Name', shop.ownerName.isNotEmpty ? shop.ownerName : 'Not Specified', isDark),
                _buildInfoTile(Icons.phone_outlined, 'Contact Number', shop.phone.isNotEmpty ? shop.phone : 'Not Specified', isDark),
                _buildInfoTile(Icons.location_on_outlined, 'Address', shop.address.isNotEmpty ? shop.address : 'Not Specified', isDark),
                _buildInfoTile(Icons.alt_route, 'Assigned Route', 'Route #${shop.routeId}', isDark),
                
                if (shop.latitude != 0.0 || shop.longitude != 0.0)
                  _buildInfoTile(
                    Icons.my_location,
                    'GPS Coordinates',
                    'Lat: ${shop.latitude.toStringAsFixed(5)}, Lng: ${shop.longitude.toStringAsFixed(5)}',
                    isDark,
                  ),

                const SizedBox(height: 20),

                // Action Buttons
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _openGoogleMapsDirections(shop);
                        },
                        icon: const Icon(Icons.directions, size: 18),
                        label: const Text('Directions'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.cyanAccent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.check, size: 18),
                        label: const Text('Close'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryOrange,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildInfoTile(IconData icon, String label, String value, bool isDark) {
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
                Text(label, style: TextStyle(fontSize: 11, color: isDark ? AppColors.darkTextSub : AppColors.lightTextSub)),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isDark ? AppColors.darkTextMain : AppColors.lightTextMain,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Consumer<ShopProvider>(
      builder: (ctx, shopProvider, _) {
        final filteredShops = shopProvider.listShops.where((shop) {
          return shop.shopName.toLowerCase().contains(_searchQuery.toLowerCase()) ||
              shop.ownerName.toLowerCase().contains(_searchQuery.toLowerCase()) ||
              shop.phone.contains(_searchQuery) ||
              shop.address.toLowerCase().contains(_searchQuery.toLowerCase());
        }).toList();

        return Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Search Field & Create Button
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      onChanged: (val) => setState(() => _searchQuery = val),
                      decoration: const InputDecoration(
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        hintText: 'Search all shops by name, owner, phone...',
                        hintStyle: TextStyle(fontSize: 12),
                        prefixIcon: Icon(Icons.search, color: AppColors.darkTextSub, size: 20),
                        border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AllShopsMapScreen(),
                        ),
                      );
                    },
                    icon: const Icon(Icons.map_outlined, size: 17),
                    label: const Text('Map', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.cyanAccent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: () {
                      RegisterShopBottomSheet.show(context);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.amberWarning,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text('Create', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Total Count Header, Requests History & Refresh
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Registered Shops (${filteredShops.length})',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton.icon(
                        onPressed: () => showMyCreditLimitRequestsSheet(context),
                        icon: const Icon(
                          Icons.verified_user_outlined,
                          size: 16,
                          color: AppColors.amberWarning,
                        ),
                        label: const Text(
                          'Limit Requests',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: AppColors.amberWarning,
                          ),
                        ),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.refresh, size: 20, color: AppColors.cyanAccent),
                        onPressed: _fetchShops,
                        constraints: const BoxConstraints(),
                        padding: EdgeInsets.zero,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Shops List
              Expanded(
                child: shopProvider.isLoading
                    ? Center(
                        child:  LoadingAnimationWidget.hexagonDots(
                          color: AppColors.primaryOrange,
                          size: 38,
                        ),
                      )
                    : filteredShops.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24.0),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.route_outlined, size: 48, color: AppColors.primaryOrange),
                                  const SizedBox(height: 12),
                                  Text(
                                    shopProvider.routeErrorMessage ?? 'No shops found.',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.darkTextSub,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _fetchShops,
                            child: ListView.builder(
                              itemCount: filteredShops.length,
                              itemBuilder: (ctx, idx) {
                                final shop = filteredShops[idx];
                                return Container(
                                  decoration: BoxDecoration(
                                    color: isDark ? AppColors.darkCard : AppColors.lightCard,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
                                  ),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: () => _showShopDetailsModal(shop),
                                    child: Padding(
                                      padding:  EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Expanded(
                                                child: Row(
                                                  children: [
                                                    Flexible(
                                                      child: Text(
                                                        shop.shopName,
                                                        style: TextStyle(
                                                          fontSize: 16,
                                                          fontWeight: FontWeight.bold,
                                                          color: isDark ? AppColors.darkTextMain : AppColors.lightTextMain,
                                                        ),
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                    ),
                                                     ],
                                                ),
                                              ),
                                              IconButton(
                                                onPressed: () {
                                                  RegisterShopBottomSheet.show(context, shopToEdit: shop);
                                                },
                                                icon: const Icon(Icons.edit_outlined, color: AppColors.cyanAccent, size: 20),
                                                padding: EdgeInsets.zero,
                                                constraints: const BoxConstraints(),
                                              ),
                                              IconButton(
                                                onPressed: () => _deleteShop(shop.id, shop.shopName),
                                                icon: const Icon(Icons.delete_outline, color: AppColors.roseDanger, size: 20),
                                                padding: EdgeInsets.zero,
                                                constraints: const BoxConstraints(),
                                              ),
                                            ],
                                          ),
                                          Text(
                                            'Owner: ${shop.ownerName.isNotEmpty ? shop.ownerName : "N/A"} • Phone: ${shop.phone.isNotEmpty ? shop.phone : "N/A"}. Address: ${shop.address}',
                                            style: TextStyle(fontSize: 12, color: isDark ? AppColors.darkTextSub : AppColors.lightTextSub),
                                          ),
                                          const SizedBox(height: 8),
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              LocationStatusChip(
                                                shopLat: shop.latitude,
                                                shopLng: shop.longitude,
                                                compact: true,
                                              ),
                                              Column(
                                                crossAxisAlignment: CrossAxisAlignment.end,
                                                children: [
                                                  Text(
                                                    'Limit: LKR ${shop.creditLimit.toStringAsFixed(0)} • Due: LKR ${shop.currentCreditBalance.toStringAsFixed(2)}',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.bold,
                                                      color: shop.currentCreditBalance > 0 ? AppColors.roseDanger : AppColors.emeraldSuccess,
                                                    ),
                                                  ),
                                                  if (shop.hasPendingCreditLimitRequest)
                                                    Container(
                                                      margin: const EdgeInsets.only(top: 3),
                                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                      decoration: BoxDecoration(
                                                        color: AppColors.amberWarning.withValues(alpha: 0.16),
                                                        borderRadius: BorderRadius.circular(5),
                                                      ),
                                                      child: Text(
                                                        'Limit Req Pending: LKR ${(shop.pendingRequestedCreditLimit ?? 0).toStringAsFixed(0)}',
                                                        style: const TextStyle(
                                                          fontSize: 9.5,
                                                          fontWeight: FontWeight.bold,
                                                          color: AppColors.amberWarning,
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 12),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
              ),
            ],
          ),
        );
      },
    );
  }
}
