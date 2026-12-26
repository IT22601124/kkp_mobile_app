import 'package:flutter/material.dart';
import 'package:kkp_rep_mobile_app/dio/dio_client.dart';
import 'package:kkp_rep_mobile_app/models/branch_stock_model.dart';
import 'package:kkp_rep_mobile_app/models/item_model.dart';
import 'package:kkp_rep_mobile_app/models/rep_stock_model.dart';
import 'package:kkp_rep_mobile_app/resources/api_routes.dart';
import 'package:kkp_rep_mobile_app/services/notification_service.dart';
import 'package:kkp_rep_mobile_app/services/offline_sync_service.dart';

class ItemProvider extends ChangeNotifier {
  bool isLoading = false;
  final DioClient _dioClient = DioClient();
  List<ItemModel> listItems = [];
  List<RepStockModel> listRepStocks = [];
  List<dynamic> listStockRequests = [];
  List<BranchStockModel> listBranchStocks = [];
  int? _repStocksRepId;
  bool _hasLoadedRepStocks = false;

  ItemProvider() {
    NotificationService().onStockUpdateReceived = () {
      debugPrint(
        'Stock push notification received. Refreshing stock and requisitions...',
      );
      if (_repStocksRepId != null && _repStocksRepId! > 0) {
        getRepStocks(_repStocksRepId!);
      }
      getStockRequests();
      getBranchStocks();
    };
  }

  int? get repStocksRepId => _repStocksRepId;

  bool hasLoadedRepStocksFor(int repId) {
    return _hasLoadedRepStocks && _repStocksRepId == repId;
  }

  Future<List<RepStockModel>> loadRepStocksIfNeeded(int repId) {
    if (hasLoadedRepStocksFor(repId)) {
      return Future.value(listRepStocks);
    }
    return getRepStocks(repId);
  }

  Future<List<ItemModel>> getItems() async {
    isLoading = true;
    notifyListeners();
    try {
      dynamic response;
      try {
        response = await _dioClient.get(ApiRoutes.getItemsUrl);
      } catch (_) {
        debugPrint('Failed to connect to API, fallback to mock data if empty');
      }

      if (response != null && response.statusCode == 200) {
        final data = response.data;
        List<dynamic> itemsJson = [];

        if (data is List) {
          itemsJson = data;
        } else if (data is Map) {
          if (data.containsKey('data')) {
            final nestedData = data['data'];
            if (nestedData is List) {
              itemsJson = nestedData;
            } else if (nestedData is Map &&
                nestedData.containsKey('items') &&
                nestedData['items'] is List) {
              itemsJson = nestedData['items'];
            } else if (nestedData is Map &&
                nestedData.containsKey('products') &&
                nestedData['products'] is List) {
              itemsJson = nestedData['products'];
            }
          } else if (data.containsKey('items') && data['items'] is List) {
            itemsJson = data['items'];
          } else if (data.containsKey('products') && data['products'] is List) {
            itemsJson = data['products'];
          }
        }

        debugPrint('Fetched ${itemsJson.length} items from API');

        listItems = itemsJson
            .map((json) => ItemModel.fromJson(Map<String, dynamic>.from(json)))
            .toList();
        OfflineSyncService().markOnline();
        await OfflineSyncService().saveCache('items_catalog', itemsJson);

        notifyListeners();
        return listItems;
      }

      if (listItems.isEmpty) {
        final cached = await OfflineSyncService().readCache('items_catalog');
        if (cached is List) {
          listItems = cached
              .whereType<Map>()
              .map(
                (json) => ItemModel.fromJson(Map<String, dynamic>.from(json)),
              )
              .toList();
          notifyListeners();
        }
      }
      return listItems;
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        OfflineSyncService().markOffline();
        final cached = await OfflineSyncService().readCache('items_catalog');
        if (cached is List) {
          listItems = cached
              .whereType<Map>()
              .map(
                (json) => ItemModel.fromJson(Map<String, dynamic>.from(json)),
              )
              .toList();
          notifyListeners();
          return listItems;
        }
      }
      debugPrint('Error fetching items: $e');
      return listItems;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  void loadMockItems() {
    listItems = [];
    notifyListeners();
  }

  /// Deducts sold quantities locally after an offline sale is queued so reps
  /// cannot accidentally oversell handheld stock before reconnection.
  void applyLocalSaleDeduction(List<Map<String, dynamic>> soldItems) {
    if (soldItems.isEmpty || listRepStocks.isEmpty) return;
    bool changed = false;
    final updated = List<RepStockModel>.from(listRepStocks);
    for (final sold in soldItems) {
      final itemId = sold['item_id'];
      int remainingToDeduct = (sold['quantity'] as num?)?.toInt() ?? 0;
      if (itemId == null || remainingToDeduct <= 0) continue;
      for (int i = 0; i < updated.length && remainingToDeduct > 0; i++) {
        final stock = updated[i];
        if (stock.itemId != itemId) continue;
        final taken = remainingToDeduct > stock.quantity
            ? stock.quantity
            : remainingToDeduct;
        final newQty = (stock.quantity - taken).clamp(0, 9999999);
        updated[i] = RepStockModel(
          id: stock.id,
          repId: stock.repId,
          branchId: stock.branchId,
          itemId: stock.itemId,
          quantity: newQty,
          reservedQuantity: stock.reservedQuantity,
          unitCost: stock.unitCost,
          unitPrice: stock.unitPrice,
          totalValue: newQty * stock.unitPrice,
          batchNumber: stock.batchNumber,
          status: stock.status,
          itemCode: stock.itemCode,
          itemName: stock.itemName,
          category: stock.category,
          unit: stock.unit,
        );
        remainingToDeduct -= taken;
        changed = true;
      }
    }
    if (changed) {
      listRepStocks = updated;
      notifyListeners();
    }
  }

  List<RepStockModel> _parseRepStockGroups(List<dynamic> listData) {
    List<RepStockModel> parsedStocks = [];
    for (var stockGroup in listData) {
      if (stockGroup is Map) {
        final groupMap = Map<String, dynamic>.from(stockGroup);
        final parentStatus = groupMap['status']?.toString() ?? 'ACTIVE';
        final repIdVal = groupMap['rep_id'];
        final branchIdVal = groupMap['branch_id'];

        if (groupMap.containsKey('items') && groupMap['items'] is List) {
          for (var itemEntry in (groupMap['items'] as List)) {
            if (itemEntry is Map) {
              final itemMap = Map<String, dynamic>.from(itemEntry);
              itemMap['rep_id'] = itemMap['rep_id'] ?? repIdVal;
              itemMap['branch_id'] = itemMap['branch_id'] ?? branchIdVal;
              itemMap['status'] = itemMap['status'] ?? parentStatus;
              itemMap['id'] = itemMap['id'] ?? groupMap['id'];
              parsedStocks.add(RepStockModel.fromJson(itemMap));
            }
          }
        } else {
          parsedStocks.add(RepStockModel.fromJson(groupMap));
        }
      }
    }
    return parsedStocks;
  }

  Future<List<RepStockModel>> getRepStocks(int repId) async {
    if (repId <= 0) {
      debugPrint('getRepStocks skipped: invalid repId $repId');
      return listRepStocks;
    }

    if (_repStocksRepId != repId) {
      _repStocksRepId = repId;
      _hasLoadedRepStocks = false;
      listRepStocks = [];
    }

    isLoading = true;
    notifyListeners();
    try {
      final response = await _dioClient.get('${ApiRoutes.repStocksUrl}/$repId');
      if (response.statusCode == 200) {
        final data = response.data;
        List<dynamic> listData = [];
        if (data is Map && data.containsKey('data') && data['data'] is List) {
          listData = data['data'];
        } else if (data is List) {
          listData = data;
        }

        listRepStocks = _parseRepStockGroups(listData);
        _hasLoadedRepStocks = true;
        OfflineSyncService().markOnline();
        await OfflineSyncService().saveCache('rep_stocks_$repId', listData);
        debugPrint(
          'Fetched ${listRepStocks.length} flattened rep stock items for rep #$repId',
        );
        notifyListeners();
        return listRepStocks;
      }
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        OfflineSyncService().markOffline();
        final cached = await OfflineSyncService().readCache(
          'rep_stocks_$repId',
        );
        if (cached is List) {
          listRepStocks = _parseRepStockGroups(cached);
          _hasLoadedRepStocks = true;
          notifyListeners();
          return listRepStocks;
        }
      }
      debugPrint('Error fetching rep stocks: $e');
    } finally {
      isLoading = false;
      notifyListeners();
    }
    return listRepStocks;
  }

