import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:csv/csv.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/services/activity_log_service.dart';
import '../../../core/services/firebase_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../models/user_model.dart';

/// Export scopes selectable by the clinic admin.
enum BackupExportType {
  allData('all_data', 'All data'),
  patients('patients', 'Patients'),
  sessions('sessions', 'Sessions'),
  massageChairBills('massage_chair_bills', 'Massage chair bills'),
  staffSalaryReport('staff_salary_report', 'Staff & salary report'),
  activityLogs('activity_logs', 'Activity logs'),
  users('users', 'Users (Staff Accounts)'),
  reassignmentLogs('reassignment_logs', 'Reassignment logs'),
  monthlyPackages('monthly_packages', 'Monthly packages'),
  packagePayments('package_payments', 'Package payments'),
  clinicSettings('clinic_settings', 'Clinic settings');

  final String fileKey;
  final String label;

  const BackupExportType(this.fileKey, this.label);
}

/// Generated CSV file payload ready for browser download.
class GeneratedCsvFile {
  final String backupType;
  final String fileName;
  final Uint8List bytes;
  final int recordCount;

  const GeneratedCsvFile({
    required this.backupType,
    required this.fileName,
    required this.bytes,
    required this.recordCount,
  });
}

/// Raw clinic snapshot read strictly from the current clinic's data source.
class ClinicBackupSnapshot {
  final List<Map<String, dynamic>> patients;
  final List<Map<String, dynamic>> sessions;
  final List<Map<String, dynamic>> massageChairBills;
  final List<Map<String, dynamic>> users;
  final List<Map<String, dynamic>> activityLogs;
  final List<Map<String, dynamic>> reassignmentLogs;
  final List<Map<String, dynamic>> monthlyPackages;
  final List<Map<String, dynamic>> packagePayments;
  final List<Map<String, dynamic>> clinicSettings;

  const ClinicBackupSnapshot({
    required this.patients,
    required this.sessions,
    required this.massageChairBills,
    required this.users,
    required this.activityLogs,
    required this.reassignmentLogs,
    this.monthlyPackages = const [],
    this.packagePayments = const [],
    this.clinicSettings = const [],
  });
}

/// Result returned by [CsvBackupService.generateExportFiles].
class BackupExportResult {
  final List<GeneratedCsvFile> files;
  final List<String> skippedEmptyCollections;

  const BackupExportResult({
    required this.files,
    required this.skippedEmptyCollections,
  });

  bool get isEmpty => files.isEmpty;
}

/// Exception thrown when reading one or more Firestore collections fails during backup.
class BackupFetchException implements Exception {
  final Map<String, String> collectionErrors;

  const BackupFetchException(this.collectionErrors);

  @override
  String toString() {
    final details = collectionErrors.entries
        .map((e) => '${e.key}: ${e.value}')
        .join('; ');
    return 'Incomplete backup — failed reading collection(s): $details';
  }
}

/// Read-only backup and CSV generation service for the current clinic.
class CsvBackupService {
  static const String emptyRangeMessage = 'Is date range mein koi data nahi hai';

  static const List<String> patientColumns = [
    'patientId',
    'fullName',
    'phone',
    'age',
    'gender',
    'address',
    'medicalCondition',
    'notes',
    'registrationDate',
    'assignedTherapistId',
    'assignedTherapistName',
    'isTemporarilyReassigned',
    'tempTherapistId',
    'tempTherapistName',
    'tempAssignmentDate',
    'tempAssignmentStartDate',
    'tempAssignmentEndDate',
    'tempAssignmentReason',
    'customerType',
    'consultationFee',
    'consultationPaymentStatus',
    'consultationPaymentDate',
    'consultationNotes',
    'paymentType',
    'isFeeWaiver',
    'billingType',
    'monthlyPackageAmount',
    'monthlySessionsIncluded',
    'autoRenewPackage',
  ];

  static const List<String> sessionColumns = [
    'sessionId',
    'patientId',
    'sessionDate',
    'treatmentNotes',
    'charges',
    'paymentStatus',
    'nextRecommendation',
    'therapistId',
    'therapistName',
    'packageId',
    'monthKey',
  ];

  static const List<String> massageChairBillColumns = [
    'billId',
    'customerId',
    'customerName',
    'sessionDate',
    'duration',
    'fee',
    'paymentStatus',
    'createdAt',
  ];

