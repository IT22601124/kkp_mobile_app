import 'dart:math';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:provider/provider.dart';
import '../models/shop_model.dart';
import '../models/route_model.dart';
import '../provider/shop_provider.dart';
import '../theme/app_theme.dart';
import 'credit_limit_request_sheet.dart';
import 'shop_map_picker_screen.dart';

class RegisterShopBottomSheet extends StatefulWidget {
  final ShopModel? shopToEdit;

  const RegisterShopBottomSheet({super.key, this.shopToEdit});

  static void show(BuildContext context, {ShopModel? shopToEdit}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.9,
      ),
      backgroundColor: isDark ? AppColors.darkCard : AppColors.lightCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => RegisterShopBottomSheet(shopToEdit: shopToEdit),
    );
  }

  @override
  State<RegisterShopBottomSheet> createState() => _RegisterShopBottomSheetState();
}

class _RegisterShopBottomSheetState extends State<RegisterShopBottomSheet> {
  final _shopNameController = TextEditingController(text: '');
  final _shopCodeController = TextEditingController(text: '');
  final _ownerController = TextEditingController(text: '');
  final _phoneController = TextEditingController(text: '');
  final _addressController = TextEditingController(text: '');

  RouteModel? _selectedRouteModel;
  bool _isLoadingRoutes = true;

