import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:kkp_rep_mobile_app/dio/dio_client.dart';
import 'package:kkp_rep_mobile_app/models/credit_limit_request_model.dart';
import 'package:kkp_rep_mobile_app/models/route_model.dart';
import 'package:kkp_rep_mobile_app/models/shop_model.dart';
import 'package:kkp_rep_mobile_app/resources/api_routes.dart';
import 'package:kkp_rep_mobile_app/services/notification_service.dart';
import 'package:kkp_rep_mobile_app/services/offline_sync_service.dart';

class ShopProvider extends ChangeNotifier {
  bool isLoading = false;
  bool isLoadingCreditLimitRequests = false;
  bool lastOperationQueuedOffline = false;
  String? routeErrorMessage;
  String? lastCreditError;
  final DioClient _dioClient = DioClient();
  List<ShopModel> listShops = [];
  List<ShopModel> todayVisitedShops = [];
  List<ShopModel> creditShops = [];
  List<RouteModel> listRoutes = [];
  List<CreditLimitRequestModel> creditLimitRequests = [];
  bool _hasLoadedRouteShops = false;
  bool _hasLoadedTodayVisitedShops = false;
  bool _hasLoadedCreditShops = false;
  String? _visitedShopsDate;

  ShopProvider() {
    NotificationService().onShopUpdateReceived = () {
      debugPrint(
        'Shop push notification received. Refreshing shops and routes...',
      );
      getMyShops();
      getRoutes();
      getTodayVisitedShops();
      getCreditShops();
      getCreditLimitRequests();
    };
  }

  bool get hasLoadedRouteShops => _hasLoadedRouteShops;
  bool get hasLoadedCreditShops => _hasLoadedCreditShops;
  bool get hasLoadedTodayVisitedShops =>
      _hasLoadedTodayVisitedShops && _visitedShopsDate == _todayKey;

  double get totalCreditOutstanding =>
      creditShops.fold(0.0, (sum, s) => sum + s.currentCreditBalance);

  Future<List<ShopModel>> loadCreditShopsIfNeeded() {
    if (_hasLoadedCreditShops) {
      return Future.value(creditShops);
    }
    return getCreditShops();
  }

  String get _todayKey {
    final now = DateTime.now();
    return DateTime(
      now.year,
      now.month,
      now.day,
    ).toIso8601String().split('T').first;
  }

  Future<List<ShopModel>> loadRouteShopsIfNeeded({int? routeId}) {
    if (_hasLoadedRouteShops && routeId == null) {
      return Future.value(listShops);
    }
    return getShopsByRoute(routeId: routeId);
  }

  Future<List<ShopModel>> loadTodayVisitedShopsIfNeeded() {
    if (hasLoadedTodayVisitedShops) {
      return Future.value(todayVisitedShops);
    }
    return getTodayVisitedShops();
  }

