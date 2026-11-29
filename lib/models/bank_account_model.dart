class BankAccountModel {
  final int id;
  final int? branchId;
  final String bankName;
  final String accountNumber;
  final String accountName;
  final String branchName;
  final bool isDefault;
  final double currentBalance;

  BankAccountModel({
    required this.id,
    this.branchId,
    required this.bankName,
    required this.accountNumber,
    required this.accountName,
    required this.branchName,
    this.isDefault = false,
    this.currentBalance = 0.0,
  });

  factory BankAccountModel.fromJson(Map<String, dynamic> json) {
    final rawBranchId = json['branch_id'] ?? json['branchId'] ?? (json['branch'] is Map ? json['branch']['id'] : null);
    final int? parsedBranchId = rawBranchId == null
        ? null
        : (rawBranchId is int ? rawBranchId : int.tryParse(rawBranchId.toString()));

    return BankAccountModel(
      id: json['id'] is int ? json['id'] : int.tryParse(json['id']?.toString() ?? '0') ?? 0,
      branchId: parsedBranchId,
      bankName: json['bank_name'] ?? json['bankName'] ?? 'Bank',
      accountNumber: json['account_number'] ?? json['accountNumber'] ?? '',
      accountName: json['account_name'] ?? json['accountName'] ?? '',
      branchName: json['branch_name'] ?? json['branchName'] ?? '',
      isDefault: json['is_default'] == true || json['is_default'] == 1 || json['isDefault'] == true,
      currentBalance: json['current_balance'] != null
          ? (double.tryParse(json['current_balance'].toString()) ?? 0.0)
          : (double.tryParse(json['balance']?.toString() ?? '0.0') ?? 0.0),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'branch_id': branchId,
      'bank_name': bankName,
      'account_number': accountNumber,
      'account_name': accountName,
      'branch_name': branchName,
      'is_default': isDefault,
      'current_balance': currentBalance,
    };
  }

  /// No dummy accounts - all bank accounts must come from the live API
  static List<BankAccountModel> get defaultAccounts => [];
}
