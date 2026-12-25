import 'package:cloud_firestore/cloud_firestore.dart';

class MonthlyPackageModel {
  static const String statusUnpaid = 'Unpaid';
  static const String statusPartiallyPaid = 'PartiallyPaid';
  static const String statusPaid = 'Paid';
  static const String statusWaived = 'Waived';
  static const String statusClosed = 'Closed';

  static const String renewalFirst = 'first';
  static const String renewalAuto = 'auto';
  static const String renewalManual = 'manual';

  static String buildMonthKey(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    return '${date.year}-$month';
  }

  static String buildPackageId(String patientId, String monthKey) {
    return '${patientId}_$monthKey';
  }

  static String nextMonthKey(String monthKey) {
    final parts = monthKey.split('-');
    if (parts.length != 2) return buildMonthKey(DateTime.now());
    final year = int.tryParse(parts[0]) ?? DateTime.now().year;
    final month = int.tryParse(parts[1]) ?? DateTime.now().month;
    final next = DateTime(year, month + 1, 1);
    return buildMonthKey(next);
  }

  static String displayStatus(String status) {
    switch (status) {
      case statusPartiallyPaid:
        return 'Partially Paid';
      default:
        return status;
    }
  }

  final String packageId;
  final String patientId;
  final String monthKey; // YYYY-MM
  final double packageAmount;
  final int sessionsIncluded;
  final double discountAmount;
  final String? discountReason;
  final double waivedAmount;
  final String? waiveReason;
  final String status; // Derived: Unpaid/PartiallyPaid/Paid/Waived/Closed
  final String renewalSource; // auto/manual/first
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? createdBy;

  const MonthlyPackageModel({
    required this.packageId,
    required this.patientId,
    required this.monthKey,
    required this.packageAmount,
    this.sessionsIncluded = 26,
    this.discountAmount = 0.0,
    this.discountReason,
    this.waivedAmount = 0.0,
    this.waiveReason,
    this.status = statusUnpaid,
    this.renewalSource = renewalFirst,
    required this.createdAt,
    required this.updatedAt,
    this.createdBy,
  });

  double get effectiveAmount {
    final result = packageAmount - discountAmount;
    return result < 0 ? 0.0 : result;
  }

  MonthlyPackageModel copyWith({
    String? packageId,
    String? patientId,
    String? monthKey,
    double? packageAmount,
    int? sessionsIncluded,
    double? discountAmount,
    String? discountReason,
    double? waivedAmount,
    String? waiveReason,
    String? status,
    String? renewalSource,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? createdBy,
  }) {
    return MonthlyPackageModel(
      packageId: packageId ?? this.packageId,
      patientId: patientId ?? this.patientId,
      monthKey: monthKey ?? this.monthKey,
      packageAmount: packageAmount ?? this.packageAmount,
      sessionsIncluded: sessionsIncluded ?? this.sessionsIncluded,
      discountAmount: discountAmount ?? this.discountAmount,
      discountReason: discountReason ?? this.discountReason,
      waivedAmount: waivedAmount ?? this.waivedAmount,
      waiveReason: waiveReason ?? this.waiveReason,
      status: status ?? this.status,
      renewalSource: renewalSource ?? this.renewalSource,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      createdBy: createdBy ?? this.createdBy,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'packageId': packageId,
      'patientId': patientId,
      'monthKey': monthKey,
      'packageAmount': packageAmount,
      'sessionsIncluded': sessionsIncluded,
      'discountAmount': discountAmount,
      'discountReason': discountReason,
      'waivedAmount': waivedAmount,
      'waiveReason': waiveReason,
      'status': status,
      'renewalSource': renewalSource,
      'createdAt': createdAt,
      'updatedAt': updatedAt,
      'createdBy': createdBy,
    };
  }

  factory MonthlyPackageModel.fromMap(Map<String, dynamic> map, {String? docId}) {
    DateTime parseDate(dynamic dateField) {
      if (dateField is Timestamp) return dateField.toDate();
      if (dateField is DateTime) return dateField;
      if (dateField is String) return DateTime.tryParse(dateField) ?? DateTime.now();
      if (dateField is int) return DateTime.fromMillisecondsSinceEpoch(dateField);
      return DateTime.now();
    }

    double parseDouble(dynamic value, {double fallback = 0.0}) {
      if (value is num) return value.toDouble();
      if (value is String) return double.tryParse(value.trim()) ?? fallback;
      return fallback;
    }

    int parseInt(dynamic value, {int fallback = 26}) {
      if (value is num) return value.toInt();
      if (value is String) return int.tryParse(value.trim()) ?? fallback;
      return fallback;
    }

    final rawId = (map['packageId'] ?? '').toString().trim();
    return MonthlyPackageModel(
      packageId: rawId.isNotEmpty ? rawId : (docId ?? ''),
      patientId: (map['patientId'] ?? '').toString(),
      monthKey: (map['monthKey'] ?? '').toString(),
      packageAmount: parseDouble(map['packageAmount']),
      sessionsIncluded: parseInt(map['sessionsIncluded'], fallback: 26),
      discountAmount: parseDouble(map['discountAmount']),
      discountReason: map['discountReason'] as String?,
      waivedAmount: parseDouble(map['waivedAmount']),
      waiveReason: map['waiveReason'] as String?,
      status: (map['status'] ?? statusUnpaid).toString(),
      renewalSource: (map['renewalSource'] ?? renewalFirst).toString(),
      createdAt: parseDate(map['createdAt']),
      updatedAt: parseDate(map['updatedAt']),
      createdBy: map['createdBy'] as String?,
    );
  }
}
