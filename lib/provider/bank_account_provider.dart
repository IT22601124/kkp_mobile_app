import 'package:flutter/material.dart';
import 'package:kkp_rep_mobile_app/dio/dio_client.dart';
import 'package:kkp_rep_mobile_app/models/bank_account_model.dart';
import 'package:kkp_rep_mobile_app/resources/api_routes.dart';

class BankAccountProvider extends ChangeNotifier {
  bool isLoading = false;
  final DioClient _dioClient = DioClient();
  List<BankAccountModel> listBankAccounts = [];
  BankAccountModel? selectedBankAccount;
  int? loadedBranchId;

  BankAccountProvider() {
    // Initialized empty - will load real accounts from backend API
  }

  void selectAccount(BankAccountModel account) {
    selectedBankAccount = account;
    notifyListeners();
  }

  void selectAccountById(int id) {
    try {
      selectedBankAccount = listBankAccounts.firstWhere((b) => b.id == id);
      notifyListeners();
    } catch (_) {}
  }

  Future<List<BankAccountModel>> getBankAccounts({int? branchId}) async {
    isLoading = true;
    notifyListeners();
    try {
      final response = await _dioClient.get(
        ApiRoutes.activeBankAccountsUrl,
        queryParameters: branchId != null ? {'branch_id': branchId} : null,
      );
      if (response.statusCode == 200) {
        final data = response.data;
        List<dynamic> accountsJson = [];

        if (data is List) {
          accountsJson = data;
        } else if (data is Map) {
          final target = data.containsKey('data') ? data['data'] : data;
          if (target is List) {
            accountsJson = target;
          } else if (target is Map) {
            if (target.containsKey('bank_accounts') &&
                target['bank_accounts'] is List) {
              accountsJson = target['bank_accounts'];
            } else if (target.containsKey('accounts') &&
                target['accounts'] is List) {
              accountsJson = target['accounts'];
            } else if (target.isNotEmpty &&
                (target.containsKey('id') ||
                    target.containsKey('bank_name') ||
                    target.containsKey('account_number'))) {
              accountsJson = [target];
            }
          }
        }

        final parsed = accountsJson
            .map((j) => BankAccountModel.fromJson(Map<String, dynamic>.from(j)))
            .toList();

        listBankAccounts = branchId != null
            ? parsed.where((acc) => acc.branchId == branchId).toList()
            : parsed;
        loadedBranchId = branchId;

        if (listBankAccounts.isNotEmpty) {
          // Retain selection if still in branch list, otherwise pick default/first
          if (selectedBankAccount != null) {
            final match = listBankAccounts.where(
              (b) => b.id == selectedBankAccount!.id,
            );
            if (match.isNotEmpty) {
              selectedBankAccount = match.first;
            } else {
              selectedBankAccount = listBankAccounts.firstWhere(
                (b) => b.isDefault,
                orElse: () => listBankAccounts.first,
              );
            }
          } else {
            selectedBankAccount = listBankAccounts.firstWhere(
              (b) => b.isDefault,
              orElse: () => listBankAccounts.first,
            );
          }
        } else {
          selectedBankAccount = null;
        }
      }
    } catch (e) {
      debugPrint('Failed to load bank accounts from API: $e');
      listBankAccounts = [];
      selectedBankAccount = null;
    } finally {
      isLoading = false;
      notifyListeners();
    }
    return listBankAccounts;
  }
}