  Future<ShopModel?> createShop({
    required String shopName,
    required String ownerName,
    required String phone,
    required String address,
    required int routeId,
    required double latitude,
    required double longitude,
    String? shopCode,
  }) async {
    isLoading = true;
    lastOperationQueuedOffline = false;
    notifyListeners();
    final payload = <String, dynamic>{
      "shop_name": shopName,
      "owner_name": ownerName,
      "phone": phone,
      "address": address,
      "route_id": routeId,
      "latitude": latitude,
      "longitude": longitude,
      if (shopCode != null && shopCode.trim().isNotEmpty)
        "shop_code": shopCode.trim(),
    };
    try {
      final response = await _dioClient.post(
        ApiRoutes.createShopUrl,
        data: payload,
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        OfflineSyncService().markOnline();
        final data = response.data;
        ShopModel? newShop;
        if (data is Map) {
          if (data.containsKey('data') && data['data'] is Map) {
            newShop = ShopModel.fromJson(data['data']);
          } else {
            newShop = ShopModel.fromJson(Map<String, dynamic>.from(data));
          }
        }

        if (newShop != null) {
          listShops.insert(0, newShop);
          notifyListeners();
          return newShop;
        }
      }
      return null;
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        await OfflineSyncService().enqueue(
          type: SyncItemType.createShop,
          title: 'New Shop • $shopName',
          subtitle: ownerName.isNotEmpty ? 'Owner: $ownerName' : address,
          payload: payload,
        );
        final localShop = ShopModel(
          id: -DateTime.now().millisecondsSinceEpoch,
          routeId: routeId,
          shopCode: 'PENDING-SYNC',
          shopName: shopName,
          ownerName: ownerName,
          phone: phone,
          address: address,
          latitude: latitude,
          longitude: longitude,
          creditLimit: 0.0,
          currentCreditBalance: 0.0,
          status: 'PENDING SYNC',
        );
        listShops.insert(0, localShop);
        lastOperationQueuedOffline = true;
        notifyListeners();
        return localShop;
      }
      debugPrint('Create shop error: $e');
      rethrow;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<ShopModel?> updateShop({
    required int shopId,
    required String shopName,
    required String ownerName,
    required String phone,
    required String address,
    required int routeId,
    required double latitude,
    required double longitude,
    String? shopCode,
  }) async {
    isLoading = true;
    notifyListeners();
    try {
      final response = await _dioClient.put(
        '${ApiRoutes.createShopUrl}/$shopId',
        data: {
          "shop_name": shopName,
          "owner_name": ownerName,
          "phone": phone,
          "address": address,
          "route_id": routeId,
          "latitude": latitude,
          "longitude": longitude,
          if (shopCode != null && shopCode.trim().isNotEmpty)
            "shop_code": shopCode.trim(),
        },
      );

      if (response.statusCode == 200) {
        final data = response.data;
        ShopModel? updatedShop;
        if (data is Map) {
          if (data.containsKey('data') && data['data'] is Map) {
            updatedShop = ShopModel.fromJson(data['data']);
          } else {
            updatedShop = ShopModel.fromJson(Map<String, dynamic>.from(data));
          }
        }

        if (updatedShop != null) {
          final index = listShops.indexWhere((s) => s.id == shopId);
          if (index != -1) {
            listShops[index] = updatedShop;
          }
          notifyListeners();
          return updatedShop;
        }
      }
      return null;
    } catch (e) {
      debugPrint('Update shop error: $e');
      rethrow;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<List<CreditLimitRequestModel>> getCreditLimitRequests({
    int? shopId,
    String? status,
  }) async {
    isLoadingCreditLimitRequests = true;
    notifyListeners();
    try {
      final queryParams = <String, dynamic>{};
      if (shopId != null) queryParams['shop_id'] = shopId;
      if (status != null && status.isNotEmpty) queryParams['status'] = status;

      final response = await _dioClient.get(
        ApiRoutes.creditLimitRequestsUrl,
        queryParameters: queryParams.isNotEmpty ? queryParams : null,
      );

      if (response.statusCode == 200) {
        OfflineSyncService().markOnline();
        final data = response.data;
        List<dynamic> listJson = [];
        if (data is Map && data['data'] is List) {
          listJson = data['data'];
        } else if (data is List) {
          listJson = data;
        }
        creditLimitRequests = listJson
            .whereType<Map>()
            .map(
              (m) => CreditLimitRequestModel.fromJson(
                Map<String, dynamic>.from(m),
              ),
            )
            .toList();
        await OfflineSyncService().saveCache('credit_limit_requests', listJson);
        notifyListeners();
        return creditLimitRequests;
      }
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        OfflineSyncService().markOffline();
        final cached = await OfflineSyncService().readCache(
          'credit_limit_requests',
        );
        if (cached is List) {
          creditLimitRequests = cached
              .whereType<Map>()
              .map(
                (m) => CreditLimitRequestModel.fromJson(
                  Map<String, dynamic>.from(m),
                ),
              )
              .toList();
          notifyListeners();
          return creditLimitRequests;
        }
      }
      debugPrint('Error fetching credit limit requests: $e');
    } finally {
      isLoadingCreditLimitRequests = false;
      notifyListeners();
    }
    return creditLimitRequests;
  }

  Future<CreditLimitRequestModel> requestCreditLimitChange({
    required int shopId,
    required double requestedCreditLimit,
    String? reason,
  }) async {
    try {
      final response = await _dioClient.post(
        '${ApiRoutes.createShopUrl}/$shopId/credit-limit-requests',
        data: {
          'requested_credit_limit': requestedCreditLimit,
          if (reason != null && reason.trim().isNotEmpty)
            'reason': reason.trim(),
        },
      );

      OfflineSyncService().markOnline();
      final rawData = response.data is Map && response.data['data'] is Map
          ? Map<String, dynamic>.from(response.data['data'] as Map)
          : Map<String, dynamic>.from(response.data as Map);

      final created = CreditLimitRequestModel.fromJson(rawData);
      creditLimitRequests.insert(0, created);

      // Update matching shop in memory so pending badge appears immediately.
      final idx = listShops.indexWhere((s) => s.id == shopId);
      if (idx != -1) {
        final s = listShops[idx];
        listShops[idx] = ShopModel(
          id: s.id,
          routeId: s.routeId,
          shopCode: s.shopCode,
          shopName: s.shopName,
          ownerName: s.ownerName,
          phone: s.phone,
          address: s.address,
          latitude: s.latitude,
          longitude: s.longitude,
          creditLimit: s.creditLimit,
          currentCreditBalance: s.currentCreditBalance,
          status: s.status,
          pendingCreditLimitRequestId: created.id,
          pendingRequestedCreditLimit: created.requestedCreditLimit,
          pendingCreditLimitReason: created.reason,
        );
      }
      notifyListeners();
      return created;
    } on DioException catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        OfflineSyncService().markOffline();
        throw Exception(
          'No signal. Please try submitting the credit limit request when back online.',
        );
      }
      final respData = e.response?.data;
      if (respData is Map) {
        if (respData['errors'] is Map) {
          final errors = respData['errors'] as Map;
          for (final v in errors.values) {
            if (v is List && v.isNotEmpty) {
              throw Exception(v.first.toString());
            }
          }
        }
        if (respData['message'] != null) {
          throw Exception(respData['message'].toString());
        }
      }
      throw Exception('Failed to submit credit limit request.');
    }
  }

