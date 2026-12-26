import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../models/shop_model.dart';
import '../provider/shop_provider.dart';
import '../screens/invoice_creation_screen.dart';
import '../services/location_service.dart';
import '../theme/app_theme.dart';
import 'shop_details_bottom_sheet.dart';

enum _ShopMapFilter { all, visited, pending, creditDue }

/// Displays all shops on an interactive OpenStreetMap view using clean colored
/// dots (Green = Visited today, Orange = Pending visit, Red = Credit due/overdue).
class AllShopsMapScreen extends StatefulWidget {
  const AllShopsMapScreen({super.key});

  @override
  State<AllShopsMapScreen> createState() => _AllShopsMapScreenState();
}

class _AllShopsMapScreenState extends State<AllShopsMapScreen> {
  static const LatLng _defaultCenter = LatLng(7.2906, 80.6337); // Kandy / Sri Lanka

  final MapController _mapController = MapController();
  _ShopMapFilter _filter = _ShopMapFilter.all;
  ShopModel? _selectedShop;
  LatLng? _currentLocation;
  bool _locating = false;
  bool _hasFittedInitialBounds = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadCurrentLocationSilent();
    });
  }

  bool _hasValidGps(ShopModel shop) {
    if (shop.latitude == 0.0 && shop.longitude == 0.0) return false;
    return shop.latitude >= -90 &&
        shop.latitude <= 90 &&
        shop.longitude >= -180 &&
        shop.longitude <= 180;
  }

  Color _dotColorForShop(ShopModel shop, Set<int> visitedIds) {
    if (visitedIds.contains(shop.id)) {
      return AppColors.emeraldSuccess;
    }
    final statusUpper = shop.status.toUpperCase();
    if (statusUpper == 'OVERDUE' ||
        statusUpper == 'HOLD' ||
        shop.currentCreditBalance > 0) {
      return AppColors.roseDanger;
    }
    return AppColors.primaryOrange;
  }

  Future<void> _loadCurrentLocationSilent() async {
    try {
      final result = await LocationService().fetchAccuratePosition(
        requestPermission: false,
        targetAccuracyMeters: 25.0,
        maxWait: const Duration(seconds: 8),
        onProgress: (pos) {
          if (mounted) {
            setState(() {
              _currentLocation = LatLng(pos.latitude, pos.longitude);
            });
          }
        },
      );
      if (mounted) {
        setState(() {
          _currentLocation = LatLng(
            result.position.latitude,
            result.position.longitude,
          );
        });
      }
    } catch (_) {}
  }

  Future<void> _centerOnCurrentLocation() async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      final result = await LocationService().fetchAccuratePosition(
        requestPermission: true,
        targetAccuracyMeters: 20.0,
        maxWait: const Duration(seconds: 12),
        onProgress: (pos) {
          if (!mounted) return;
          final liveLatLng = LatLng(pos.latitude, pos.longitude);
          setState(() => _currentLocation = liveLatLng);
          _mapController.move(liveLatLng, 15.5);
        },
      );
      final latLng = LatLng(
        result.position.latitude,
        result.position.longitude,
      );
      if (mounted) {
        setState(() => _currentLocation = latLng);
        _mapController.move(latLng, 16.0);
        if (result.fromCache) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Weak GPS signal — showing last known location (±${result.accuracyMeters.round()}m).',
              ),
              backgroundColor: AppColors.amberWarning,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceFirst('Exception: ', '')),
            backgroundColor: AppColors.roseDanger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _fitAllShops(List<ShopModel> plottedShops) {
    if (plottedShops.isEmpty) {
      _mapController.move(_currentLocation ?? _defaultCenter, 12.0);
      return;
    }
    if (plottedShops.length == 1) {
      final only = plottedShops.first;
      _mapController.move(LatLng(only.latitude, only.longitude), 15.0);
      return;
    }

    final points = plottedShops
        .map((s) => LatLng(s.latitude, s.longitude))
        .toList();
    final bounds = LatLngBounds.fromPoints(points);
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: bounds,
        padding: const EdgeInsets.fromLTRB(48, 120, 48, 120),
        maxZoom: 16.0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? AppColors.darkCard : Colors.white;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final mainText = isDark ? AppColors.darkTextMain : AppColors.lightTextMain;
    final subText = isDark ? AppColors.darkTextSub : AppColors.lightTextSub;

    return Consumer<ShopProvider>(
      builder: (context, shopProvider, _) {
        final allShops = shopProvider.listShops;
        final visitedIds = shopProvider.todayVisitedShops
            .map((s) => s.id)
            .toSet();

        final shopsWithGps = allShops.where(_hasValidGps).toList();
        final missingGpsCount = allShops.length - shopsWithGps.length;

        final filteredShops = shopsWithGps.where((shop) {
          switch (_filter) {
            case _ShopMapFilter.all:
              return true;
            case _ShopMapFilter.visited:
              return visitedIds.contains(shop.id);
            case _ShopMapFilter.pending:
              return !visitedIds.contains(shop.id);
            case _ShopMapFilter.creditDue:
              return shop.currentCreditBalance > 0 ||
                  shop.status.toUpperCase() == 'OVERDUE' ||
                  shop.status.toUpperCase() == 'HOLD';
          }
        }).toList();

        // Keep selected shop fresh from provider if updated
        ShopModel? activeSelected;
        if (_selectedShop != null) {
          final match = filteredShops.where((s) => s.id == _selectedShop!.id);
          if (match.isNotEmpty) {
            activeSelected = match.first;
          }
        }

        final LatLng initialCenter = shopsWithGps.isNotEmpty
            ? LatLng(shopsWithGps.first.latitude, shopsWithGps.first.longitude)
            : (_currentLocation ?? _defaultCenter);

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Shops Map',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                Text(
                  '${filteredShops.length} of ${allShops.length} shops pinned'
                  '${missingGpsCount > 0 ? ' • $missingGpsCount without GPS' : ''}',
                  style: TextStyle(fontSize: 11, color: subText),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Fit all shops',
                icon: const Icon(Icons.fit_screen_rounded),
                onPressed: () => _fitAllShops(filteredShops),
              ),
              IconButton(
                tooltip: 'Refresh shops',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: () async {
                  await Future.wait([
                    shopProvider.getShopsByRoute(),
                    shopProvider.getTodayVisitedShops(),
                  ]);
                },
              ),
            ],
          ),
          body: Stack(
            children: [
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: initialCenter,
                  initialZoom: 13.0,
                  onMapReady: () {
                    if (!_hasFittedInitialBounds && shopsWithGps.isNotEmpty) {
                      _hasFittedInitialBounds = true;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _fitAllShops(filteredShops);
                      });
                    }
                  },
                  onTap: (_, _) {
                    if (_selectedShop != null) {
                      setState(() => _selectedShop = null);
                    }
                  },
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName:
                        'com.kkp_mobile_app.kkp_rep_mobile_app',
                  ),
                  MarkerLayer(
                    markers: [
                      // Current rep location blue dot
                      if (_currentLocation != null)
                        Marker(
                          point: _currentLocation!,
                          width: 28,
                          height: 28,
                          child: Container(
                            decoration: BoxDecoration(
                              color: AppColors.cyanAccent.withValues(
                                alpha: 0.24,
                              ),
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Container(
                              width: 13,
                              height: 13,
                              decoration: BoxDecoration(
                                color: AppColors.cyanAccent,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 2.2,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.cyanAccent.withValues(
                                      alpha: 0.45,
                                    ),
                                    blurRadius: 6,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),

                      // Non-selected shop dots with shop name labels
                      ...filteredShops
                          .where((s) => s.id != activeSelected?.id)
                          .map((shop) {
                            final dotColor = _dotColorForShop(shop, visitedIds);
                            return Marker(
                              point: LatLng(shop.latitude, shop.longitude),
                              width: 150,
                              height: 80,
                              alignment: Alignment.center,
                              child: GestureDetector(
                                behavior: HitTestBehavior.deferToChild,
                                onTap: () {
                                  setState(() => _selectedShop = shop);
                                  _mapController.move(
                                    LatLng(shop.latitude, shop.longitude),
                                    _mapController.camera.zoom < 14.5
                                        ? 15.0
                                        : _mapController.camera.zoom,
                                  );
                                },
                                child: Stack(
                                  alignment: Alignment.center,
                                  clipBehavior: Clip.none,
                                  children: [
                                    Positioned(
                                      bottom: 50,
                                      left: 0,
                                      right: 0,
                                      child: Center(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: cardColor.withValues(
                                              alpha: 0.92,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                            border: Border.all(
                                              color: dotColor.withValues(
                                                alpha: 0.6,
                                              ),
                                              width: 1,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black.withValues(
                                                  alpha: 0.18,
                                                ),
                                                blurRadius: 3,
                                                offset: const Offset(0, 1),
                                              ),
                                            ],
                                          ),
                                          child: Text(
                                            shop.shopName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w600,
                                              color: mainText,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Container(
                                      width: 26,
                                      height: 26,
                                      color: Colors.transparent,
                                      alignment: Alignment.center,
                                      child: Container(
                                        width: 14,
                                        height: 14,
                                        decoration: BoxDecoration(
                                          color: dotColor,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: Colors.white,
                                            width: 2.0,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black.withValues(
                                                alpha: 0.3,
                                              ),
                                              blurRadius: 4,
                                              offset: const Offset(0, 1.5),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),

                      // Selected shop dot rendered on top with highlighted label pill
                      if (activeSelected != null)
                        Marker(
                          point: LatLng(
                            activeSelected.latitude,
                            activeSelected.longitude,
                          ),
                          width: 180,
                          height: 92,
                          alignment: Alignment.center,
                          child: Stack(
                            alignment: Alignment.center,
                            clipBehavior: Clip.none,
                            children: [
                              Positioned(
                                bottom: 60,
                                left: 0,
                                right: 0,
                                child: Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: cardColor,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: _dotColorForShop(
                                          activeSelected,
                                          visitedIds,
                                        ),
                                        width: 1.6,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(
                                            alpha: 0.25,
                                          ),
                                          blurRadius: 6,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: Text(
                                      activeSelected.shopName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: mainText,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Container(
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(
                                  color: _dotColorForShop(
                                    activeSelected,
                                    visitedIds,
                                  ),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 3,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: _dotColorForShop(
                                        activeSelected,
                                        visitedIds,
                                      ).withValues(alpha: 0.5),
                                      blurRadius: 10,
                                      spreadRadius: 2,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),

              // Top Filter Bar & Color Legend
              Positioned(
                top: 10,
                left: 12,
                right: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _buildFilterChip(
                            label: 'All (${shopsWithGps.length})',
                            selected: _filter == _ShopMapFilter.all,
                            color: AppColors.primaryOrange,
                            cardColor: cardColor,
                            mainText: mainText,
                            onTap: () => setState(() {
                              _filter = _ShopMapFilter.all;
                              _selectedShop = null;
                            }),
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            label: 'Visited',
                            dotColor: AppColors.emeraldSuccess,
                            selected: _filter == _ShopMapFilter.visited,
                            color: AppColors.emeraldSuccess,
                            cardColor: cardColor,
                            mainText: mainText,
                            onTap: () => setState(() {
                              _filter = _ShopMapFilter.visited;
                              _selectedShop = null;
                            }),
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            label: 'Pending',
                            dotColor: AppColors.primaryOrange,
                            selected: _filter == _ShopMapFilter.pending,
                            color: AppColors.primaryOrange,
                            cardColor: cardColor,
                            mainText: mainText,
                            onTap: () => setState(() {
                              _filter = _ShopMapFilter.pending;
                              _selectedShop = null;
                            }),
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            label: 'Credit Due',
                            dotColor: AppColors.roseDanger,
                            selected: _filter == _ShopMapFilter.creditDue,
                            color: AppColors.roseDanger,
                            cardColor: cardColor,
                            mainText: mainText,
                            onTap: () => setState(() {
                              _filter = _ShopMapFilter.creditDue;
                              _selectedShop = null;
                            }),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Empty GPS State Notice
              if (shopsWithGps.isEmpty)
                Center(
                  child: Container(
                    margin: const EdgeInsets.all(24),
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: cardColor.withValues(alpha: 0.95),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: borderColor),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.15),
                          blurRadius: 12,
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.location_off_outlined,
                          size: 38,
                          color: AppColors.amberWarning,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'No Shop GPS Locations Pinned Yet',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: mainText,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Edit a shop and pin its GPS location on the map to see it appear here as a dot.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: subText),
                        ),
                      ],
                    ),
                  ),
                ),

              // Right-side Map Controls (My Location & Fit All)
              Positioned(
                right: 12,
                bottom: activeSelected != null ? 260 : 24,
                child: Column(
                  children: [
                    FloatingActionButton.small(
                      heroTag: 'shops_map_fit_all',
                      backgroundColor: cardColor,
                      foregroundColor: AppColors.primaryOrange,
                      onPressed: () => _fitAllShops(filteredShops),
                      tooltip: 'Show all shops',
                      child: const Icon(Icons.zoom_out_map_rounded, size: 20),
                    ),
                    const SizedBox(height: 10),
                    FloatingActionButton.small(
                      heroTag: 'shops_map_my_loc',
                      backgroundColor: cardColor,
                      foregroundColor: AppColors.cyanAccent,
                      onPressed: _centerOnCurrentLocation,
                      tooltip: 'My location',
                      child: _locating
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.cyanAccent,
                              ),
                            )
                          : const Icon(Icons.my_location_rounded, size: 20),
                    ),
                  ],
                ),
              ),

              // Selected Shop Preview Card at Bottom
              if (activeSelected != null)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 16,
                  child: SafeArea(
                    top: false,
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: _dotColorForShop(
                            activeSelected,
                            visitedIds,
                          ).withValues(alpha: 0.5),
                          width: 1.4,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.22),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: _dotColorForShop(
                                    activeSelected,
                                    visitedIds,
                                  ),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  activeSelected.shopName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                    color: mainText,
                                  ),
                                ),
                              ),
                              if (visitedIds.contains(activeSelected.id))
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.emeraldSuccess.withValues(
                                      alpha: 0.16,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'VISITED',
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.emeraldSuccess,
                                    ),
                                  ),
                                ),
                              IconButton(
                                icon: const Icon(Icons.close, size: 18),
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    setState(() => _selectedShop = null),
                              ),
                            ],
                          ),
                          Text(
                            '${activeSelected.ownerName.isNotEmpty ? activeSelected.ownerName : 'Owner N/A'}'
                            '${activeSelected.phone.isNotEmpty ? ' • ${activeSelected.phone}' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: subText),
                          ),
                          if (activeSelected.address.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              activeSelected.address,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, color: subText),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Text(
                                'Limit: LKR ${activeSelected.creditLimit.toStringAsFixed(0)}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primaryOrange,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                'Due: LKR ${activeSelected.currentCreditBalance.toStringAsFixed(2)}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color:
                                      activeSelected.currentCreditBalance > 0
                                      ? AppColors.roseDanger
                                      : AppColors.emeraldSuccess,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () => showShopDetailsBottomSheet(
                                    context,
                                    activeSelected!,
                                  ),
                                  icon: const Icon(
                                    Icons.storefront_outlined,
                                    size: 16,
                                  ),
                                  label: const Text(
                                    'Shop Details',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.primaryOrange,
                                    side: const BorderSide(
                                      color: AppColors.primaryOrange,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 9,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: () => openShopGoogleMapsDirections(
                                    context,
                                    activeSelected!,
                                  ),
                                  icon: const Icon(
                                    Icons.directions_rounded,
                                    size: 16,
                                  ),
                                  label: const Text(
                                    'Directions',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.cyanAccent,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 9,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: () {
                                final shop = activeSelected!;
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => InvoiceCreationScreen(
                                      initialShop: shop,
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(
                                Icons.point_of_sale_rounded,
                                size: 17,
                              ),
                              label: const Text(
                                'Go to POS Terminal',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryOrange,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFilterChip({
    required String label,
    Color? dotColor,
    required bool selected,
    required Color color,
    required Color cardColor,
    required Color mainText,
    required VoidCallback onTap,
  }) {
    return Material(
      elevation: 2,
      borderRadius: BorderRadius.circular(20),
      color: selected ? color : cardColor,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dotColor != null) ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: selected ? Colors.white : dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  color: selected ? Colors.white : mainText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
