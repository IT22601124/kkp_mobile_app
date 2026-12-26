import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/dsr_models.dart';
import '../provider/shop_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/other_screen header.dart';
import 'all_shops_screen.dart';
import 'payment_collection_screen.dart';
import 'route_outlets_screen.dart';

class ShopsHubScreen extends StatefulWidget {
  final Function(Outlet) onSelectOutletForInvoice;
  final bool isDarkMode;
  final VoidCallback onToggleTheme;
  final int initialTabIndex;

  const ShopsHubScreen({
    super.key,
    required this.onSelectOutletForInvoice,
    required this.isDarkMode,
    required this.onToggleTheme,
    this.initialTabIndex = 0,
  });

  @override
  State<ShopsHubScreen> createState() => _ShopsHubScreenState();
}

class _ShopsHubScreenState extends State<ShopsHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    final clampedIndex = widget.initialTabIndex.clamp(0, 2);
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: clampedIndex,
    );
    _tabController.addListener(_onTabChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<ShopProvider>().getCreditShops();
    });
  }

  @override
  void didUpdateWidget(covariant ShopsHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTabIndex != oldWidget.initialTabIndex) {
      final target = widget.initialTabIndex.clamp(0, 2);
      if (_tabController.index != target) {
        _tabController.animateTo(target);
      }
      if (target == 2) {
        context.read<ShopProvider>().getCreditShops();
      }
    }
  }

  void _onTabChanged() {
    if (!_tabController.indexIsChanging && _tabController.index == 2) {
      context.read<ShopProvider>().getCreditShops();
    }
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final creditCount = context.watch<ShopProvider>().creditShops.length;

    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(60),
        child: OtherScreenHeader(
          title: 'Shops Hub',
          isDarkMode: isDark,
          isKeepTheme: false,
          onToggleTheme: widget.onToggleTheme,
        ),
      ),
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightCard,
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 8),
            // Sub-Tab Bar: Today Shops, All Shops & Credits
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              height: 42,
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkCard : AppColors.lightCard,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                ),
              ),
              child: TabBar(
                controller: _tabController,
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: BoxDecoration(
                  color: AppColors.amberWarning,
                  borderRadius: BorderRadius.circular(16),
                ),
                labelColor: Colors.white,
                unselectedLabelColor:
                    isDark ? AppColors.darkTextSub : AppColors.lightTextSub,
                dividerColor: Colors.transparent,
                labelStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
                unselectedLabelStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
                tabs: [
                  const Tab(text: 'Today Shops'),
                  const Tab(text: 'All Shops'),
                  Tab(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text('Credits'),
                        if (creditCount > 0) ...[
                          const SizedBox(width: 5),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.roseDanger,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '$creditCount',
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // TabBarView Content
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  RouteOutletsScreen(
                    onSelectOutletForInvoice: onSelectOutletForInvoiceProxy,
                  ),
                  const AllShopsScreen(),
                  const PaymentCollectionScreen(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void onSelectOutletForInvoiceProxy(Outlet outlet) {
    widget.onSelectOutletForInvoice(outlet);
  }
}