  Future<List<ShopModel>> getTodayVisitedShops() async {
    isLoading = true;
    notifyListeners();
    try {
      final response = await _dioClient.get(ApiRoutes.todayVisitedShopsUrl);

      if (response.statusCode == 200) {
        final data = response.data;
        List<dynamic> shopsJson = [];

        if (data is Map) {
          final target = data.containsKey('data') ? data['data'] : data;
          if (target is List) {
            shopsJson = target;
          }
        } else if (data is List) {
          shopsJson = data;
        }

        todayVisitedShops = shopsJson
            .map((json) => ShopModel.fromJson(Map<String, dynamic>.from(json)))
            .toList();
        _hasLoadedTodayVisitedShops = true;
        _visitedShopsDate = _todayKey;
        OfflineSyncService().markOnline();
        await OfflineSyncService().saveCache(
          'shops_today_visited_$_todayKey',
          shopsJson,
        );

        debugPrint('Fetched ${todayVisitedShops.length} today visited shops');
        notifyListeners();
        return todayVisitedShops;
      }
      return todayVisitedShops;
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        OfflineSyncService().markOffline();
        final cached = await OfflineSyncService().readCache(
          'shops_today_visited_$_todayKey',
        );
        if (cached is List) {
          todayVisitedShops = cached
              .whereType<Map>()
              .map(
                (json) => ShopModel.fromJson(Map<String, dynamic>.from(json)),
              )
              .toList();
          _hasLoadedTodayVisitedShops = true;
          _visitedShopsDate = _todayKey;
          notifyListeners();
          return todayVisitedShops;
        }
      }
      debugPrint('Error fetching today visited shops: $e');
      return todayVisitedShops;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<List<ShopModel>> getCreditShops() async {
    isLoading = true;
    notifyListeners();
    try {
      final response = await _dioClient.get(ApiRoutes.creditShopsUrl);

      if (response.statusCode == 200) {
        final data = response.data;
        List<dynamic> shopsJson = [];

        if (data is Map) {
          final target = data.containsKey('data') ? data['data'] : data;
          if (target is List) {
            shopsJson = target;
          }
        } else if (data is List) {
          shopsJson = data;
        }

        creditShops = shopsJson
            .map((json) => ShopModel.fromJson(Map<String, dynamic>.from(json)))
            .toList();
        _hasLoadedCreditShops = true;
        OfflineSyncService().markOnline();
        await OfflineSyncService().saveCache('shops_credit', shopsJson);

        debugPrint('Fetched ${creditShops.length} credit shops');
        notifyListeners();
        return creditShops;
      }
      return creditShops;
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        OfflineSyncService().markOffline();
        final cached = await OfflineSyncService().readCache('shops_credit');
        if (cached is List) {
          creditShops = cached
              .whereType<Map>()
              .map(
                (json) => ShopModel.fromJson(Map<String, dynamic>.from(json)),
              )
              .toList();
          _hasLoadedCreditShops = true;
          notifyListeners();
          return creditShops;
        }
      }
      debugPrint('Error fetching credit shops: $e');
      return creditShops;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<String> _uploadCreditSlip(String filePath) async {
    final formData = FormData.fromMap({
      'slip': await MultipartFile.fromFile(filePath),
    });
    final response = await _dioClient.post(
      ApiRoutes.uploadBankSlipUrl,
      data: formData,
    );
    if (response.statusCode == 200 || response.statusCode == 201) {
      final data = response.data;
      if (data is Map && data['data'] is Map) {
        final path = data['data']['path']?.toString();
        if (path != null && path.isNotEmpty) return path;
      }
      if (data is Map && data['path'] != null) {
        return data['path'].toString();
      }
    }
    throw Exception('Failed to upload payment slip.');
  }

  Future<bool> settleCredit({
    required int shopId,
    required double amount,
    String? shopName,
    String paymentType = 'CASH',
    int? bankAccountId,
    String? referenceNumber,
    String? bankSlip,
    String? bankSlipFilePath,
  }) async {
    isLoading = true;
    lastOperationQueuedOffline = false;
    lastCreditError = null;
    notifyListeners();
    final requestKey = OfflineSyncService.generateUuidV4();
    final normalizedType = paymentType.trim().toUpperCase();
    final trimmedRef = referenceNumber?.trim();
    String? resolvedSlip =
        (bankSlip != null && bankSlip.trim().isNotEmpty) ? bankSlip.trim() : null;

    try {
      if (resolvedSlip == null &&
          bankSlipFilePath != null &&
          bankSlipFilePath.isNotEmpty) {
        resolvedSlip = await _uploadCreditSlip(bankSlipFilePath);
      }

      final payload = <String, dynamic>{
        'amount': amount,
        'request_key': requestKey,
        'payment_type': normalizedType,
        'bank_account_id': ?bankAccountId,
        if (trimmedRef != null && trimmedRef.isNotEmpty)
          'reference_number': trimmedRef,
        if (resolvedSlip != null && resolvedSlip.isNotEmpty)
          'bank_slip': resolvedSlip,
      };

      final response = await _dioClient.post(
        '${ApiRoutes.settleCreditUrl}/$shopId/settle-credit',
        data: payload,
      );

      if (response.statusCode == 200) {
        OfflineSyncService().markOnline();
        // Immediately reflect returned shop balance in listShops before full refresh
        final rawData = response.data is Map && response.data['data'] is Map
            ? Map<String, dynamic>.from(response.data['data'] as Map)
            : null;
        if (rawData != null) {
          final updated = ShopModel.fromJson(rawData);
          final listIdx = listShops.indexWhere((s) => s.id == shopId);
          if (listIdx != -1) {
            listShops[listIdx] = updated;
          }
          final visitedIdx =
              todayVisitedShops.indexWhere((s) => s.id == shopId);
          if (visitedIdx != -1) {
            todayVisitedShops[visitedIdx] = updated;
          }
        }
        await Future.wait([
          getCreditShops(),
          getShopsByRoute().catchError((_) => listShops),
        ]);
        return true;
      }
      lastCreditError = 'Failed to record credit settlement.';
      return false;
    } on DioException catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        final persistedSlipPath = (resolvedSlip == null &&
                bankSlipFilePath != null &&
                bankSlipFilePath.isNotEmpty)
            ? await OfflineSyncService().persistSlipFileForOffline(
                bankSlipFilePath,
              )
            : null;
        final methodLabel = normalizedType == 'ONLINE'
            ? 'Bank Transfer'
            : (normalizedType == 'CHEQUE' ? 'Cheque' : 'Cash');
        await OfflineSyncService().enqueue(
          id: requestKey,
          type: SyncItemType.settleCredit,
          title: 'Credit ($methodLabel) • ${shopName ?? 'Shop #$shopId'}',
          subtitle: 'LKR ${amount.toStringAsFixed(2)}',
          payload: {
            'shop_id': shopId,
            'amount': amount,
            'request_key': requestKey,
            'payment_type': normalizedType,
            'bank_account_id': ?bankAccountId,
            if (trimmedRef != null && trimmedRef.isNotEmpty)
              'reference_number': trimmedRef,
            if (resolvedSlip != null && resolvedSlip.isNotEmpty)
              'bank_slip': resolvedSlip,
            if (persistedSlipPath != null && persistedSlipPath.isNotEmpty)
              'bank_slip_file_path': persistedSlipPath,
          },
        );
        // Optimistically update local credit shop & route shop balances
        final idx = creditShops.indexWhere((s) => s.id == shopId);
        if (idx != -1) {
          final existing = creditShops[idx];
          final updatedDue = (existing.currentCreditBalance - amount).clamp(
            0.0,
            double.infinity,
          );
          if (updatedDue <= 0.009) {
            creditShops.removeAt(idx);
          } else {
            creditShops[idx] = existing.copyWith(
              currentCreditBalance: updatedDue,
              pendingCreditCollected:
                  existing.pendingCreditCollected + amount,
            );
          }
        }
        final listIdx = listShops.indexWhere((s) => s.id == shopId);
        if (listIdx != -1) {
          final existing = listShops[listIdx];
          final updatedDue = (existing.currentCreditBalance - amount).clamp(
            0.0,
            double.infinity,
          );
          listShops[listIdx] = existing.copyWith(
            currentCreditBalance: updatedDue,
            pendingCreditCollected: existing.pendingCreditCollected + amount,
          );
        }
        lastOperationQueuedOffline = true;
        notifyListeners();
        return true;
      }
      final resData = e.response?.data;
      if (resData is Map) {
        final errors = resData['errors'];
        if (errors is Map && errors.isNotEmpty) {
          final first = errors.values.first;
          if (first is List && first.isNotEmpty) {
            lastCreditError = first.first.toString();
          } else if (first != null) {
            lastCreditError = first.toString();
          }
        }
        lastCreditError ??=
            resData['message']?.toString() ??
            'Failed to record credit settlement.';
      } else {
        lastCreditError = 'Failed to record credit settlement.';
      }
      debugPrint('Settle credit error: $e');
      return false;
    } catch (e) {
      lastCreditError = 'Failed to record credit settlement.';
      debugPrint('Settle credit error: $e');
      return false;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<List<ShopModel>> getShopsByRoute({int? routeId}) async {
    isLoading = true;
    routeErrorMessage = null;
    notifyListeners();
    try {
      final response = await _dioClient.get(
        ApiRoutes.shopsByRouteUrl,
        queryParameters: routeId != null ? {'route_id': routeId} : null,
      );

      if (response.statusCode == 200) {
        final data = response.data;
        List<dynamic> shopsJson = [];

        if (data is Map) {
          final target = data.containsKey('data') ? data['data'] : data;
          if (target is List) {
            shopsJson = target;
          } else if (target is Map) {
            if (target.containsKey('shops') && target['shops'] is List) {
              shopsJson = target['shops'];
            } else if (target.isNotEmpty &&
                (target.containsKey('id') ||
                    target.containsKey('shop_name') ||
                    target.containsKey('shop_code') ||
                    target.containsKey('shopName'))) {
              shopsJson = [target];
            }
          }
        } else if (data is List) {
          shopsJson = data;
        }

        listShops = shopsJson
            .map((json) => ShopModel.fromJson(Map<String, dynamic>.from(json)))
            .toList();
        _hasLoadedRouteShops = routeId == null;
        OfflineSyncService().markOnline();
        await OfflineSyncService().saveCache(
          'shops_route_${routeId ?? 'assigned'}',
          shopsJson,
        );

        notifyListeners();
        return listShops;
      }
      return listShops;
    } on DioException catch (e) {
      final resData = e.response?.data;
      if (e.response?.statusCode == 422 ||
          (resData is Map &&
              (resData['message']?.toString().contains('assigned route') ??
                  false))) {
        routeErrorMessage =
            'You are not assigned to a route, please contact admin';
        debugPrint('Route error: $routeErrorMessage');
        throw Exception(
          'You are not assigned to a route, please contact admin',
        );
      }
      if (OfflineSyncService.isNetworkError(e)) {
        OfflineSyncService().markOffline();
        final cached = await OfflineSyncService().readCache(
          'shops_route_${routeId ?? 'assigned'}',
        );
        if (cached is List) {
          listShops = cached
              .whereType<Map>()
              .map(
                (json) => ShopModel.fromJson(Map<String, dynamic>.from(json)),
              )
              .toList();
          _hasLoadedRouteShops = routeId == null;
          notifyListeners();
          return listShops;
        }
      }
      debugPrint('Error fetching shops by route: $e');
      return listShops;
    } catch (e) {
      debugPrint('Error fetching shops by route: $e');
      return listShops;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<List<ShopModel>> getMyShops({int? routeId}) async {
    return await getShopsByRoute(routeId: routeId);
  }

  Future<List<RouteModel>> getRoutes() async {
    try {
      final response = await _dioClient.get(ApiRoutes.routesUrl);
      if (response.statusCode == 200) {
        final data = response.data;
        List<dynamic> routesJson = [];

        if (data is List) {
          routesJson = data;
        } else if (data is Map) {
          if (data.containsKey('data') && data['data'] is List) {
            routesJson = data['data'];
          } else if (data.containsKey('routes') && data['routes'] is List) {
            routesJson = data['routes'];
          }
        }

        listRoutes = routesJson
            .map((json) => RouteModel.fromJson(Map<String, dynamic>.from(json)))
            .toList();
        OfflineSyncService().markOnline();
        await OfflineSyncService().saveCache('routes', routesJson);

        debugPrint('Fetched ${listRoutes.length} routes from API');
        notifyListeners();
        return listRoutes;
      }
      return listRoutes;
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        OfflineSyncService().markOffline();
        final cached = await OfflineSyncService().readCache('routes');
        if (cached is List) {
          listRoutes = cached
              .whereType<Map>()
              .map(
                (json) => RouteModel.fromJson(Map<String, dynamic>.from(json)),
              )
              .toList();
          notifyListeners();
          return listRoutes;
        }
      }
      debugPrint('Error fetching routes: $e');
      return listRoutes;
    }
  }

  Future<bool> deleteShop(int id) async {
    isLoading = true;
    notifyListeners();
    try {
      final response = await _dioClient.delete(
        '${ApiRoutes.deleteShopUrl}/$id',
      );

      if (response.statusCode == 200) {
        listShops.removeWhere((shop) => shop.id == id);
        notifyListeners();
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Delete shop error: $e');
      return false;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }
}