  static const List<String> userColumns = [
    'userId',
    'fullName',
    'email',
    'phone',
    'role',
    'specialization',
    'qualification',
    'status',
    'createdAt',
    'revenuePercentage',
    'isDeleted',
  ];

  static const List<String> activityLogColumns = [
    'logId',
    'action',
    'userId',
    'performedByName',
    'role',
    'timestamp',
    'details',
    'metadata',
  ];

  static const List<String> reassignmentLogColumns = [
    'reassignmentId',
    'patientId',
    'patientName',
    'originalTherapistId',
    'originalTherapistName',
    'temporaryTherapistId',
    'temporaryTherapistName',
    'assignedById',
    'assignedByName',
    'assignmentDate',
    'startDate',
    'endDate',
    'revertDate',
    'reason',
  ];

  static const List<String> staffSalaryColumns = [
    'userId',
    'staffName',
    'email',
    'role',
    'revenuePercentage',
    'sessionsConducted',
    'totalRevenue',
    'calculatedSalary',
  ];

  static const List<String> monthlyPackageColumns = [
    'packageId',
    'patientId',
    'monthKey',
    'packageAmount',
    'sessionsIncluded',
    'discountAmount',
    'discountReason',
    'waivedAmount',
    'waiveReason',
    'status',
    'renewalSource',
    'createdAt',
    'updatedAt',
    'createdBy',
  ];

  static const List<String> packagePaymentColumns = [
    'paymentId',
    'packageId',
    'patientId',
    'amount',
    'paymentDate',
    'method',
    'note',
    'isAdvanceCarryForward',
    'isVoided',
    'voidReason',
    'recordedBy',
    'createdAt',
  ];

  static const List<String> clinicSettingColumns = [
    'settingId',
    'packageSalaryBasis',
    'updatedAt',
    'updatedBy',
  ];

  /// Converts a clinic display name into a clean lowercase filename segment.
  static String sanitizeClinicName(String clinicName) {
    final slug = clinicName
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return slug.isEmpty ? 'clinic' : slug;
  }

  /// Builds filenames matching `clinicname_backuptype_YYYY-MM-DD.csv`.
  static String buildFileName({
    required String clinicName,
    required String backupType,
    DateTime? exportDate,
  }) {
    final clinicSlug = sanitizeClinicName(clinicName);
    final datePart = DateFormat('yyyy-MM-dd').format(exportDate ?? DateTime.now());
    return '${clinicSlug}_${backupType}_$datePart.csv';
  }

  /// Parses Firestore Timestamp, DateTime, ISO string, or epoch millis.
  static DateTime? parseDate(dynamic dateField) {
    if (dateField == null) return null;
    if (dateField is Timestamp) return dateField.toDate();
    if (dateField is DateTime) return dateField;
    if (dateField is String) return DateTime.tryParse(dateField);
    if (dateField is int) return DateTime.fromMillisecondsSinceEpoch(dateField);
    return null;
  }

  /// Inclusive date-range check normalized to start-of-day .. end-of-day.
  static bool isWithinDateRange(
    DateTime? recordDate, {
    DateTime? fromDate,
    DateTime? toDate,
  }) {
    if (fromDate == null && toDate == null) return true;
    if (recordDate == null) return false;
    if (fromDate != null) {
      final start = DateTime(fromDate.year, fromDate.month, fromDate.day);
      if (recordDate.isBefore(start)) return false;
    }
    if (toDate != null) {
      final end = DateTime(toDate.year, toDate.month, toDate.day, 23, 59, 59, 999);
      if (recordDate.isAfter(end)) return false;
    }
    return true;
  }

