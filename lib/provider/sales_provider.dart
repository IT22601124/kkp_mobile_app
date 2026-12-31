import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:kkp_rep_mobile_app/dio/dio_client.dart';
import 'package:kkp_rep_mobile_app/resources/api_routes.dart';
import 'package:kkp_rep_mobile_app/services/offline_sync_service.dart';

class SalesProvider extends ChangeNotifier {
  bool isLoading = false;
  final DioClient _dioClient = DioClient();
  Map<String, dynamic>? lastCreatedSale;
  List<Map<String, dynamic>> listSales = [];
  String? _salesStartDate;
  String? _salesEndDate;
  bool _hasLoadedSales = false;

  bool hasLoadedSales({String? startDate, String? endDate}) {
    return _hasLoadedSales &&
        _salesStartDate == startDate &&
        _salesEndDate == endDate;
  }

  List<Map<String, dynamic>> salesForRange({
    String? startDate,
    String? endDate,
  }) {
    if (!hasLoadedSales(startDate: startDate, endDate: endDate)) {
      return const [];
    }
    return listSales;
  }

  Future<List<Map<String, dynamic>>> loadSalesIfNeeded({
    String? startDate,
    String? endDate,
  }) {
    if (hasLoadedSales(startDate: startDate, endDate: endDate)) {
      return Future.value(listSales);
    }
    return getSales(startDate: startDate, endDate: endDate);
  }

  Future<String> uploadBankSlip(String filePath) async {
    final normalizedPath = filePath.replaceAll('\\', '/');
    final fileName = normalizedPath.split('/').last;
    final formData = FormData.fromMap({
      'bank_slip': await MultipartFile.fromFile(
        filePath,
        filename: fileName.isNotEmpty ? fileName : 'bank_slip.jpg',
      ),
    });

    final response = await _dioClient.post(
      ApiRoutes.uploadBankSlipUrl,
      data: formData,
    );

    if (response.statusCode == 200 || response.statusCode == 201) {
      final body = response.data;
      String? slipPath;
      if (body is Map) {
        final data = body['data'] is Map ? body['data'] as Map : body;
        slipPath = (data['slip_path'] ?? data['path'] ?? data['slip_image'])
            ?.toString();
      }
      if (slipPath != null && slipPath.isNotEmpty) {
        return slipPath;
      }
    }

    throw Exception('Server did not return a stored bank slip path.');
  }

