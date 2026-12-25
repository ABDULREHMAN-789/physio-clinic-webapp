import 'package:cloud_firestore/cloud_firestore.dart';

class ClinicSettingsModel {
  static const String salaryDocId = 'salary';
  static const String basisInstalment = 'instalment';
  static const String basisFullPaid = 'fullPaid';

  final String packageSalaryBasis; // 'instalment' or 'fullPaid'
  final DateTime? updatedAt;
  final String? updatedBy;

  const ClinicSettingsModel({
    this.packageSalaryBasis = basisInstalment,
    this.updatedAt,
    this.updatedBy,
  });

  bool get isFullPaidBasis => packageSalaryBasis == basisFullPaid;

  String get basisDisplayLabel =>
      isFullPaidBasis ? 'Full Paid' : 'Instalment';

  Map<String, dynamic> toMap() {
    return {
      'packageSalaryBasis': packageSalaryBasis,
      'updatedAt': updatedAt ?? DateTime.now(),
      'updatedBy': updatedBy,
    };
  }

  factory ClinicSettingsModel.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const ClinicSettingsModel();
    final rawBasis = (map['packageSalaryBasis'] ?? basisInstalment).toString().trim();
    final basis = rawBasis == basisFullPaid ? basisFullPaid : basisInstalment;

    DateTime? parseNullableDate(dynamic dateField) {
      if (dateField == null) return null;
      if (dateField is Timestamp) return dateField.toDate();
      if (dateField is DateTime) return dateField;
      if (dateField is String) return DateTime.tryParse(dateField);
      if (dateField is int) return DateTime.fromMillisecondsSinceEpoch(dateField);
      return null;
    }

    return ClinicSettingsModel(
      packageSalaryBasis: basis,
      updatedAt: parseNullableDate(map['updatedAt']),
      updatedBy: map['updatedBy'] as String?,
    );
  }
}