  /// Reads only the collections needed for [exportType] strictly from the current
  /// clinic's Firebase project (or the active local demo services when Firebase is unavailable).
  /// Read-only: never writes, edits, or deletes any records, and never silently
  /// skips a failed collection.
  Future<ClinicBackupSnapshot> fetchClinicSnapshot({
    required FirestoreService firestoreService,
    required ActivityLogService activityLogService,
    required List<UserModel> fallbackStaff,
    BackupExportType exportType = BackupExportType.allData,
    UserModel? currentUser,
  }) async {
    final requiredCollections = _requiredCollectionsFor(exportType);

    if (FirebaseService.isFirebaseAvailable) {
      final authUser = FirebaseAuth.instance.currentUser;
      if (authUser == null) {
        throw const BackupFetchException({
          'auth': 'No signed-in Firebase user. Please sign in again before exporting.',
        });
      }

      final firestore = FirebaseFirestore.instance;
      final errors = <String, String>{};

      Future<List<Map<String, dynamic>>> readIfNeeded(
        String collectionName,
        String idField,
      ) async {
        if (!requiredCollections.contains(collectionName)) {
          return const [];
        }
        try {
          final snapshot = await firestore.collection(collectionName).get();
          return _normalizeQuerySnapshot(snapshot, idField);
        } on FirebaseException catch (e) {
          errors[collectionName] = '[${e.plugin}/${e.code}] ${e.message ?? e.code}';
          return const [];
        } catch (e) {
          errors[collectionName] = e.toString();
          return const [];
        }
      }

      final results = await Future.wait([
        readIfNeeded('patients', 'patientId'),
        readIfNeeded('sessions', 'sessionId'),
        readIfNeeded('massage_chair_bills', 'billId'),
        readIfNeeded('users', 'userId'),
        readIfNeeded('activity_logs', 'logId'),
        readIfNeeded('reassignment_logs', 'reassignmentId'),
        readIfNeeded('monthly_packages', 'packageId'),
        readIfNeeded('package_payments', 'paymentId'),
        readIfNeeded('clinic_settings', 'settingId'),
      ]);

      if (errors.isNotEmpty) {
        throw BackupFetchException(errors);
      }

      return ClinicBackupSnapshot(
        patients: results[0],
        sessions: results[1],
        massageChairBills: results[2],
        users: results[3],
        activityLogs: results[4],
        reassignmentLogs: results[5],
        monthlyPackages: results[6],
        packagePayments: results[7],
        clinicSettings: results[8],
      );
    }

    // Demo / Mock mode fallback (only when Firebase is not available)
    final patients = requiredCollections.contains('patients')
        ? (await firestoreService.streamPatients().first)
            .map((e) => e.toMap())
            .toList()
        : const <Map<String, dynamic>>[];
    final sessions = requiredCollections.contains('sessions')
        ? (await firestoreService.streamSessions().first)
            .map((e) => e.toMap())
            .toList()
        : const <Map<String, dynamic>>[];
    final bills = requiredCollections.contains('massage_chair_bills')
        ? (await firestoreService.streamMassageChairBills().first)
            .map((e) => e.toMap())
            .toList()
        : const <Map<String, dynamic>>[];
    final logs = requiredCollections.contains('activity_logs')
        ? (await activityLogService.streamLogs().first)
            .map((e) => e.toMap())
            .toList()
        : const <Map<String, dynamic>>[];
    final reassignments = requiredCollections.contains('reassignment_logs')
        ? (await firestoreService.streamReassignmentLogs().first)
            .map((e) => e.toMap())
            .toList()
        : const <Map<String, dynamic>>[];

    final userMap = <String, Map<String, dynamic>>{};
    if (requiredCollections.contains('users')) {
      for (final staff in fallbackStaff) {
        userMap[staff.userId] = staff.toMap();
      }
      if (currentUser != null && !userMap.containsKey(currentUser.userId)) {
        userMap[currentUser.userId] = currentUser.toMap();
      }
    }

    return ClinicBackupSnapshot(
      patients: patients,
      sessions: sessions,
      massageChairBills: bills,
      users: userMap.values.toList(),
      activityLogs: logs,
      reassignmentLogs: reassignments,
    );
  }

  static Set<String> _requiredCollectionsFor(BackupExportType exportType) {
    switch (exportType) {
      case BackupExportType.allData:
        return const {
          'patients',
          'sessions',
          'massage_chair_bills',
          'users',
          'activity_logs',
          'reassignment_logs',
          'monthly_packages',
          'package_payments',
          'clinic_settings',
        };
      case BackupExportType.patients:
        return const {'patients'};
      case BackupExportType.sessions:
        return const {'sessions'};
      case BackupExportType.massageChairBills:
        return const {'massage_chair_bills'};
      case BackupExportType.staffSalaryReport:
        return const {'users', 'sessions'};
      case BackupExportType.activityLogs:
        return const {'activity_logs'};
      case BackupExportType.users:
        return const {'users'};
      case BackupExportType.reassignmentLogs:
        return const {'reassignment_logs'};
      case BackupExportType.monthlyPackages:
        return const {'monthly_packages'};
      case BackupExportType.packagePayments:
        return const {'package_payments'};
      case BackupExportType.clinicSettings:
        return const {'clinic_settings'};
    }
  }

