import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:kkp_rep_mobile_app/models/user_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kkp_rep_mobile_app/dio/dio_client.dart';
import 'package:kkp_rep_mobile_app/resources/api_routes.dart';
import 'package:kkp_rep_mobile_app/services/notification_service.dart';
import 'package:kkp_rep_mobile_app/services/offline_sync_service.dart';

class AuthProvider extends ChangeNotifier {
  bool _isLoggedIn = false;
  final DioClient _dioClient = DioClient();
  UserModel? _user;
  int sessionRevision = 0;
  String? _sessionToken;

  void _adoptToken(String token) {
    if (_sessionToken != token) sessionRevision++;
    _sessionToken = token;
    _dioClient.setAuthToken(token);
  }

  UserModel? get user => _user;

  bool get isLoggedIn => _isLoggedIn;

  AuthProvider() {
    // Automatically sync token with backend when FCM rotates/refreshes
    NotificationService().onTokenRefreshCallback = (token) {
      if (_isLoggedIn) {
        updateFcmToken(token);
      }
    };
  }

  Future<bool> checkSavedToken() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token');
      if (token != null && token.isNotEmpty) {
        _adoptToken(token);

        try {
          final response = await _dioClient.get(ApiRoutes.checkTokenUrl);
          final data = response.data;

          if (response.statusCode == 200) {
            if (data is Map) {
              // If backend explicitly returns success: false or valid: false
              if (data['success'] == false ||
                  (data['data'] is Map && data['data']['valid'] == false)) {
                await logout();
                return false;
              } else {
                Map<String, dynamic>? userMap;
                if (data['data'] is Map &&
                    (data['data'] as Map).containsKey('user') &&
                    data['data']['user'] is Map) {
                  userMap = Map<String, dynamic>.from(data['data']['user']);
                } else if (data['user'] is Map) {
                  userMap = Map<String, dynamic>.from(data['user']);
                } else if (data['data'] is Map &&
                    (data['data'] as Map).containsKey('id')) {
                  userMap = Map<String, dynamic>.from(data['data']);
                }

                if (userMap != null) {
                  _user = UserModel.fromJson(userMap);
                  await prefs.setString(
                    'cached_user_json',
                    jsonEncode(userMap),
                  );
                  await OfflineSyncService().setActiveUser(_user?.id);
                  debugPrint(
                    'User data loaded from token: ${_user?.name}, avatar: ${_user?.avatarUrl}',
                  );
                }
              }
            }

            _isLoggedIn = true;
            OfflineSyncService().markOnline();
            notifyListeners();

            // Refresh FCM device token on backend if already authenticated
            NotificationService().getOrFetchFcmToken().then((currentFcm) {
              if (currentFcm != null && currentFcm.isNotEmpty) {
                updateFcmToken(currentFcm);
              }
            });

            return true;
          } else {
            await logout();
            return false;
          }
        } on DioException catch (e) {
          // If 401 Unauthorized, token is invalid/expired -> logout and go to login
          if (e.response?.statusCode == 401 || e.response?.statusCode == 403) {
            await logout();
            return false;
          }
          // If network is offline/unreachable, restore cached user session so rep can work offline
          if (e.response != null) rethrow;
          OfflineSyncService().markOffline();
          final cachedUserRaw = prefs.getString('cached_user_json');
          if (cachedUserRaw != null && cachedUserRaw.isNotEmpty) {
            try {
              final cachedMap = Map<String, dynamic>.from(
                jsonDecode(cachedUserRaw) as Map,
              );
              _user = UserModel.fromJson(cachedMap);
              await OfflineSyncService().setActiveUser(_user?.id);
              _isLoggedIn = true;
              notifyListeners();
              return true;
            } catch (_) {}
          }
          _isLoggedIn = false;
          return false;
        }
      }
    } catch (e) {
      debugPrint('Error checking saved token: $e');
    }
    return false;
  }

  Future<bool> login(String phone, String password) async {
    try {
      debugPrint('Attempting rep login for $phone...');
      // Retrieve FCM device token if available (short timeout so login never hangs)
      String? fcmToken;
      try {
        fcmToken = await NotificationService().getOrFetchFcmToken().timeout(
          const Duration(seconds: 3),
          onTimeout: () => null,
        );
      } catch (e) {
        debugPrint('FCM Token fetch failed before login: $e');
      }

      final Map<String, dynamic> requestPayload = {
        "phone": phone,
        "password": password,
      };

      if (fcmToken != null && fcmToken.isNotEmpty) {
        requestPayload["fcm_token"] = fcmToken;
      }

      final response = await _dioClient.post(
        ApiRoutes.loginUrl,
        data: requestPayload,
        options: Options(extra: const {'skipAuth': true}),
      );
      debugPrint('Login response status: ${response.statusCode}');

      final data = response.data;
      if (data is Map && data['success'] == false) {
        throw Exception(data['message'] ?? 'Invalid credentials');
      }

      if (response.statusCode == 200 || response.statusCode == 201) {
        String? token;
        if (data is Map) {
          if (data.containsKey('token')) {
            token = data['token'].toString();
          } else if (data.containsKey('data') &&
              data['data'] is Map &&
              (data['data'] as Map).containsKey('token')) {
            token = data['data']['token'].toString();
          }

          Map<String, dynamic>? userMap;
          if (data['user'] is Map) {
            userMap = Map<String, dynamic>.from(data['user']);
          } else if (data['data'] is Map &&
              (data['data'] as Map).containsKey('user') &&
              data['data']['user'] is Map) {
            userMap = Map<String, dynamic>.from(data['data']['user']);
          } else if (data['data'] is Map &&
              (data['data'] as Map).containsKey('id')) {
            userMap = Map<String, dynamic>.from(data['data']);
          }

          if (userMap != null) {
            _user = UserModel.fromJson(userMap);
          }
        }

        if (token != null && token.isNotEmpty) {
          _adoptToken(token);
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('auth_token', token);
          if (_user != null) {
            await prefs.setString(
              'cached_user_json',
              jsonEncode(_user!.toJson()),
            );
          }
        }

        if (token == null || token.isEmpty || _user == null) {
          throw Exception('The server returned an incomplete login response.');
        }
        await OfflineSyncService().setActiveUser(_user?.id);
        OfflineSyncService().markOnline();
        _isLoggedIn = true;
        notifyListeners();

        // If FCM token wasn't ready at the exact moment of login request, attempt updating it now
        if (fcmToken == null || fcmToken.isEmpty) {
          NotificationService().getOrFetchFcmToken().then((lateToken) {
            if (lateToken != null && lateToken.isNotEmpty) {
              updateFcmToken(lateToken);
            }
          });
        }

        return true;
      } else {
        throw Exception('Login failed with status: ${response.statusCode}');
      }
    } on DioException catch (e) {
      if (e.response != null && e.response?.data != null) {
        final errorData = e.response?.data;
        if (errorData is Map && errorData.containsKey('message')) {
          throw Exception(errorData['message']);
        }
      }
      debugPrint('Login network unreachable: $e');
      throw Exception(
        'Unable to connect to server. Please check your network.',
      );
    } catch (e) {
      debugPrint('Login error: $e');
      rethrow;
    }
  }

  Future<String?> uploadAvatar(String imageFilePath) async {
    try {
      final fileName = imageFilePath.split('/').last;
      final formData = FormData.fromMap({
        'avatar': await MultipartFile.fromFile(
          imageFilePath,
          filename: fileName,
        ),
      });

      final response = await _dioClient.post(
        ApiRoutes.uploadAvatarUrl,
        data: formData,
      );

      final data = response.data;
      String? avatarUrl;
      if (data is Map) {
        if (data.containsKey('avatar_url')) {
          avatarUrl = data['avatar_url']?.toString();
        } else if (data.containsKey('data') &&
            data['data'] is Map &&
            (data['data'] as Map).containsKey('avatar_url')) {
          avatarUrl = data['data']['avatar_url']?.toString();
        } else if (data.containsKey('url')) {
          avatarUrl = data['url']?.toString();
        }
      }

      if (avatarUrl != null && avatarUrl.isNotEmpty) {
        if (_user != null) {
          _user!.avatarUrl = avatarUrl;
        }
        notifyListeners();
        return avatarUrl;
      }

      // Re-fetch rep details to get newly saved avatar_url
      await fetchRepMe();
      return _user?.avatarUrl;
    } catch (e) {
      debugPrint('Error uploading avatar: $e');
      rethrow;
    }
  }

  Future<void> fetchRepMe() async {
    try {
      final response = await _dioClient.get(ApiRoutes.repMeUrl);
      final data = response.data;
      if (response.statusCode == 200 && data is Map) {
        Map<String, dynamic>? userMap;
        if (data['data'] is Map &&
            (data['data'] as Map).containsKey('user') &&
            data['data']['user'] is Map) {
          userMap = Map<String, dynamic>.from(data['data']['user']);
        } else if (data['data'] is Map) {
          userMap = Map<String, dynamic>.from(data['data']);
        } else if (data['user'] is Map) {
          userMap = Map<String, dynamic>.from(data['user']);
        } else {
          userMap = Map<String, dynamic>.from(data);
        }

        _user = UserModel.fromJson(userMap);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('cached_user_json', jsonEncode(userMap));
        await OfflineSyncService().setActiveUser(_user?.id);
        OfflineSyncService().markOnline();
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error fetching rep me details: $e');
    }
  }

  Future<void> updateFcmToken(String token) async {
    try {
      final response = await _dioClient.post(
        ApiRoutes.updateFcmTokenUrl,
        data: {"fcm_token": token},
      );
      debugPrint('FCM token registered on backend: ${response.statusCode}');
    } catch (e) {
      debugPrint('Failed to update FCM token on backend: $e');
    }
  }

  /// Restores a previously authenticated rep session directly from local cache
  /// when the app is launched without internet connectivity.
  Future<bool> restoreOfflineSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token');
      final cachedUserRaw = prefs.getString('cached_user_json');
      if (token == null ||
          token.isEmpty ||
          cachedUserRaw == null ||
          cachedUserRaw.isEmpty) {
        return false;
      }

      final cachedMap = Map<String, dynamic>.from(
        jsonDecode(cachedUserRaw) as Map,
      );
      _adoptToken(token);
      _user = UserModel.fromJson(cachedMap);
      await OfflineSyncService().setActiveUser(_user?.id);
      OfflineSyncService().markOffline();
      _isLoggedIn = true;
      notifyListeners();
      debugPrint('Restored offline rep session for ${_user?.name}');
      return true;
    } catch (e) {
      debugPrint('Failed to restore offline session: $e');
      return false;
    }
  }

  Future<void> checkHealth() async {
    try {
      final response = await _dioClient.get(
        ApiRoutes.CHECKHEALTH,
        options: Options(
          sendTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 6),
        ),
      );
      if (response.statusCode == 200) {
        debugPrint('Health check successful');
      } else {
        throw Exception('Failed to check health: ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Failed to check health: $e');
    }
  }

  Future<void> logout() async {
    try {
      await _dioClient.post(ApiRoutes.logoutUrl);
    } catch (e) {
      debugPrint('Logout API error (proceeding with local cleanup): $e');
    } finally {
      _isLoggedIn = false;
      _user = null;
      _sessionToken = null;
      sessionRevision++;
      _dioClient.clearAuthToken();
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('auth_token');
      await prefs.remove('cached_user_json');
      await OfflineSyncService().setActiveUser(null);
      notifyListeners();
    }
  }
}