  Future<List<dynamic>> getStockRequests() async {
    try {
      dynamic response;
      try {
        response = await _dioClient.get(ApiRoutes.stockRequestsUrl);
      } catch (_) {
        response = await _dioClient.get('stock-requests');
      }

      if (response != null && response.statusCode == 200) {
        final data = response.data;
        List<dynamic> listData = [];
        if (data is Map && data.containsKey('data') && data['data'] is List) {
          listData = data['data'];
        } else if (data is List) {
          listData = data;
        }
        listStockRequests = listData;
        OfflineSyncService().markOnline();
        await OfflineSyncService().saveCache('stock_requests', listData);
        notifyListeners();
        return listStockRequests;
      }
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        OfflineSyncService().markOffline();
        final cached = await OfflineSyncService().readCache('stock_requests');
        if (cached is List) {
          listStockRequests = cached;
          notifyListeners();
          return listStockRequests;
        }
      }
      debugPrint('Error fetching stock requests: $e');
    }
    return listStockRequests;
  }

  Future<List<BranchStockModel>> getBranchStocks() async {
    try {
      final response = await _dioClient.get('stocks/branch');
      if (response.statusCode == 200) {
        final data = response.data;
        List<dynamic> listData = [];
        if (data is Map && data.containsKey('data') && data['data'] is List) {
          listData = data['data'];
        } else if (data is List) {
          listData = data;
        }

        listBranchStocks = listData
            .map((e) => BranchStockModel.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        OfflineSyncService().markOnline();
        await OfflineSyncService().saveCache('branch_stocks', listData);
        notifyListeners();
        return listBranchStocks;
      }
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        OfflineSyncService().markOffline();
        final cached = await OfflineSyncService().readCache('branch_stocks');
        if (cached is List) {
          listBranchStocks = cached
              .whereType<Map>()
              .map(
                (e) => BranchStockModel.fromJson(Map<String, dynamic>.from(e)),
              )
              .toList();
          notifyListeners();
          return listBranchStocks;
        }
      }
      debugPrint('Error fetching branch stocks: $e');
    }
    return listBranchStocks;
  }
}