  /// Generates Excel-compatible UTF-8 BOM CSV files for [exportType] and date range.
  BackupExportResult generateExportFiles({
    required ClinicBackupSnapshot snapshot,
    required BackupExportType exportType,
    DateTime? fromDate,
    DateTime? toDate,
    String clinicName = AppStrings.appName,
    DateTime? exportDate,
  }) {
    final files = <GeneratedCsvFile>[];
    final skipped = <String>[];
    final effectiveExportDate = exportDate ?? DateTime.now();

    void tryAddCollectionFile({
      required String backupType,
      required String idField,
      required List<String> canonicalColumns,
      required List<Map<String, dynamic>> records,
      required String dateField,
    }) {
      final filtered = records.where((doc) {
        final date = parseDate(doc[dateField]);
        return isWithinDateRange(date, fromDate: fromDate, toDate: toDate);
      }).toList()
        ..sort((a, b) {
          final dateA = parseDate(a[dateField]);
          final dateB = parseDate(b[dateField]);
          if (dateA == null && dateB == null) return 0;
          if (dateA == null) return 1;
          if (dateB == null) return -1;
          return dateB.compareTo(dateA);
        });

      if (filtered.isEmpty) {
        skipped.add(backupType);
        return;
      }

      final bytes = _buildCsvBytesForMaps(
        records: filtered,
        idField: idField,
        canonicalColumns: canonicalColumns,
      );

      files.add(
        GeneratedCsvFile(
          backupType: backupType,
          fileName: buildFileName(
            clinicName: clinicName,
            backupType: backupType,
            exportDate: effectiveExportDate,
          ),
          bytes: bytes,
          recordCount: filtered.length,
        ),
      );
    }

    void tryAddStaffSalaryFile() {
      final hasDateFilter = fromDate != null || toDate != null;
      final filteredSessions = snapshot.sessions.where((doc) {
        final date = parseDate(doc['sessionDate']);
        return isWithinDateRange(date, fromDate: fromDate, toDate: toDate);
      }).toList();

      // Treat an explicit date range with zero sessions as having no salary activity.
      if (hasDateFilter && filteredSessions.isEmpty) {
        skipped.add(BackupExportType.staffSalaryReport.fileKey);
        return;
      }

      final therapists = snapshot.users.where((u) {
        final role = (u['role'] ?? '').toString().trim().toLowerCase();
        final status = (u['status'] ?? '').toString().trim();
        final isDeleted = u['isDeleted'] == true;
        return role == 'therapist' && status != 'Deleted' && !isDeleted;
      }).toList();

      if (therapists.isEmpty) {
        skipped.add(BackupExportType.staffSalaryReport.fileKey);
        return;
      }

      final rows = <List<dynamic>>[staffSalaryColumns];
      for (final therapist in therapists) {
        final userId = (therapist['userId'] ?? '').toString();
        final fullName = (therapist['fullName'] ?? '').toString();
        final email = (therapist['email'] ?? '').toString();
        final role = (therapist['role'] ?? 'Therapist').toString();
        final revenuePct = parseDouble(therapist['revenuePercentage']);

        final therapistSessions = filteredSessions.where(
          (s) => (s['therapistId'] ?? '').toString() == userId,
        );

        final int sessionsConducted = therapistSessions.length;
        // Salary counts ONLY Paid sessions, matching Dashboard staff salary logic.
        final double totalPaidRevenue = therapistSessions
            .where((s) => parsePaymentStatus(s['paymentStatus']) == 'Paid')
            .fold<double>(0.0, (total, s) => total + parseDouble(s['charges']));
        final double calculatedSalary = totalPaidRevenue * (revenuePct / 100);

        rows.add([
          userId,
          fullName,
          email,
          role,
          roundNumber(revenuePct),
          sessionsConducted,
          roundNumber(totalPaidRevenue),
          roundNumber(calculatedSalary),
        ]);
      }

      files.add(
        GeneratedCsvFile(
          backupType: BackupExportType.staffSalaryReport.fileKey,
          fileName: buildFileName(
            clinicName: clinicName,
            backupType: BackupExportType.staffSalaryReport.fileKey,
            exportDate: effectiveExportDate,
          ),
          bytes: encodeRowsToUtf8BomCsv(rows),
          recordCount: therapists.length,
        ),
      );
    }

    switch (exportType) {
      case BackupExportType.allData:
        tryAddCollectionFile(
          backupType: 'patients',
          idField: 'patientId',
          canonicalColumns: patientColumns,
          records: snapshot.patients,
          dateField: 'registrationDate',
        );
        tryAddCollectionFile(
          backupType: 'sessions',
          idField: 'sessionId',
          canonicalColumns: sessionColumns,
          records: snapshot.sessions,
          dateField: 'sessionDate',
        );
        tryAddCollectionFile(
          backupType: 'massage_chair_bills',
          idField: 'billId',
          canonicalColumns: massageChairBillColumns,
          records: snapshot.massageChairBills,
          dateField: 'sessionDate',
        );
        tryAddCollectionFile(
          backupType: 'users',
          idField: 'userId',
          canonicalColumns: userColumns,
          records: snapshot.users,
          dateField: 'createdAt',
        );
        tryAddCollectionFile(
          backupType: 'activity_logs',
          idField: 'logId',
          canonicalColumns: activityLogColumns,
          records: snapshot.activityLogs,
          dateField: 'timestamp',
        );
        tryAddCollectionFile(
          backupType: 'reassignment_logs',
          idField: 'reassignmentId',
          canonicalColumns: reassignmentLogColumns,
          records: snapshot.reassignmentLogs,
          dateField: 'assignmentDate',
        );
        tryAddCollectionFile(
          backupType: 'monthly_packages',
          idField: 'packageId',
          canonicalColumns: monthlyPackageColumns,
          records: snapshot.monthlyPackages,
          dateField: 'createdAt',
        );
        tryAddCollectionFile(
          backupType: 'package_payments',
          idField: 'paymentId',
          canonicalColumns: packagePaymentColumns,
          records: snapshot.packagePayments,
          dateField: 'paymentDate',
        );
        tryAddCollectionFile(
          backupType: 'clinic_settings',
          idField: 'settingId',
          canonicalColumns: clinicSettingColumns,
          records: snapshot.clinicSettings,
          dateField: 'updatedAt',
        );
        tryAddStaffSalaryFile();
        break;
      case BackupExportType.patients:
        tryAddCollectionFile(
          backupType: 'patients',
          idField: 'patientId',
          canonicalColumns: patientColumns,
          records: snapshot.patients,
          dateField: 'registrationDate',
        );
        break;
      case BackupExportType.sessions:
        tryAddCollectionFile(
          backupType: 'sessions',
          idField: 'sessionId',
          canonicalColumns: sessionColumns,
          records: snapshot.sessions,
          dateField: 'sessionDate',
        );
        break;
      case BackupExportType.massageChairBills:
        tryAddCollectionFile(
          backupType: 'massage_chair_bills',
          idField: 'billId',
          canonicalColumns: massageChairBillColumns,
          records: snapshot.massageChairBills,
          dateField: 'sessionDate',
        );
        break;
      case BackupExportType.staffSalaryReport:
        tryAddStaffSalaryFile();
        break;
      case BackupExportType.activityLogs:
        tryAddCollectionFile(
          backupType: 'activity_logs',
          idField: 'logId',
          canonicalColumns: activityLogColumns,
          records: snapshot.activityLogs,
          dateField: 'timestamp',
        );
        break;
      case BackupExportType.users:
        tryAddCollectionFile(
          backupType: 'users',
          idField: 'userId',
          canonicalColumns: userColumns,
          records: snapshot.users,
          dateField: 'createdAt',
        );
        break;
      case BackupExportType.reassignmentLogs:
        tryAddCollectionFile(
          backupType: 'reassignment_logs',
          idField: 'reassignmentId',
          canonicalColumns: reassignmentLogColumns,
          records: snapshot.reassignmentLogs,
          dateField: 'assignmentDate',
        );
        break;
      case BackupExportType.monthlyPackages:
        tryAddCollectionFile(
          backupType: 'monthly_packages',
          idField: 'packageId',
          canonicalColumns: monthlyPackageColumns,
          records: snapshot.monthlyPackages,
          dateField: 'createdAt',
        );
        break;
      case BackupExportType.packagePayments:
        tryAddCollectionFile(
          backupType: 'package_payments',
          idField: 'paymentId',
          canonicalColumns: packagePaymentColumns,
          records: snapshot.packagePayments,
          dateField: 'paymentDate',
        );
        break;
      case BackupExportType.clinicSettings:
        tryAddCollectionFile(
          backupType: 'clinic_settings',
          idField: 'settingId',
          canonicalColumns: clinicSettingColumns,
          records: snapshot.clinicSettings,
          dateField: 'updatedAt',
        );
        break;
    }

    return BackupExportResult(
      files: files,
      skippedEmptyCollections: skipped,
    );
  }

