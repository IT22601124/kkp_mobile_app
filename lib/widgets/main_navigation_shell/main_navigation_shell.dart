import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../provider/auth_provider.dart';
import '../../provider/bank_account_provider.dart';
import '../../provider/item_provider.dart';
import '../../provider/sales_provider.dart';
import '../../provider/shop_provider.dart';
import '../../services/offline_sync_service.dart';
import '../../services/rep_notification_inbox.dart';
import '../../services/notification_service.dart';
import '../../screens/notifications_screen.dart';
import 'package:kkp_rep_mobile_app/models/dsr_rep_profile.dart';

import '../../models/dsr_models.dart';
import '../../screens/end_of_day_screen.dart';
import '../../screens/home_dashboard_screen.dart';
import '../../screens/invoice_creation_screen.dart';
import '../../screens/profile_settings_screen.dart';
import '../../screens/route_outlets_screen.dart';
import '../../screens/shops_hub_screen.dart';
import '../../screens/stock_requisition_screen.dart';
import '../../theme/app_theme.dart';
import '../offline_sync_banner.dart';

class MainNavigationShell extends StatefulWidget {
  final bool isDarkMode;
  final VoidCallback onToggleTheme;
  final VoidCallback onLogout;

  const MainNavigationShell({
    super.key,
    required this.isDarkMode,
    required this.onToggleTheme,
    required this.onLogout,
  });

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell>
    with WidgetsBindingObserver {
  final RepNotificationInbox _notificationInbox = RepNotificationInbox();
  StreamSubscription<void>? _notificationSubscription;
  Timer? _notificationTimer;
  bool _inboxOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NotificationService().inboxRequested.addListener(_handleInboxRequest);
    _notificationSubscription = NotificationService().inboxUpdates.listen((_) {
      _notificationInbox.refresh();
    });
    _notificationTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          !_inboxOpen) {
        _notificationInbox.refresh();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = context.read<AuthProvider>();
      final sync = OfflineSyncService();
      sync.onSyncedRefresh = _refreshAfterOfflineSync;
      unawaited(sync.setActiveUser(auth.user?.id));
      sync.startMonitoring();
      _notificationInbox.refresh();
      _handleInboxRequest();
    });
  }

  Future<void> _refreshAfterOfflineSync() async {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    final shopProvider = context.read<ShopProvider>();
    final itemProvider = context.read<ItemProvider>();
    final salesProvider = context.read<SalesProvider>();
    final bankAccountProvider = context.read<BankAccountProvider>();
    final repId = auth.user?.id;
    final branchId = auth.user?.repProfile?.branchId;
    final today = DateTime.now().toIso8601String().substring(0, 10);

    try {
      await Future.wait([
        shopProvider.getMyShops(),
        shopProvider.getTodayVisitedShops(),
        shopProvider.getCreditShops(),
        if (repId != null) itemProvider.getRepStocks(repId),
        salesProvider.getSales(startDate: today, endDate: today),
        if (branchId != null)
          bankAccountProvider.getBankAccounts(branchId: branchId),
      ]);
    } catch (e) {
      debugPrint('Error refreshing providers after offline sync: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _notificationInbox.refresh();
      final sync = OfflineSyncService();
      if (sync.pendingCount > 0 || !sync.isOnline) {
        unawaited(sync.syncPending());
      }
    }
  }

  void _handleInboxRequest() {
    if (!mounted || !NotificationService().inboxRequested.value) return;
    NotificationService().inboxRequested.value = false;
    _openInbox();
  }

  Future<void> _openInbox() async {
    if (_inboxOpen) {
      _notificationInbox.refresh();
      return;
    }
    _inboxOpen = true;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NotificationsScreen(inbox: _notificationInbox),
      ),
    );
    if (mounted) _inboxOpen = false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NotificationService().inboxRequested.removeListener(_handleInboxRequest);
    OfflineSyncService().onSyncedRefresh = null;
    OfflineSyncService().stopMonitoring();
    _notificationSubscription?.cancel();
    _notificationTimer?.cancel();
    _notificationInbox.dispose();
    super.dispose();
  }

  int _currentIndex = 0;
  int _shopsHubTabIndex = 0;
  Outlet? _selectedInvoiceOutlet;

  void _openCreditsSection() {
    setState(() {
      _shopsHubTabIndex = 2;
      _currentIndex = 2;
    });
  }

  final DsrRepProfile _repProfile = DsrRepProfile(
    repCode: 'DSR-701',
    name: 'Nuwan Perera',
    phone: '0771234567',
    branchName: 'Colombo Central Hub',
    activeRoute: 'Dampola Route (R-01)',
  );

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Widget currentBody;
    switch (_currentIndex) {
      case 0:
        currentBody = HomeDashboardScreen(
          profile: _repProfile,
          isDarkMode: widget.isDarkMode,
          onToggleTheme: widget.onToggleTheme,
          onNavigateTab: (idx) => setState(() {
            if (idx == 2) _shopsHubTabIndex = 0;
            _currentIndex = idx;
          }),
          onOpenCredits: _openCreditsSection,
        );
        break;
      case 1:
        currentBody = const StockRequisitionScreen();
        break;
      case 2:
        currentBody = ShopsHubScreen(
          isDarkMode: widget.isDarkMode,
          onToggleTheme: widget.onToggleTheme,
          initialTabIndex: _shopsHubTabIndex,
          onSelectOutletForInvoice: (outlet) {
            setState(() {
              _selectedInvoiceOutlet = outlet;
              _currentIndex = 6; // Go to Invoice Creation
            });
          },
        );
        break;
      case 3:
        currentBody = EndOfDayScreen(
          onEndTripSuccess: () {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'DSR Day Trip successfully closed and cash sheet submitted!',
                ),
                backgroundColor: AppColors.emeraldSuccess,
              ),
            );
            setState(() => _currentIndex = 0);
          },
        );
        break;
      case 4:
        currentBody = ProfileSettingsScreen(
          profile: _repProfile,
          isDarkMode: widget.isDarkMode,
          onToggleTheme: widget.onToggleTheme,
          onLogout: widget.onLogout,
          onOpenCredits: _openCreditsSection,
        );
        break;
      case 5:
        currentBody = RouteOutletsScreen(
          onSelectOutletForInvoice: (outlet) {
            setState(() {
              _selectedInvoiceOutlet = outlet;
              _currentIndex = 6; // Go to Invoice Creation
            });
          },
        );
        break;
      case 6:
        currentBody = InvoiceCreationScreen(
          initialOutlet: _selectedInvoiceOutlet,
        );
        break;
      default:
        currentBody = const SizedBox.shrink();
    }

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      drawer: Drawer(
        backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            UserAccountsDrawerHeader(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [AppColors.primaryOrange, Color(0xFFE03E00)],
                ),
              ),
              currentAccountPicture: const CircleAvatar(
                backgroundColor: Colors.white24,
                child: Icon(Icons.person, size: 36, color: Colors.white),
              ),
              accountName: Text(
                _repProfile.name,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              accountEmail: Text(
                'Rep Code: ${_repProfile.repCode} • ${_repProfile.branchName}',
              ),
            ),
            _buildDrawerTile(0, 'Dashboard', Icons.dashboard),
            _buildDrawerTile(5, 'Route Outlets', Icons.storefront),
            _buildDrawerTile(
              1,
              'Stock Requisition',
              Icons.inventory_2_outlined,
            ),
            _buildDrawerTile(2, 'Shops Hub', Icons.storefront_outlined),
            Consumer<ShopProvider>(
              builder: (context, shopProvider, _) {
                final creditCount = shopProvider.creditShops.length;
                return ListTile(
                  leading: const Icon(
                    Icons.account_balance_wallet_outlined,
                    color: AppColors.purpleAccent,
                  ),
                  title: const Text('Shop Credits'),
                  trailing: creditCount > 0
                      ? Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.roseDanger,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '$creditCount',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        )
                      : null,
                  onTap: () {
                    Navigator.pop(context);
                    _openCreditsSection();
                  },
                );
              },
            ),
            _buildDrawerTile(3, 'End of Day Trip', Icons.shield_outlined),
            _buildDrawerTile(4, 'Settings & Profile', Icons.settings_outlined),
            ListTile(
              leading: const Icon(Icons.notifications_outlined),
              title: const Text('Notifications'),
              onTap: () {
                Navigator.pop(context);
                _openInbox();
              },
            ),
            ListenableBuilder(
              listenable: OfflineSyncService(),
              builder: (context, _) {
                final count = OfflineSyncService().totalQueuedCount;
                return ListTile(
                  leading: Icon(
                    Icons.sync_rounded,
                    color: count > 0 ? AppColors.amberWarning : null,
                  ),
                  title: const Text('Offline Sync Queue'),
                  trailing: count > 0
                      ? Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.amberWarning,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '$count',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        )
                      : null,
                  onTap: () {
                    Navigator.pop(context);
                    showSyncQueueSheet(context);
                  },
                );
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.logout, color: AppColors.roseDanger),
              title: const Text(
                'Log Out',
                style: TextStyle(
                  color: AppColors.roseDanger,
                  fontWeight: FontWeight.bold,
                ),
              ),
              onTap: () {
                Navigator.pop(context);
                final queuedCount = OfflineSyncService().totalQueuedCount;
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
                    content: Text(
                      queuedCount > 0
                          ? 'You have $queuedCount unsynced offline record(s). They will stay saved on this device for your account and sync when you sign back in. Log out anyway?'
                          : 'Are you sure you want to log out of your account?',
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
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            const OfflineSyncBanner(),
            Expanded(child: currentBody),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) =>
                  InvoiceCreationScreen(initialOutlet: _selectedInvoiceOutlet),
            ),
          );
        },
        backgroundColor: AppColors.primaryOrange,
        child: const Icon(Icons.shopping_cart, color: Colors.white),
      ),
      bottomNavigationBar: _buildFloatingPillNavBar(isDark),
    );
  }

  Widget _buildFloatingPillNavBar(bool isDark) {
    final navItems = [
      {'label': 'Home', 'icon': Icons.home_rounded, 'index': 0},
      {'label': 'Stock', 'icon': Icons.view_in_ar_rounded, 'index': 1},
      {'label': 'Shops', 'icon': Icons.storefront_outlined, 'index': 2},
      {'label': 'Sheet', 'icon': Icons.swap_vert_rounded, 'index': 3},
      {'label': 'More', 'icon': Icons.more_horiz_rounded, 'index': 4},
    ];

    return SafeArea(
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        height: 64,
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkCard : Colors.white,
          borderRadius: BorderRadius.circular(35),
          border: Border.all(
            color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
            if (isDark)
              BoxShadow(
                color: AppColors.darkBg.withValues(alpha: 0.08),
                blurRadius: 12,
                offset: const Offset(0, 2),
              ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: navItems.map((item) {
            final idx = item['index'] as int;
            final isSelected = _currentIndex == idx;
            final label = item['label'] as String;
            final icon = item['icon'] as IconData;

            return GestureDetector(
              onTap: () => setState(() => _currentIndex = idx),
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeInOut,
                padding: isSelected
                    ? const EdgeInsets.symmetric(horizontal: 20, vertical: 12)
                    : const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: isSelected ? AppColors.darkBg : Colors.transparent,
                  borderRadius: BorderRadius.circular(25),
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                            color: AppColors.darkBg.withValues(alpha: 0.4),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      color: isSelected
                          ? Colors.white
                          : (isDark
                                ? AppColors.darkTextSub
                                : AppColors.lightTextSub),
                      size: 20,
                    ),
                    if (isSelected) ...[
                      const SizedBox(width: 6),
                      Text(
                        label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildDrawerTile(int index, String title, IconData icon) {
    final isSelected = _currentIndex == index;
    return ListTile(
      leading: Icon(
        icon,
        color: isSelected ? AppColors.darkBg : AppColors.darkTextSub,
      ),
      title: Text(
        title,
        style: TextStyle(
          color: isSelected ? AppColors.darkBg : null,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      onTap: () {
        setState(() => _currentIndex = index);
        Navigator.pop(context);
      },
    );
  }
}
