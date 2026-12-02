class CreditLimitRequestModel {
  final int id;
  final int shopId;
  final String shopCode;
  final String shopName;
  final double currentCreditLimit;
  final double requestedCreditLimit;
  final double? approvedCreditLimit;
  final String reason;
  final String status;
  final String? reviewerName;
  final String reviewNotes;
  final DateTime? createdAt;
  final DateTime? reviewedAt;

  const CreditLimitRequestModel({
    required this.id,
    required this.shopId,
    required this.shopCode,
    required this.shopName,
    required this.currentCreditLimit,
    required this.requestedCreditLimit,
    this.approvedCreditLimit,
    this.reason = '',
    required this.status,
    this.reviewerName,
    this.reviewNotes = '',
    this.createdAt,
    this.reviewedAt,
  });

  factory CreditLimitRequestModel.fromJson(Map<String, dynamic> json) {
    double parseDouble(dynamic val) {
      if (val == null) return 0.0;
      if (val is num) return val.toDouble();
      return double.tryParse(val.toString()) ?? 0.0;
    }

    int parseInt(dynamic val) {
      if (val == null) return 0;
      if (val is int) return val;
      if (val is num) return val.toInt();
      return int.tryParse(val.toString()) ?? 0;
    }

    final approvedRaw =
        json['approved_credit_limit'] ?? json['approvedCreditLimit'];

    return CreditLimitRequestModel(
      id: parseInt(json['id']),
      shopId: parseInt(json['shop_id'] ?? json['shopId']),
      shopCode:
          json['shop_code']?.toString() ?? json['shopCode']?.toString() ?? '',
      shopName:
          json['shop_name']?.toString() ??
          json['shopName']?.toString() ??
          'Shop',
      currentCreditLimit: parseDouble(
        json['current_credit_limit'] ?? json['currentCreditLimit'],
      ),
      requestedCreditLimit: parseDouble(
        json['requested_credit_limit'] ?? json['requestedCreditLimit'],
      ),
      approvedCreditLimit: approvedRaw != null
          ? parseDouble(approvedRaw)
          : null,
      reason: json['reason']?.toString() ?? '',
      status: (json['status']?.toString() ?? 'PENDING').toUpperCase(),
      reviewerName:
          json['reviewer_name']?.toString() ?? json['reviewerName']?.toString(),
      reviewNotes:
          json['review_notes']?.toString() ??
          json['reviewNotes']?.toString() ??
          '',
      createdAt: DateTime.tryParse(
        (json['created_at'] ?? json['createdAt'])?.toString() ?? '',
      ),
      reviewedAt: DateTime.tryParse(
        (json['reviewed_at'] ?? json['reviewedAt'])?.toString() ?? '',
      ),
    );
  }
}
