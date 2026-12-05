import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:kkp_rep_mobile_app/provider/auth_provider.dart';
import 'package:kkp_rep_mobile_app/provider/shop_provider.dart';
import 'package:kkp_rep_mobile_app/provider/item_provider.dart';
import 'package:kkp_rep_mobile_app/provider/sales_provider.dart';
import 'package:kkp_rep_mobile_app/provider/bank_account_provider.dart';
import 'package:kkp_rep_mobile_app/services/firebase_service.dart';
import 'package:kkp_rep_mobile_app/services/remote_config_service.dart';
import 'package:kkp_rep_mobile_app/services/notification_service.dart';
import 'package:kkp_rep_mobile_app/widgets/main_navigation_shell/main_navigation_shell.dart';
import 'theme/app_theme.dart';

import 'screens/splash_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/login_screen.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await FirebaseService.initialize();
  debugPrint('Handling background FCM message: ${message.messageId}');

  final notification = message.notification;
  final title = notification?.title ?? message.data['title']?.toString();
  final body =
      notification?.body ??
      message.data['body']?.toString() ??
      message.data['message']?.toString();

  if (title != null || body != null) {
    try {
      final FlutterLocalNotificationsPlugin localNotifications =
          FlutterLocalNotificationsPlugin();
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidInit);
      await localNotifications.initialize(initSettings);

      const androidChannel = AndroidNotificationChannel(
        'high_importance_channel',
        'High Importance Notifications',
        description: 'This channel is used for important notifications.',
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
      );

      await localNotifications.show(
        message.messageId?.hashCode ?? message.hashCode,
        title ?? 'Notification',
        body ?? '',
        NotificationDetails(
          android: AndroidNotificationDetails(
            androidChannel.id,
            androidChannel.name,
            channelDescription: androidChannel.description,
            icon: '@mipmap/ic_launcher',
            importance: Importance.max,
            priority: Priority.high,
            playSound: true,
            enableVibration: true,
          ),
        ),
        payload: jsonEncode(message.data),
      );
    } catch (e) {
      debugPrint('Error showing background notification: $e');
    }
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Firebase Core, Remote Config, and Push Notifications
  await FirebaseService.initialize();
  if (FirebaseService.isInitialized) {
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
    await RemoteConfigService().initialize();
    await NotificationService().initialize();
  }

  runApp(
    MultiProvider(
      providers: [ChangeNotifierProvider(create: (_) => AuthProvider())],
      child: const DsrRepMobileApp(),
    ),
  );
}

class DsrRepMobileApp extends StatefulWidget {
  const DsrRepMobileApp({super.key});

  @override
  State<DsrRepMobileApp> createState() => _DsrRepMobileAppState();
}

class _DsrRepMobileAppState extends State<DsrRepMobileApp> {
  bool _isDarkMode = true;
  bool _isLoggedIn = false;
  bool _showSplash = true;
  bool _showOnboarding = false;

  @override
  void initState() {
    super.initState();
    _checkOnboardingState();
  }

  Future<void> _checkOnboardingState() async {
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getBool('onboarding_seen') ?? false;
    if (mounted) {
      setState(() {
        _showOnboarding = !seen;
      });
    }
  }

  void _toggleTheme() {
    setState(() => _isDarkMode = !_isDarkMode);
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final bool isAuthenticated = _isLoggedIn || authProvider.isLoggedIn;
    final int providerKey = _showSplash
        ? 0
        : (isAuthenticated ? authProvider.sessionRevision : 0);

    return MultiProvider(
      key: ValueKey(providerKey),
      providers: [
        ChangeNotifierProvider(create: (_) => ShopProvider()),
        ChangeNotifierProvider(create: (_) => ItemProvider()),
        ChangeNotifierProvider(create: (_) => SalesProvider()),
        ChangeNotifierProvider(create: (_) => BankAccountProvider()),
      ],
      child: MaterialApp(
        title: 'SB Distribution',
        debugShowCheckedModeBanner: false,
        themeMode: _isDarkMode ? ThemeMode.dark : ThemeMode.light,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        home: _showSplash
            ? SplashScreen(
                onInitializationComplete: (isLoggedIn) => setState(() {
                  _showSplash = false;
                  _isLoggedIn = isLoggedIn;
                }),
              )
            : (_showOnboarding
                  ? OnboardingScreen(
                      onOnboardingComplete: () => setState(() {
                        _showOnboarding = false;
                      }),
                    )
                  : (isAuthenticated
                        ? MainNavigationShell(
                            isDarkMode: _isDarkMode,
                            onToggleTheme: _toggleTheme,
                            onLogout: () async {
                              await context.read<AuthProvider>().logout();
                              if (!mounted) return;
                              setState(() => _isLoggedIn = false);
                            },
                          )
                        : LoginScreen(
                            onLoginSuccess: () =>
                                setState(() => _isLoggedIn = true),
                          ))),
      ),
    );
  }
}