  Future<Map<String, dynamic>?> createSale({
    required int shopId,
    String? shopName,
    int? branchId,
    int? dsrTripId,
    String? saleDate,
    required String paymentType,
    int? bankAccountId,
    String? referenceNumber,
    String? bankSlip,
    String? bankSlipFilePath,
    String? paymentDueDate,
    String status = 'COMPLETED',
    double discount = 0.0,
    double tax = 0.0,
    required double paidAmount,
    String? notes,
    required List<Map<String, dynamic>> items,
    List<Map<String, dynamic>>? payments,
  }) async {
    isLoading = true;
    notifyListeners();
    final requestKey = OfflineSyncService.generateUuidV4();
    final effectiveSaleDate =
        saleDate ?? DateTime.now().toString().split('.').first;
    double roundCurrency(double value) => (value * 100).round() / 100.0;
    final subtotal = roundCurrency(
      items.fold<double>(
        0.0,
        (sum, it) =>
            sum +
            (((it['quantity'] as num?)?.toDouble() ?? 0.0) *
                ((it['unit_price'] as num?)?.toDouble() ?? 0.0)),
      ),
    );
    final roundedDiscount = roundCurrency(discount);
    final roundedTax = roundCurrency(tax);
    final computedTotal = roundCurrency(
      (subtotal - roundedDiscount + roundedTax).clamp(0.0, double.infinity),
    );
    final roundedPaidAmount = roundCurrency(paidAmount);

    try {
      String? resolvedBankSlip = bankSlip;
      if ((resolvedBankSlip == null ||
              resolvedBankSlip.isEmpty ||
              resolvedBankSlip.startsWith('data:image/')) &&
          bankSlipFilePath != null &&
          bankSlipFilePath.isNotEmpty) {
        resolvedBankSlip = await uploadBankSlip(bankSlipFilePath);
      }

      List<Map<String, dynamic>>? resolvedPayments;
      if (payments != null && payments.isNotEmpty) {
        resolvedPayments = [];
        for (final entry in payments) {
          final copy = Map<String, dynamic>.from(entry);
          final localFilePath = copy.remove('slip_file_path')?.toString();
          final existingSlip = copy['slip_image']?.toString();
          if ((existingSlip == null || existingSlip.isEmpty) &&
              localFilePath != null &&
              localFilePath.isNotEmpty) {
            copy['slip_image'] = await uploadBankSlip(localFilePath);
          }
          resolvedPayments.add(copy);
        }
      }

      final payload = <String, dynamic>{
        'request_key': requestKey,
        'shop_id': shopId,
        'branch_id': ?branchId,
        'dsr_trip_id': ?dsrTripId,
        'sale_date': effectiveSaleDate,
        'payment_type': paymentType,
        'bank_account_id': ?bankAccountId,
        if (referenceNumber != null && referenceNumber.isNotEmpty)
          'reference_number': referenceNumber,
        if (resolvedBankSlip != null && resolvedBankSlip.isNotEmpty)
          'bank_slip': resolvedBankSlip,
        if (paymentDueDate != null && paymentDueDate.isNotEmpty)
          'payment_due_date': paymentDueDate,
        'status': status,
        'discount': roundedDiscount,
        'tax': roundedTax,
        'paid_amount': roundedPaidAmount,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
        'items': items,
        if (resolvedPayments != null && resolvedPayments.isNotEmpty)
          'payments': resolvedPayments,
      };

      final response = await _dioClient.post(ApiRoutes.salesUrl, data: payload);

      if (response.statusCode == 200 || response.statusCode == 201) {
        OfflineSyncService().markOnline();
        final data = response.data;
        Map<String, dynamic>? createdSale;
        if (data is Map) {
          if (data.containsKey('data') && data['data'] is Map) {
            createdSale = Map<String, dynamic>.from(data['data']);
          } else {
            createdSale = Map<String, dynamic>.from(data);
          }
        }
        lastCreatedSale = {...payload, ...?createdSale};
        _addCreatedSaleToLoadedRange();
        notifyListeners();
        return lastCreatedSale;
      }
      return null;
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        final persistedSlipPath = await OfflineSyncService()
            .persistSlipFileForOffline(bankSlipFilePath);

        List<Map<String, dynamic>>? offlinePayments;
        if (payments != null && payments.isNotEmpty) {
          offlinePayments = [];
          for (final entry in payments) {
            final copy = Map<String, dynamic>.from(entry);
            final splitLocal = copy['slip_file_path']?.toString();
            if (splitLocal != null && splitLocal.isNotEmpty) {
              copy['slip_file_path'] = await OfflineSyncService()
                  .persistSlipFileForOffline(splitLocal);
            }
            offlinePayments.add(copy);
          }
        }

        final queuePayload = <String, dynamic>{
          'request_key': requestKey,
          'shop_id': shopId,
          'branch_id': ?branchId,
          'dsr_trip_id': ?dsrTripId,
          'sale_date': effectiveSaleDate,
          'payment_type': paymentType,
          'bank_account_id': ?bankAccountId,
          if (referenceNumber != null && referenceNumber.isNotEmpty)
            'reference_number': referenceNumber,
          if (bankSlip != null && bankSlip.isNotEmpty) 'bank_slip': bankSlip,
          if (persistedSlipPath != null && persistedSlipPath.isNotEmpty)
            'bank_slip_file_path': persistedSlipPath,
          if (paymentDueDate != null && paymentDueDate.isNotEmpty)
            'payment_due_date': paymentDueDate,
          'status': status,
          'discount': roundedDiscount,
          'tax': roundedTax,
          'paid_amount': roundedPaidAmount,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
          'items': items,
          if (offlinePayments != null && offlinePayments.isNotEmpty)
            'payments': offlinePayments,
        };

        await OfflineSyncService().enqueue(
          id: requestKey,
          type: SyncItemType.createSale,
          title: 'Sale • ${shopName ?? 'Shop #$shopId'}',
          subtitle:
              '$paymentType • LKR ${computedTotal.toStringAsFixed(2)} (${items.length} item${items.length == 1 ? '' : 's'})',
          payload: queuePayload,
        );

        final offlineSaleCode =
            'OFFLINE-${requestKey.substring(0, 8).toUpperCase()}';
        lastCreatedSale = {
          ...queuePayload,
          'sale_code': offlineSaleCode,
          'total_amount': computedTotal,
          'due_amount': roundCurrency(
            (computedTotal - roundedPaidAmount).clamp(0.0, double.infinity),
          ),
          'offline_queued': true,
        };
        _addCreatedSaleToLoadedRange();
        notifyListeners();
        return lastCreatedSale;
      }

      debugPrint('Create sale error: $e');
      rethrow;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<List<Map<String, dynamic>>> getSales({
    String? startDate,
    String? endDate,
  }) async {
    isLoading = true;
    notifyListeners();
    try {
      final queryParams = <String, dynamic>{};
      if (startDate != null) queryParams['start_date'] = startDate;
      if (endDate != null) queryParams['end_date'] = endDate;

      final response = await _dioClient.get(
        ApiRoutes.salesUrl,
        queryParameters: queryParams,
      );
      if (response.statusCode == 200) {
        final data = response.data;
        List<dynamic> salesJson = [];
        if (data is Map) {
          final target = data.containsKey('data') ? data['data'] : data;
          if (target is List) {
            salesJson = target;
          } else if (target is Map && target.containsKey('data')) {
            // Handle paginated response
            salesJson = target['data'];
          }
        } else if (data is List) {
          salesJson = data;
        }

        listSales = salesJson.map((s) => Map<String, dynamic>.from(s)).toList();
        _salesStartDate = startDate;
        _salesEndDate = endDate;
        _hasLoadedSales = true;
        OfflineSyncService().markOnline();
        await OfflineSyncService().saveCache(
          'sales_${startDate ?? 'all'}_${endDate ?? 'all'}',
          listSales,
        );
        notifyListeners();
        return listSales;
      }
      return [];
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        OfflineSyncService().markOffline();
        final cached = await OfflineSyncService().readCache(
          'sales_${startDate ?? 'all'}_${endDate ?? 'all'}',
        );
        if (cached is List) {
          listSales = cached
              .whereType<Map>()
              .map((s) => Map<String, dynamic>.from(s))
              .toList();
          _salesStartDate = startDate;
          _salesEndDate = endDate;
          _hasLoadedSales = true;
          notifyListeners();
          return listSales;
        }
      }
      debugPrint('Get sales error: $e');
      return listSales;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  void _addCreatedSaleToLoadedRange() {
    final sale = lastCreatedSale;
    if (!_hasLoadedSales || sale == null) return;

    final rawDate = (sale['sale_date'] ?? sale['created_at'])?.toString();
    final saleDate = rawDate?.split('T').first;
    if (saleDate == null || saleDate.isEmpty) return;
    if (_salesStartDate != null && saleDate.compareTo(_salesStartDate!) < 0) {
      return;
    }
    if (_salesEndDate != null && saleDate.compareTo(_salesEndDate!) > 0) {
      return;
    }

    final createdId = sale['id'];
    if (createdId != null) {
      listSales.removeWhere((entry) => entry['id'] == createdId);
    }
    listSales.insert(0, Map<String, dynamic>.from(sale));
  }

  Future<List<Map<String, dynamic>>> getShopCreditSales(int shopId) async {
    isLoading = true;
    notifyListeners();
    try {
      final response = await _dioClient.get(
        '${ApiRoutes.shopCreditSalesUrl}/$shopId/credit-sales',
      );
      if (response.statusCode == 200) {
        final data = response.data;
        List<dynamic> salesJson = [];
        if (data is Map) {
          final target = data.containsKey('data') ? data['data'] : data;
          if (target is List) {
            salesJson = target;
          }
        } else if (data is List) {
          salesJson = data;
        }

        return salesJson.map((s) => Map<String, dynamic>.from(s)).toList();
      }
      return [];
    } catch (e) {
      debugPrint('Get shop credit sales error: $e');
      return [];
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>?> getDailySettlement({String? date}) async {
    isLoading = true;
    notifyListeners();
    try {
      final now = DateTime.now();
      final resolvedDate =
          (date != null && date.trim().isNotEmpty)
              ? date.trim()
              : '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final response = await _dioClient.get(
        ApiRoutes.dailySettlementUrl,
        queryParameters: {
          'live': true,
          'date': resolvedDate,
        },
      );
      if (response.statusCode == 200) {
        final data = response.data;
        if (data is Map) {
          final target = data.containsKey('data') ? data['data'] : data;
          if (target is Map) {
            return Map<String, dynamic>.from(target);
          }
        }
      }
      return null;
    } catch (e) {
      debugPrint('Get daily settlement error: $e');
      return null;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>?> submitDailySettlement(
    Map<String, dynamic> payload,
  ) async {
    isLoading = true;
    notifyListeners();
    try {
      final response = await _dioClient.post(
        ApiRoutes.dailySettlementUrl,
        data: payload,
      );
      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = response.data;
        if (data is Map) {
          final target = data.containsKey('data') ? data['data'] : data;
          if (target is Map) {
            return Map<String, dynamic>.from(target);
          }
        }
      }
      return null;
    } catch (e) {
      debugPrint('Submit daily settlement error: $e');
      rethrow;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> transferCashToBank({
    required int bankAccountId,
    required double amount,
    required String date,
    String? slipReference,
    String? slipFilePath,
    String? notes,
  }) async {
    final requestKey = OfflineSyncService.generateUuidV4();
    String? uploadedSlipPath;
    if (slipFilePath != null && slipFilePath.isNotEmpty) {
      uploadedSlipPath = await uploadBankSlip(slipFilePath);
    }

    final payload = <String, dynamic>{
      'request_key': requestKey,
      'bank_account_id': bankAccountId,
      'amount': double.parse(amount.toStringAsFixed(2)),
      'date': date,
      if (slipReference != null && slipReference.trim().isNotEmpty)
        'slip_reference': slipReference.trim(),
      if (uploadedSlipPath != null && uploadedSlipPath.isNotEmpty)
        'deposit_slip_image': uploadedSlipPath,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
    };

    try {
      final response = await _dioClient.post(
        ApiRoutes.mobileCashDepositsUrl,
        data: payload,
      );
      if (response.statusCode == 200 || response.statusCode == 201) {
        final body = response.data;
        if (body is Map) {
          final target = body['data'] is Map ? body['data'] as Map : body;
          return Map<String, dynamic>.from(target);
        }
      }
      throw Exception('Unable to record cash-to-bank transfer.');
    } on DioException catch (e) {
      throw Exception(_extractErrorMessage(e, 'Failed to transfer cash to bank.'));
    }
  }

  Future<Map<String, dynamic>> deleteCashDeposit(int depositId) async {
    try {
      final response = await _dioClient.delete(
        '${ApiRoutes.mobileCashDepositsUrl}/$depositId',
      );
      if (response.statusCode == 200) {
        final body = response.data;
        if (body is Map) {
          final target = body['data'] is Map ? body['data'] as Map : body;
          return Map<String, dynamic>.from(target);
        }
      }
      throw Exception('Unable to remove cash deposit.');
    } on DioException catch (e) {
      throw Exception(_extractErrorMessage(e, 'Failed to remove cash deposit.'));
    }
  }

  String _extractErrorMessage(DioException e, String fallback) {
    final data = e.response?.data;
    if (data is Map) {
      final errors = data['errors'];
      if (errors is Map && errors.isNotEmpty) {
        final first = errors.values.first;
        if (first is List && first.isNotEmpty) {
          return first.first.toString();
        }
        if (first != null) return first.toString();
      }
      final msg = data['message']?.toString();
      if (msg != null && msg.trim().isNotEmpty) return msg.trim();
    }
    if (OfflineSyncService.isNetworkError(e)) {
      return 'Internet connection is required to transfer cash to bank.';
    }
    return fallback;
  }

  Future<List<Map<String, dynamic>>> getDailySettlementHistory() async {
    isLoading = true;
    notifyListeners();
    try {
      final response = await _dioClient.get(
        ApiRoutes.dailySettlementHistoryUrl,
      );
      if (response.statusCode == 200) {
        final data = response.data;
        List<dynamic> listData = [];
        if (data is Map) {
          final target = data.containsKey('data') ? data['data'] : data;
          if (target is List) {
            listData = target;
          } else if (target is Map &&
              target.containsKey('data') &&
              target['data'] is List) {
            listData = target['data'];
          }
        } else if (data is List) {
          listData = data;
        }

        return listData.map((s) => Map<String, dynamic>.from(s)).toList();
      }
      return [];
    } catch (e) {
      debugPrint('Get daily settlement history error: $e');
      return [];
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }
}