  /// Encodes rows into UTF-8 bytes with BOM (`\ufeff`) and RFC-4180 escaping
  /// so Excel opens columns, quotes, commas, and newlines accurately.
  static Uint8List encodeRowsToUtf8BomCsv(List<List<dynamic>> rows) {
    const encoder = CsvEncoder(
      fieldDelimiter: ',',
      lineDelimiter: '\r\n',
      quoteCharacter: '"',
      quoteMode: QuoteMode.necessary,
      addBom: true,
    );
    final csvString = encoder.convert(rows);
    return Uint8List.fromList(utf8.encode(csvString));
  }

  static List<Map<String, dynamic>> _normalizeQuerySnapshot(
    QuerySnapshot<Map<String, dynamic>> snapshot,
    String idField,
  ) {
    return snapshot.docs.map((doc) {
      final data = Map<String, dynamic>.from(doc.data());
      final existingId = data[idField]?.toString();
      if (existingId == null || existingId.trim().isEmpty) {
        data[idField] = doc.id;
      }
      return data;
    }).toList();
  }

  /// Computes ordered headers (ID first, canonical columns, then sorted extra keys).
  static List<String> buildOrderedHeaders({
    required List<Map<String, dynamic>> records,
    required String idField,
    required List<String> canonicalColumns,
  }) {
    final extraKeys = <String>{};
    for (final record in records) {
      for (final key in record.keys) {
        if (!canonicalColumns.contains(key)) {
          extraKeys.add(key);
        }
      }
    }
    final sortedExtraKeys = extraKeys.toList()..sort();
    return <String>[
      idField,
      ...canonicalColumns.where((c) => c != idField),
      ...sortedExtraKeys,
    ];
  }

