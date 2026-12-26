class ShopModel {
  final int id;
  final int routeId;
  final String shopCode;
  final String shopName;
  final String ownerName;
  final String phone;
  final String address;
  final double latitude;
  final double longitude;
  final double creditLimit;
  final double currentCreditBalance;
  final double postedCreditBalance;
  final double pendingCreditIssued;
  final double pendingCreditCollected;
  final String? nextDueDate;
  final String status;
  final int? pendingCreditLimitRequestId;
  final double? pendingRequestedCreditLimit;
  final String? pendingCreditLimitReason;

  bool get hasPendingCreditLimitRequest =>
      pendingCreditLimitRequestId != null && pendingCreditLimitRequestId! > 0;

  bool get hasPendingSettlementCredit =>
      pendingCreditIssued > 0.009 || pendingCreditCollected > 0.009;

  ShopModel({
    required this.id,
    required this.routeId,
    required this.shopCode,
    required this.shopName,
    required this.ownerName,
    required this.phone,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.creditLimit,
    required this.currentCreditBalance,
    double? postedCreditBalance,
    this.pendingCreditIssued = 0.0,
    this.pendingCreditCollected = 0.0,
    this.nextDueDate,
    required this.status,
    this.pendingCreditLimitRequestId,
    this.pendingRequestedCreditLimit,
    this.pendingCreditLimitReason,
  }) : postedCreditBalance = postedCreditBalance ?? currentCreditBalance;

  ShopModel copyWith({
    double? creditLimit,
    double? currentCreditBalance,
    double? postedCreditBalance,
    double? pendingCreditIssued,
    double? pendingCreditCollected,
    String? nextDueDate,
    String? status,
    int? pendingCreditLimitRequestId,
    double? pendingRequestedCreditLimit,
    String? pendingCreditLimitReason,
  }) {
    return ShopModel(
      id: id,
      routeId: routeId,
      shopCode: shopCode,
      shopName: shopName,
      ownerName: ownerName,
      phone: phone,
      address: address,
      latitude: latitude,
      longitude: longitude,
      creditLimit: creditLimit ?? this.creditLimit,
      currentCreditBalance: currentCreditBalance ?? this.currentCreditBalance,
      postedCreditBalance: postedCreditBalance ?? this.postedCreditBalance,
      pendingCreditIssued: pendingCreditIssued ?? this.pendingCreditIssued,
      pendingCreditCollected:
          pendingCreditCollected ?? this.pendingCreditCollected,
      nextDueDate: nextDueDate ?? this.nextDueDate,
      status: status ?? this.status,
      pendingCreditLimitRequestId:
          pendingCreditLimitRequestId ?? this.pendingCreditLimitRequestId,
      pendingRequestedCreditLimit:
          pendingRequestedCreditLimit ?? this.pendingRequestedCreditLimit,
      pendingCreditLimitReason:
          pendingCreditLimitReason ?? this.pendingCreditLimitReason,
    );
  }

  factory ShopModel.fromJson(Map<String, dynamic> json) {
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

    final rawPending =
        json['pending_credit_limit_request'] ??
        json['pendingCreditLimitRequest'];
    int? pendingReqId;
    double? pendingReqLimit;
    String? pendingReqReason;
    if (rawPending is Map) {
      final idVal = parseInt(rawPending['id']);
      if (idVal > 0) {
        pendingReqId = idVal;
        pendingReqLimit = parseDouble(
          rawPending['requested_credit_limit'] ??
              rawPending['requestedCreditLimit'],
        );
        pendingReqReason = rawPending['reason']?.toString();
      }
    }

    final effectiveCredit = parseDouble(
      json['effective_credit_balance'] ??
          json['effectiveCreditBalance'] ??
          json['current_credit_balance'] ??
          json['currentCreditBalance'],
    );
    final rawPosted =
        json['posted_credit_balance'] ?? json['postedCreditBalance'];
    final postedCredit =
        rawPosted != null ? parseDouble(rawPosted) : effectiveCredit;
    final rawDueDate = (json['due_date'] ??
            json['dueDate'] ??
            json['payment_due_date'] ??
            json['paymentDueDate'])
        ?.toString()
        .trim();

    return ShopModel(
      id: parseInt(json['id']),
      routeId: parseInt(json['route_id'] ?? json['routeId'] ?? 1),
      shopCode:
          json['shop_code']?.toString() ?? json['shopCode']?.toString() ?? '',
      shopName:
          json['shop_name']?.toString() ?? json['shopName']?.toString() ?? '',
      ownerName:
          json['owner_name']?.toString() ?? json['ownerName']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
      address: json['address']?.toString() ?? '',
      latitude: parseDouble(json['latitude']),
      longitude: parseDouble(json['longitude']),
      creditLimit: parseDouble(json['credit_limit'] ?? json['creditLimit']),
      currentCreditBalance: effectiveCredit,
      postedCreditBalance: postedCredit,
      pendingCreditIssued: parseDouble(
        json['pending_credit_issued'] ?? json['pendingCreditIssued'],
      ),
      pendingCreditCollected: parseDouble(
        json['pending_credit_collected'] ?? json['pendingCreditCollected'],
      ),
      nextDueDate:
          (rawDueDate != null && rawDueDate.isNotEmpty) ? rawDueDate : null,
      status: json['status']?.toString() ?? 'GOOD',
      pendingCreditLimitRequestId: pendingReqId,
      pendingRequestedCreditLimit: pendingReqLimit,
      pendingCreditLimitReason: pendingReqReason,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'shop_name': shopName,
      'owner_name': ownerName,
      'phone': phone,
      'address': address,
      'route_id': routeId,
      'latitude': latitude,
      'longitude': longitude,
      'credit_limit': creditLimit,
    };
  }
}