  LatLng _selectedLatLng = const LatLng(7.2906, 80.6337);
  String _latLongCoordinates = '';
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    if (widget.shopToEdit != null) {
      final shop = widget.shopToEdit!;
      _shopNameController.text = shop.shopName;
      _shopCodeController.text = shop.shopCode;
      _ownerController.text = shop.ownerName;
      _phoneController.text = shop.phone;
      _addressController.text = shop.address;

      if (shop.latitude != 0 && shop.longitude != 0) {
        _selectedLatLng = LatLng(shop.latitude, shop.longitude);
        _latLongCoordinates = '${shop.latitude.toStringAsFixed(4)}° N, ${shop.longitude.toStringAsFixed(4)}° E (Pinned)';
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadRoutes();
    });
  }

  @override
  void dispose() {
    _shopNameController.dispose();
    _shopCodeController.dispose();
    _ownerController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  Future<void> _loadRoutes() async {
    final shopProvider = context.read<ShopProvider>();
    List<RouteModel> routes = shopProvider.listRoutes;
    if (routes.isEmpty) {
      routes = await shopProvider.getRoutes();
    }
    if (mounted) {
      setState(() {
        if (routes.isNotEmpty) {
          if (widget.shopToEdit != null) {
            _selectedRouteModel = routes.firstWhere(
              (r) => r.id == widget.shopToEdit!.routeId, 
              orElse: () => routes.first
            );
          } else {
            _selectedRouteModel = routes.first;
          }
        }
        _isLoadingRoutes = false;
      });
    }
  }

  void _generateShopCode() {
    final randomNum = 1000 + Random().nextInt(9000);
    setState(() {
      _shopCodeController.text = 'SHP-20260920-$randomNum';
    });
  }

  void _openMapPicker() async {
    final selectedLocation = await Navigator.push<LatLng>(
      context,
      MaterialPageRoute(
        builder: (context) => ShopMapPickerScreen(
          initialPosition: _selectedLatLng,
        ),
      ),
    );

    if (selectedLocation != null) {
      setState(() {
        _selectedLatLng = selectedLocation;
        _latLongCoordinates = '${_selectedLatLng.latitude.toStringAsFixed(4)}° N, ${_selectedLatLng.longitude.toStringAsFixed(4)}° E (Pinned)';
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('GPS Location successfully pinned from map!'), backgroundColor: AppColors.emeraldSuccess),
        );
      }
    }
  }

  void _submitShop() async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);

    final shopName = _shopNameController.text.trim();
    final shopCode = _shopCodeController.text.trim();
    final ownerName = _ownerController.text.trim();
    final phone = _phoneController.text.trim();
    final address = _addressController.text.trim();
    final routeId = _selectedRouteModel?.id ?? 1;

    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    try {
      if (widget.shopToEdit != null) {
        await context.read<ShopProvider>().updateShop(
          shopId: widget.shopToEdit!.id,
          shopName: shopName,
          ownerName: ownerName,
          phone: phone,
          address: address,
          routeId: routeId,
          latitude: _selectedLatLng.latitude,
          longitude: _selectedLatLng.longitude,
          shopCode: shopCode.isNotEmpty ? shopCode : null,
        );
        if (navigator.canPop()) {
          navigator.pop();
        }
        scaffoldMessenger.showSnackBar(
          SnackBar(
            content: Text('Retail outlet "$shopName" updated successfully!'),
            backgroundColor: AppColors.emeraldSuccess,
          ),
        );
      } else {
        final shopProvider = context.read<ShopProvider>();
        await shopProvider.createShop(
          shopName: shopName,
          ownerName: ownerName,
          phone: phone,
          address: address,
          routeId: routeId,
          latitude: _selectedLatLng.latitude,
          longitude: _selectedLatLng.longitude,
          shopCode: shopCode.isNotEmpty ? shopCode : null,
        );
        if (navigator.canPop()) {
          navigator.pop();
        }
        if (shopProvider.lastOperationQueuedOffline) {
          scaffoldMessenger.showSnackBar(
            SnackBar(
              content: Text(
                'No signal — "$shopName" saved offline and will sync automatically when online.',
              ),
              backgroundColor: AppColors.amberWarning,
              duration: const Duration(seconds: 4),
            ),
          );
        } else {
          scaffoldMessenger.showSnackBar(
            SnackBar(
              content: Text('Retail outlet "$shopName" registered successfully!'),
              backgroundColor: AppColors.emeraldSuccess,
            ),
          );
        }
      }
    } catch (e) {
      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: Text(
            'Failed to ${widget.shopToEdit != null ? "update" : "register"} "$shopName": ${e.toString().replaceAll('Exception: ', '')}',
          ),
          backgroundColor: AppColors.roseDanger,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(20, 50, 20, bottomInset + 16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkCard : AppColors.lightCard,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // 1. Sticky Header Section
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  widget.shopToEdit != null
                      ? 'Edit Retail Shop Outlet'
                      : 'Register New Retail Shop Outlet',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColors.emeraldSuccess,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const Divider(height: 16),

            // 2. Scrollable Form Fields Section
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 4),
                    const Text('Retail Shop / Store Name', style: TextStyle(fontSize: 14, color: AppColors.darkTextSub)),
                    const SizedBox(height: 6),
                    TextField(controller: _shopNameController,
                    ),

                    const SizedBox(height: 14),
                    const Text('Shop Code', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.darkTextSub)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(controller: _shopCodeController),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          onPressed: _generateShopCode,
                          icon: const Icon(Icons.autorenew, size: 16),
                          label: const Text('Generate Code', style: TextStyle(fontSize: 12)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.amberWarning,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Owner / Contact Person
                    const Text('Owner / Contact Person', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.darkTextSub)),
                    const SizedBox(height: 6),
                    TextField(controller: _ownerController),
                    const SizedBox(height: 14),

                    // Mobile Phone Number
                    const Text('Mobile Phone Number', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.darkTextSub)),
                    const SizedBox(height: 6),
                    TextField(controller: _phoneController, keyboardType: TextInputType.phone),
                    const SizedBox(height: 14),

                    // Shop Location Address
                    const Text('Shop Location Address', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.darkTextSub)),
                    const SizedBox(height: 6),
                    TextField(controller: _addressController),
                    const SizedBox(height: 14),

                    // Google Map Location Marker Section
                    const Text('Google Map Location Pin', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.darkTextSub)),
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: _openMapPicker,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark ? AppColors.darkInput : AppColors.lightInput,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.amberWarning.withOpacity(0.5)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.location_on, color: AppColors.amberWarning, size: 20),
                                const SizedBox(width: 8),
                                Text(_latLongCoordinates, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                              ],
                            ),
                            const Text('Mark on Map', style: TextStyle(color: AppColors.amberWarning, fontSize: 12, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Credit Limit (Read-Only — Managed via Admin Approval)
                    const Text(
                      'Credit Limit (LKR)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppColors.darkTextSub,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Consumer<ShopProvider>(
                      builder: (context, shopProvider, _) {
                        ShopModel? liveShop = widget.shopToEdit;
                        if (liveShop != null) {
                          final idx = shopProvider.listShops.indexWhere(
                            (s) => s.id == liveShop!.id,
                          );
                          if (idx != -1) {
                            liveShop = shopProvider.listShops[idx];
                          }
                        }
                        final double limitVal = liveShop?.creditLimit ?? 0.0;
                        final bool isPending =
                            liveShop?.hasPendingCreditLimitRequest == true;

                        return Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppColors.darkInput
                                : AppColors.lightInput,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isPending
                                  ? AppColors.amberWarning.withValues(
                                      alpha: 0.6,
                                    )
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
                                  const Icon(
                                    Icons.lock_outline_rounded,
                                    size: 18,
                                    color: AppColors.amberWarning,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'LKR ${limitVal.toStringAsFixed(2)}',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                        color: isDark
                                            ? AppColors.darkTextMain
                                            : AppColors.lightTextMain,
                                      ),
                                    ),
                                  ),
                                  if (liveShop != null &&
                                      liveShop.id > 0 &&
                                      !isPending)
                                    OutlinedButton.icon(
                                      onPressed: () {
                                        showCreditLimitRequestSheet(
                                          context,
                                          liveShop!,
                                        );
                                      },
                                      icon: const Icon(
                                        Icons.request_quote_outlined,
                                        size: 15,
                                      ),
                                      label: const Text(
                                        'Request Change',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor:
                                            AppColors.primaryOrange,
                                        side: const BorderSide(
                                          color: AppColors.primaryOrange,
                                        ),
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              if (isPending && liveShop != null)
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.amberWarning.withValues(
                                      alpha: 0.14,
                                    ),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    'Pending Admin Approval: Requested LKR ${(liveShop.pendingRequestedCreditLimit ?? 0).toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.amberWarning,
                                    ),
                                  ),
                                )
                              else
                                Text(
                                  widget.shopToEdit != null
                                      ? 'Credit limit cannot be edited directly. Submit a request for Admin approval.'
                                      : 'New outlets start with LKR 0.00 credit limit. After registering, request a credit limit for Admin approval.',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark
                                        ? AppColors.darkTextSub
                                        : AppColors.lightTextSub,
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 14),

                    if (widget.shopToEdit != null) ...[
                      const Text(
                        'Current Credit Balance (LKR)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: AppColors.darkTextSub,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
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
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'LKR ${widget.shopToEdit!.currentCreditBalance.toStringAsFixed(2)}',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color:
                                    widget.shopToEdit!.currentCreditBalance > 0
                                    ? AppColors.roseDanger
                                    : AppColors.emeraldSuccess,
                              ),
                            ),
                            Text(
                              'Auto-tracked from invoices',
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
                      const SizedBox(height: 14),
                    ],

                    // Choose Route Dropdown
                    const Text('Assign Route', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.darkTextSub)),
                    const SizedBox(height: 6),
                    Consumer<ShopProvider>(
                      builder: (context, shopProvider, _) {
                        final routes = shopProvider.listRoutes;
                        if (_isLoadingRoutes && routes.isEmpty) {
                          return const SizedBox(
                            height: 48,
                            child: Center(child: CircularProgressIndicator(color: AppColors.cyanAccent, strokeWidth: 2)),
                          );
                        }

                        if (routes.isNotEmpty && _selectedRouteModel == null) {
                          _selectedRouteModel = routes.first;
                        }

                        if (routes.isNotEmpty && _selectedRouteModel != null && !routes.contains(_selectedRouteModel)) {
                          _selectedRouteModel = routes.firstWhere((r) => r.id == _selectedRouteModel!.id, orElse: () => routes.first);
                        }

                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                          decoration: BoxDecoration(
                            color: isDark ? AppColors.darkInput : AppColors.lightInput,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<RouteModel>(
                              value: _selectedRouteModel,
                              isExpanded: true,
                              items: routes
                                  .map((r) => DropdownMenuItem<RouteModel>(
                                        value: r,
                                        child: Text(r.displayName, style: const TextStyle(fontSize: 14)),
                                      ))
                                  .toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() => _selectedRouteModel = val);
                                }
                              },
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // 3. Sticky Register Button Section at Bottom
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _isSubmitting ? null : _submitShop,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.emeraldSuccess,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: _isSubmitting
                    ? SizedBox(
                        height: 20,
                        width: 20,
                        child: LoadingAnimationWidget.fallingDot(color: Colors.white, size: 36),
                      )
                    : Text(
                        widget.shopToEdit != null
                            ? 'Update Retail Outlet Details'
                            : 'Register Retail Outlet on Route',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
