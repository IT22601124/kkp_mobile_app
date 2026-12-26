import 'package:provider/provider.dart';
import 'package:flutter/material.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import '../provider/auth_provider.dart';
import '../resources/api_routes.dart';
import '../resources/image_resource.dart';
import '../theme/app_theme.dart';

class SplashScreen extends StatefulWidget {
  final Function(bool isLoggedIn) onInitializationComplete;

  const SplashScreen({super.key, required this.onInitializationComplete});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  String _statusMessage = 'Initializing application...';
  bool _hasConnectionError = false;

  @override
  void initState() {
    super.initState();
    _initializeAndCheckHealth();
  }

  Future<void> _initializeAndCheckHealth() async {
    setState(() {
      _hasConnectionError = false;
      _statusMessage = 'Checking server health...';
    });

    final authProvider = context.read<AuthProvider>();
    bool isLoggedIn = false;

    try {
      // 1. Execute health check FIRST before checking token or other APIs
      await authProvider.checkHealth();

      // 2. If server health check passes, then check saved token
      isLoggedIn = await authProvider.checkSavedToken();

      if (!mounted) return;
      setState(() {
        _hasConnectionError = false;
        _statusMessage = isLoggedIn
            ? 'Session active! Loading dashboard...'
            : 'Server online! Please login...';
      });
    } catch (e) {
      // If server is unreachable at launch, allow an already-logged-in rep to
      // enter offline mode using their cached session and local data.
      final restoredOffline = await authProvider.restoreOfflineSession();
      if (!mounted) return;
      if (restoredOffline) {
        isLoggedIn = true;
        setState(() {
          _hasConnectionError = false;
          _statusMessage = 'Offline mode — loading cached workspace...';
        });
      } else {
        setState(() {
          _hasConnectionError = true;
          _statusMessage = 'Connection Problem: Unable to reach server';
        });
      }
    }

    if (mounted) {
      if (_hasConnectionError) return;
      widget.onInitializationComplete(isLoggedIn);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Background Image (Expanded 100% Full Screen)
          Image.asset(
            ImageResource.splashScreenBackground,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
          ),

          // Foreground Content
          SafeArea(
            child: SizedBox(
              width: double.infinity,
              height: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  // Connection Error Box (shown only when server cannot be reached)
                  if (_hasConnectionError) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32.0),
                      child: Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.black.withAlpha((0.88 * 255).toInt()),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: AppColors.roseDanger,
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withAlpha(
                                (0.5 * 255).toInt(),
                              ),
                              blurRadius: 16,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.wifi_off_rounded,
                                  color: AppColors.roseDanger,
                                  size: 24,
                                ),
                                SizedBox(width: 8),
                                Text(
                                  'Connection Problem',
                                  style: TextStyle(
                                    color: AppColors.roseDanger,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Unable to connect to server at ${ApiRoutes.baseUrl}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.white70,
                              ),
                            ),
                            const SizedBox(height: 18),
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed: _initializeAndCheckHealth,
                                    icon: const Icon(Icons.refresh, size: 16),
                                    label: const Text('RETRY'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primaryOrange,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 12,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: () =>
                                        widget.onInitializationComplete(false),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: AppColors.cyanAccent,
                                      side: const BorderSide(
                                        color: AppColors.cyanAccent,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 12,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    child: const Text(
                                      'PROCEED OFFLINE',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11,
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
                    const SizedBox(height: 40),
                  ] else ...[
                    Padding(
                      padding: EdgeInsets.only(
                        bottom: MediaQuery.of(context).size.height * 0.145,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          LoadingAnimationWidget.hexagonDots(
                            color: const Color(0xFFFF751F),
                            size: 32,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _statusMessage,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.white,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