  static Uint8List _buildCsvBytesForMaps({
    required List<Map<String, dynamic>> records,
    required String idField,
    required List<String> canonicalColumns,
  }) {
    final headers = buildOrderedHeaders(
      records: records,
      idField: idField,
      canonicalColumns: canonicalColumns,
    );

    final rows = <List<dynamic>>[headers];
    for (final record in records) {
      rows.add(
        headers.map((col) => _serializeCellValue(record[col])).toList(),
      );
    }

    return encodeRowsToUtf8BomCsv(rows);
  }

  static dynamic _serializeCellValue(dynamic value) {
    if (value == null) return '';
    if (value is Timestamp) return value.toDate().toUtc().toIso8601String();
    if (value is DateTime) return value.toUtc().toIso8601String();
    if (value is Map || value is List) {
      return jsonEncode(normalizeJsonEncodable(value));
    }
    return value;
  }

  static dynamic normalizeJsonEncodable(dynamic value) {
    if (value == null || value is num || value is bool || value is String) {
      return value;
    }
    if (value is Timestamp) return value.toDate().toUtc().toIso8601String();
    if (value is DateTime) return value.toUtc().toIso8601String();
    if (value is Map) {
      return value.map(
        (key, val) => MapEntry(key.toString(), normalizeJsonEncodable(val)),
      );
    }
    if (value is Iterable) {
      return value.map(normalizeJsonEncodable).toList();
    }
    return value.toString();
  }

  static double parseDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim()) ?? 0.0;
    return 0.0;
  }

  static double roundNumber(double value) {
    return double.parse(value.toStringAsFixed(2));
  }

  static String parsePaymentStatus(dynamic status) {
    if (status is bool) return status ? 'Paid' : 'Unpaid';
    if (status is String && status.isNotEmpty) return status;
    return 'Unpaid';
  }
}
