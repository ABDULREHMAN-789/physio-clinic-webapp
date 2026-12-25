import 'package:cloud_firestore/cloud_firestore.dart';

class PackagePaymentModel {
  static const List<String> paymentMethods = [
    'Cash',
    'Bank Transfer',
    'EasyPaisa',
    'JazzCash',
    'Card',
    'Other',
  ];

  final String paymentId;
  final String packageId;
  final String patientId;
  final double amount;
  final DateTime paymentDate;
  final String method; // Cash/Bank Transfer/EasyPaisa/JazzCash/Card/Other
  final String? note;
  final bool isAdvanceCarryForward;
  final bool isVoided;
  final String? voidReason;
  final String? recordedBy;
  final DateTime createdAt;

  const PackagePaymentModel({
    required this.paymentId,
    required this.packageId,
    required this.patientId,
    required this.amount,
    required this.paymentDate,
    required this.method,
    this.note,
    this.isAdvanceCarryForward = false,
    this.isVoided = false,
    this.voidReason,
    this.recordedBy,
    required this.createdAt,
  });

  PackagePaymentModel copyWith({
    String? paymentId,
    String? packageId,
    String? patientId,
    double? amount,
    DateTime? paymentDate,
    String? method,
    String? note,
    bool? isAdvanceCarryForward,
    bool? isVoided,
    String? voidReason,
    String? recordedBy,
    DateTime? createdAt,
  }) {
    return PackagePaymentModel(
      paymentId: paymentId ?? this.paymentId,
      packageId: packageId ?? this.packageId,
      patientId: patientId ?? this.patientId,
      amount: amount ?? this.amount,
      paymentDate: paymentDate ?? this.paymentDate,
      method: method ?? this.method,
      note: note ?? this.note,
      isAdvanceCarryForward: isAdvanceCarryForward ?? this.isAdvanceCarryForward,
      isVoided: isVoided ?? this.isVoided,
      voidReason: voidReason ?? this.voidReason,
      recordedBy: recordedBy ?? this.recordedBy,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'paymentId': paymentId,
      'packageId': packageId,
      'patientId': patientId,
      'amount': amount,
      'paymentDate': paymentDate,
      'method': method,
      'note': note,
      'isAdvanceCarryForward': isAdvanceCarryForward,
      'isVoided': isVoided,
      'voidReason': voidReason,
      'recordedBy': recordedBy,
      'createdAt': createdAt,
    };
  }

  factory PackagePaymentModel.fromMap(Map<String, dynamic> map, {String? docId}) {
    DateTime parseDate(dynamic dateField) {
      if (dateField is Timestamp) return dateField.toDate();
      if (dateField is DateTime) return dateField;
      if (dateField is String) return DateTime.tryParse(dateField) ?? DateTime.now();
      if (dateField is int) return DateTime.fromMillisecondsSinceEpoch(dateField);
      return DateTime.now();
    }

    double parseDouble(dynamic value) {
      if (value is num) return value.toDouble();
      if (value is String) return double.tryParse(value.trim()) ?? 0.0;
      return 0.0;
    }

    final rawId = (map['paymentId'] ?? '').toString().trim();
    return PackagePaymentModel(
      paymentId: rawId.isNotEmpty ? rawId : (docId ?? ''),
      packageId: (map['packageId'] ?? '').toString(),
      patientId: (map['patientId'] ?? '').toString(),
      amount: parseDouble(map['amount']),
      paymentDate: parseDate(map['paymentDate']),
      method: (map['method'] ?? 'Cash').toString(),
      note: map['note'] as String?,
      isAdvanceCarryForward: map['isAdvanceCarryForward'] == true,
      isVoided: map['isVoided'] == true,
      voidReason: map['voidReason'] as String?,
      recordedBy: map['recordedBy'] as String?,
      createdAt: parseDate(map['createdAt']),
    );
  }
}
