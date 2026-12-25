import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:csv/csv.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../core/services/firebase_service.dart';

/// Firestore collections supported by CSV import / restore.
/// Ordered strictly by dependency: Patients & Staff first, then Sessions,
/// Massage chair bills, and logs last.
enum ImportCollectionType {
  patients('patients', 'Patients', 'patientId', 1),
  users('users', 'Staff (users)', 'userId', 2),
  monthlyPackages('monthly_packages', 'Monthly packages', 'packageId', 3),
  packagePayments('package_payments', 'Package payments', 'paymentId', 4),
  sessions('sessions', 'Sessions', 'sessionId', 5),
  massageChairBills('massage_chair_bills', 'Massage chair bills', 'billId', 6),
  activityLogs('activity_logs', 'Activity logs', 'logId', 7),
  reassignmentLogs('reassignment_logs', 'Reassignment logs', 'reassignmentId', 8),
  clinicSettings('clinic_settings', 'Clinic settings', 'settingId', 9);

  final String collectionName;
  final String label;
  final String idField;
  final int importOrder;

  const ImportCollectionType(
    this.collectionName,
    this.label,
    this.idField,
    this.importOrder,
  );
}

/// Validation issue for a single CSV row (1-indexed including header row = 1, first data row = 2).
class CsvRowIssue {
  final int rowNumber;
  final String recordId;
  final String reason;

  const CsvRowIssue({
    required this.rowNumber,
    required this.recordId,
    required this.reason,
  });
}

/// Validated row ready to be written to Firestore using [docId].
class ParsedImportRow {
  final int rowNumber;
  final String docId;
  final Map<String, dynamic> data;
  final bool alreadyExists;

  const ParsedImportRow({
    required this.rowNumber,
    required this.docId,
    required this.data,
    required this.alreadyExists,
  });
}

/// Preview summary for a single uploaded CSV file.
class CsvFilePreview {
  final String fileName;
  final Uint8List bytes;
  final ImportCollectionType? detectedCollection;
  final ImportCollectionType? selectedCollection;
  final bool isSalaryReportRejected;
  final int totalRows;
  final List<ParsedImportRow> newRows;
  final List<ParsedImportRow> existingRows;
  final List<CsvRowIssue> invalidRows;

  const CsvFilePreview({
    required this.fileName,
    required this.bytes,
    required this.detectedCollection,
    required this.selectedCollection,
    this.isSalaryReportRejected = false,
    required this.totalRows,
    required this.newRows,
    required this.existingRows,
    required this.invalidRows,
  });

  int get newCount => newRows.length;
  int get existingCount => existingRows.length;
  int get invalidCount => invalidRows.length;
}

/// Existing document IDs fetched read-only from the current clinic's Firestore.
class ExistingClinicIds {
  final Map<ImportCollectionType, Set<String>> idsByCollection;

  const ExistingClinicIds(this.idsByCollection);

  Set<String> idsFor(ImportCollectionType type) =>
      idsByCollection[type] ?? const <String>{};
}

/// Result of executing a confirmed CSV import.
class CsvImportResult {
  final int addedCount;
  final int updatedCount;
  final int skippedCount;
  final List<CsvRowIssue> failedRows;
  final List<String> importedCollections;

  const CsvImportResult({
    required this.addedCount,
    required this.updatedCount,
    required this.skippedCount,
    required this.failedRows,
    required this.importedCollections,
  });

  int get failedCount => failedRows.length;
}

/// Read-only preview + safe batched Firestore restore service for clinic CSV backups.
class CsvImportService {
  static const String staffPasswordNote =
      'Staff ka login password CSV se wapas nahi aayega — staff ko login ke liye Firebase Auth mein dobara account banana hoga.';

  static const Set<String> allowedPaymentStatuses = {
    'Paid',
    'Unpaid',
    'Fee Waiver',
  };

  static const int maxBatchSize = 200;

  static const Map<ImportCollectionType, Set<String>> _dateFields = {
    ImportCollectionType.patients: {
      'registrationDate',
      'tempAssignmentDate',
      'tempAssignmentStartDate',
      'tempAssignmentEndDate',
      'consultationPaymentDate',
    },
    ImportCollectionType.users: {'createdAt'},
    ImportCollectionType.sessions: {'sessionDate'},
    ImportCollectionType.massageChairBills: {'sessionDate', 'createdAt'},
    ImportCollectionType.activityLogs: {'timestamp'},
    ImportCollectionType.reassignmentLogs: {
      'assignmentDate',
      'startDate',
      'endDate',
      'revertDate',
    },
    ImportCollectionType.monthlyPackages: {'createdAt', 'updatedAt'},
    ImportCollectionType.packagePayments: {'paymentDate', 'createdAt'},
    ImportCollectionType.clinicSettings: {'updatedAt'},
  };

  static const Map<ImportCollectionType, Set<String>> _requiredDateFields = {
    ImportCollectionType.patients: {'registrationDate'},
    ImportCollectionType.users: {'createdAt'},
    ImportCollectionType.sessions: {'sessionDate'},
    ImportCollectionType.massageChairBills: {'sessionDate'},
    ImportCollectionType.activityLogs: {'timestamp'},
    ImportCollectionType.reassignmentLogs: {'assignmentDate'},
    ImportCollectionType.monthlyPackages: {'createdAt'},
    ImportCollectionType.packagePayments: {'paymentDate'},
    ImportCollectionType.clinicSettings: {},
  };

  static const Map<ImportCollectionType, Set<String>> _intFields = {
    ImportCollectionType.patients: {'age', 'monthlySessionsIncluded'},
    ImportCollectionType.monthlyPackages: {'sessionsIncluded'},
  };

  static const Map<ImportCollectionType, Set<String>> _doubleFields = {
    ImportCollectionType.patients: {'consultationFee', 'monthlyPackageAmount'},
    ImportCollectionType.users: {'revenuePercentage'},
    ImportCollectionType.sessions: {'charges'},
    ImportCollectionType.massageChairBills: {'fee'},
    ImportCollectionType.monthlyPackages: {'packageAmount', 'discountAmount', 'waivedAmount'},
    ImportCollectionType.packagePayments: {'amount'},
  };

  static const Map<ImportCollectionType, Set<String>> _boolFields = {
    ImportCollectionType.patients: {'isTemporarilyReassigned', 'isFeeWaiver', 'autoRenewPackage'},
    ImportCollectionType.users: {'isDeleted'},
    ImportCollectionType.packagePayments: {'isAdvanceCarryForward', 'isVoided'},
  };

  static const Map<ImportCollectionType, Set<String>> _jsonFields = {
    ImportCollectionType.activityLogs: {'metadata'},
  };

  /// Decodes UTF-8 (stripping optional UTF-8 BOM) into CSV rows.
  static List<List<String>> decodeCsvBytes(Uint8List bytes) {
    var text = utf8.decode(bytes, allowMalformed: false);
    if (text.startsWith('\ufeff')) {
      text = text.substring(1);
    }
    const decoder = CsvDecoder(skipEmptyLines: true);
    final rawRows = decoder.convert(text);
    return rawRows
        .map((row) => row.map((cell) => cell?.toString() ?? '').toList())
        .toList();
  }

  /// Detects if a CSV is a derived Staff Salary Report (non-importable).
  static bool isSalaryReportHeaders(List<String> headers) {
    final normalized = headers.map((h) => h.trim()).toSet();
    return normalized.contains('sessionsConducted') &&
        normalized.contains('calculatedSalary');
  }

  /// Detects the target Firestore collection from the CSV header row.
  static ImportCollectionType? detectCollectionFromHeaders(List<String> headers) {
    if (headers.isEmpty || isSalaryReportHeaders(headers)) return null;
    final trimmed = headers.map((h) => h.trim()).toList();
    final first = trimmed.first;

    for (final type in ImportCollectionType.values) {
      if (first == type.idField) return type;
    }
    for (final type in ImportCollectionType.values) {
      if (trimmed.contains(type.idField)) return type;
    }
    return null;
  }

  /// Extracts valid IDs from a parsed CSV file (used for multi-file orphan checks).
  static Set<String> extractIdsFromCsv({
    required Uint8List bytes,
    required ImportCollectionType collectionType,
  }) {
    try {
      final rows = decodeCsvBytes(bytes);
      if (rows.length < 2) return const {};
      final headers = rows.first.map((h) => h.trim()).toList();
      final idIdx = headers.indexOf(collectionType.idField);
      if (idIdx == -1) return const {};

      final ids = <String>{};
      for (var i = 1; i < rows.length; i++) {
        if (idIdx < rows[i].length) {
          final id = rows[i][idIdx].trim();
          if (id.isNotEmpty) ids.add(id);
        }
      }
      return ids;
    } catch (_) {
      return const {};
    }
  }

  /// Fetches existing document IDs read-only from the current clinic's Firestore.
  Future<ExistingClinicIds> fetchExistingClinicIds() async {
    if (!FirebaseService.isFirebaseAvailable) {
      return const ExistingClinicIds({});
    }

    final authUser = FirebaseAuth.instance.currentUser;
    if (authUser == null) {
      throw StateError(
        'Firebase authentication session is not ready. Please sign in again.',
      );
    }

    final firestore = FirebaseFirestore.instance;
    final map = <ImportCollectionType, Set<String>>{};

    for (final type in ImportCollectionType.values) {
      final snap = await firestore.collection(type.collectionName).get();
      map[type] = snap.docs.map((d) => d.id).toSet();
    }
    return ExistingClinicIds(map);
  }

  /// Validates a CSV file against the schema and existing/queued IDs without
  /// writing anything to Firestore.
  CsvFilePreview buildFilePreview({
    required String fileName,
    required Uint8List bytes,
    required ExistingClinicIds existingIds,
    ImportCollectionType? overrideCollection,
    Set<String> queuedPatientIds = const {},
    Set<String> queuedUserIds = const {},
    Set<String> queuedPackageIds = const {},
  }) {
    final List<List<String>> rows;
    try {
      rows = decodeCsvBytes(bytes);
    } catch (e) {
      return CsvFilePreview(
        fileName: fileName,
        bytes: bytes,
        detectedCollection: null,
        selectedCollection: overrideCollection,
        totalRows: 0,
        newRows: const [],
        existingRows: const [],
        invalidRows: [
          CsvRowIssue(
            rowNumber: 1,
            recordId: '',
            reason: 'Invalid CSV encoding or format: $e',
          ),
        ],
      );
    }

    return buildTablePreview(
      sourceName: fileName,
      bytes: bytes,
      rows: rows,
      existingIds: existingIds,
      overrideCollection: overrideCollection,
      queuedPatientIds: queuedPatientIds,
      queuedUserIds: queuedUserIds,
      queuedPackageIds: queuedPackageIds,
    );
  }

  /// Validates tabular rows (from CSV or an Excel sheet) against the schema
  /// and existing/queued IDs without writing anything to Firestore.
  CsvFilePreview buildTablePreview({
    required String sourceName,
    required Uint8List bytes,
    required List<List<String>> rows,
    required ExistingClinicIds existingIds,
    ImportCollectionType? overrideCollection,
    Set<String> queuedPatientIds = const {},
    Set<String> queuedUserIds = const {},
    Set<String> queuedPackageIds = const {},
  }) {
    if (rows.isEmpty) {
      return CsvFilePreview(
        fileName: sourceName,
        bytes: bytes,
        detectedCollection: null,
        selectedCollection: overrideCollection,
        totalRows: 0,
        newRows: const [],
        existingRows: const [],
        invalidRows: const [
          CsvRowIssue(rowNumber: 1, recordId: '', reason: 'Table is empty.'),
        ],
      );
    }

    final headers = rows.first.map((h) => h.trim()).toList();
    if (isSalaryReportHeaders(headers)) {
      return CsvFilePreview(
        fileName: sourceName,
        bytes: bytes,
        detectedCollection: null,
        selectedCollection: null,
        isSalaryReportRejected: true,
        totalRows: rows.length - 1,
        newRows: const [],
        existingRows: const [],
        invalidRows: const [
          CsvRowIssue(
            rowNumber: 1,
            recordId: '',
            reason:
                'Salary report cannot be imported. Salary is always recalculated from Paid sessions and revenue %.',
          ),
        ],
      );
    }

    final detected = detectCollectionFromHeaders(headers);
    final targetCollection = overrideCollection ?? detected;

    if (targetCollection == null) {
      return CsvFilePreview(
        fileName: sourceName,
        bytes: bytes,
        detectedCollection: null,
        selectedCollection: null,
        totalRows: rows.length - 1,
        newRows: const [],
        existingRows: const [],
        invalidRows: const [
          CsvRowIssue(
            rowNumber: 1,
            recordId: '',
            reason:
                'Could not detect collection from headers. Please select the target collection.',
          ),
        ],
      );
    }

    final idIndex = headers.indexOf(targetCollection.idField);
    if (idIndex == -1) {
      return CsvFilePreview(
        fileName: sourceName,
        bytes: bytes,
        detectedCollection: detected,
        selectedCollection: targetCollection,
        totalRows: rows.length - 1,
        newRows: const [],
        existingRows: const [],
        invalidRows: [
          CsvRowIssue(
            rowNumber: 1,
            recordId: '',
            reason:
                'Missing required ID column "${targetCollection.idField}" in header.',
          ),
        ],
      );
    }

    final existingSet = existingIds.idsFor(targetCollection);
    final knownPatientIds = <String>{
      ...existingIds.idsFor(ImportCollectionType.patients),
      ...queuedPatientIds,
    };
    final knownUserIds = <String>{
      ...existingIds.idsFor(ImportCollectionType.users),
      ...queuedUserIds,
    };
    final knownPackageIds = <String>{
      ...existingIds.idsFor(ImportCollectionType.monthlyPackages),
      ...queuedPackageIds,
    };

    final newRows = <ParsedImportRow>[];
    final existingRows = <ParsedImportRow>[];
    final invalidRows = <CsvRowIssue>[];
    final seenIdsInFile = <String>{};

    for (var i = 1; i < rows.length; i++) {
      final rowNumber = i + 1; // 1-based line number (header = 1)
      final rawRow = rows[i];

      final recordId =
          idIndex < rawRow.length ? rawRow[idIndex].trim() : '';

      if (recordId.isEmpty) {
        invalidRows.add(
          CsvRowIssue(
            rowNumber: rowNumber,
            recordId: '',
            reason: 'Missing ${targetCollection.idField}.',
          ),
        );
        continue;
      }

      if (!seenIdsInFile.add(recordId)) {
        invalidRows.add(
          CsvRowIssue(
            rowNumber: rowNumber,
            recordId: recordId,
            reason: 'Duplicate ${targetCollection.idField} "$recordId" in the same table.',
          ),
        );
        continue;
      }

      final parsed = _parseAndValidateRow(
        collection: targetCollection,
        headers: headers,
        rawRow: rawRow,
        rowNumber: rowNumber,
        recordId: recordId,
        knownPatientIds: knownPatientIds,
        knownUserIds: knownUserIds,
        knownPackageIds: knownPackageIds,
      );

      if (parsed.errorReason != null) {
        invalidRows.add(
          CsvRowIssue(
            rowNumber: rowNumber,
            recordId: recordId,
            reason: parsed.errorReason!,
          ),
        );
        continue;
      }

      final alreadyExists = existingSet.contains(recordId);
      final parsedRow = ParsedImportRow(
        rowNumber: rowNumber,
        docId: recordId,
        data: parsed.data!,
        alreadyExists: alreadyExists,
      );

      if (alreadyExists) {
        existingRows.add(parsedRow);
      } else {
        newRows.add(parsedRow);
      }
    }

    return CsvFilePreview(
      fileName: sourceName,
      bytes: bytes,
      detectedCollection: detected,
      selectedCollection: targetCollection,
      totalRows: rows.length - 1,
      newRows: newRows,
      existingRows: existingRows,
      invalidRows: invalidRows,
    );
  }

  /// Writes validated rows to the current clinic's Firestore in small batches,
  /// strictly following dependency order (Patients & Staff first, then Sessions,
  /// Massage chair bills, and logs last). Never deletes any existing data.
  Future<CsvImportResult> executeImport({
    required List<CsvFilePreview> previews,
    required bool updateExisting,
  }) async {
    if (FirebaseService.isFirebaseAvailable &&
        FirebaseAuth.instance.currentUser == null) {
      throw StateError(
        'Firebase authentication session is not ready. Please sign in again.',
      );
    }

    final sorted = previews
        .where((p) => p.selectedCollection != null && !p.isSalaryReportRejected)
        .toList()
      ..sort(
        (a, b) => a.selectedCollection!.importOrder
            .compareTo(b.selectedCollection!.importOrder),
      );

    int addedCount = 0;
    int updatedCount = 0;
    int skippedCount = 0;
    final failedRows = <CsvRowIssue>[];
    final importedCollections = <String>[];

    final firestore =
        FirebaseService.isFirebaseAvailable ? FirebaseFirestore.instance : null;

    for (final preview in sorted) {
      final collection = preview.selectedCollection!;
      failedRows.addAll(preview.invalidRows);

      final rowsToWrite = <ParsedImportRow>[
        ...preview.newRows,
        if (updateExisting) ...preview.existingRows,
      ];

      if (!updateExisting) {
        skippedCount += preview.existingRows.length;
      }

      if (rowsToWrite.isEmpty) continue;
      importedCollections.add(collection.label);

      if (firestore == null) {
        // Non-Firebase test/demo fallback
        addedCount += preview.newRows.length;
        if (updateExisting) {
          updatedCount += preview.existingRows.length;
        }
        continue;
      }

      for (var start = 0; start < rowsToWrite.length; start += maxBatchSize) {
        final end = (start + maxBatchSize < rowsToWrite.length)
            ? start + maxBatchSize
            : rowsToWrite.length;
        final chunk = rowsToWrite.sublist(start, end);

        final batch = firestore.batch();
        for (final row in chunk) {
          final docRef =
              firestore.collection(collection.collectionName).doc(row.docId);
          if (row.alreadyExists) {
            batch.set(docRef, row.data, SetOptions(merge: true));
          } else {
            batch.set(docRef, row.data);
          }
        }

        try {
          await batch.commit();
          for (final row in chunk) {
            if (row.alreadyExists) {
              updatedCount++;
            } else {
              addedCount++;
            }
          }
        } catch (e) {
          for (final row in chunk) {
            failedRows.add(
              CsvRowIssue(
                rowNumber: row.rowNumber,
                recordId: row.docId,
                reason: 'Firestore write failed (${collection.collectionName}): $e',
              ),
            );
          }
        }
      }
    }

    return CsvImportResult(
      addedCount: addedCount,
      updatedCount: updatedCount,
      skippedCount: skippedCount,
      failedRows: failedRows,
      importedCollections: importedCollections,
    );
  }

  static ({Map<String, dynamic>? data, String? errorReason}) _parseAndValidateRow({
    required ImportCollectionType collection,
    required List<String> headers,
    required List<String> rawRow,
    required int rowNumber,
    required String recordId,
    required Set<String> knownPatientIds,
    required Set<String> knownUserIds,
    required Set<String> knownPackageIds,
  }) {
    final map = <String, dynamic>{};
    final dateFields = _dateFields[collection] ?? const <String>{};
    final requiredDates = _requiredDateFields[collection] ?? const <String>{};
    final intFields = _intFields[collection] ?? const <String>{};
    final doubleFields = _doubleFields[collection] ?? const <String>{};
    final boolFields = _boolFields[collection] ?? const <String>{};
    final jsonFields = _jsonFields[collection] ?? const <String>{};

    for (var colIdx = 0; colIdx < headers.length; colIdx++) {
      final key = headers[colIdx];
      if (key.isEmpty) continue;

      final rawValue = colIdx < rawRow.length ? rawRow[colIdx] : '';
      final trimmed = rawValue.trim();

      // Empty cell means field was missing/null — do NOT write "" or 0.
      if (trimmed.isEmpty) {
        if (requiredDates.contains(key)) {
          return (
            data: null,
            errorReason: 'Missing required date "$key".',
          );
        }
        continue;
      }

      if (dateFields.contains(key)) {
        final dt = _parseDateStrict(trimmed);
        if (dt == null) {
          return (
            data: null,
            errorReason: 'Invalid date "$trimmed" in column "$key".',
          );
        }
        map[key] = Timestamp.fromDate(dt);
        continue;
      }

      if (intFields.contains(key)) {
        final parsedInt = int.tryParse(trimmed);
        if (parsedInt == null || parsedInt < 0) {
          return (
            data: null,
            errorReason: 'Invalid integer "$trimmed" in column "$key".',
          );
        }
        map[key] = parsedInt;
        continue;
      }

      if (doubleFields.contains(key)) {
        final parsedDouble = double.tryParse(trimmed);
        if (parsedDouble == null || parsedDouble.isNaN || parsedDouble < 0) {
          return (
            data: null,
            errorReason: 'Invalid amount/number "$trimmed" in column "$key".',
          );
        }
        map[key] = parsedDouble;
        continue;
      }

      if (boolFields.contains(key)) {
        final parsedBool = _parseBoolStrict(trimmed);
        if (parsedBool == null) {
          return (
            data: null,
            errorReason: 'Invalid boolean "$trimmed" in column "$key".',
          );
        }
        map[key] = parsedBool;
        continue;
      }

      if (jsonFields.contains(key)) {
        try {
          final decoded = jsonDecode(trimmed);
          map[key] = decoded;
        } catch (_) {
          return (
            data: null,
            errorReason: 'Invalid JSON in column "$key".',
          );
        }
        continue;
      }

      if (key == 'paymentStatus' || key == 'consultationPaymentStatus') {
        if (!allowedPaymentStatuses.contains(trimmed)) {
          return (
            data: null,
            errorReason:
                'Invalid payment status "$trimmed". Must be Paid, Unpaid, or Fee Waiver.',
          );
        }
        map[key] = trimmed;
        continue;
      }

      map[key] = _parseUnknownOrString(rawValue, trimmed);
    }

    // Ensure authoritative document ID is present
    map[collection.idField] = recordId;

    // Collection-specific required field & foreign-key checks
    switch (collection) {
      case ImportCollectionType.patients:
        if (!map.containsKey('registrationDate')) {
          return (data: null, errorReason: 'Missing required date "registrationDate".');
        }
        if ((map['fullName'] ?? '').toString().trim().isEmpty) {
          return (data: null, errorReason: 'Missing patient fullName.');
        }
        break;

      case ImportCollectionType.users:
        if (!map.containsKey('createdAt')) {
          return (data: null, errorReason: 'Missing required date "createdAt".');
        }
        if ((map['email'] ?? '').toString().trim().isEmpty) {
          return (data: null, errorReason: 'Missing staff email.');
        }
        break;

      case ImportCollectionType.sessions:
        if (!map.containsKey('sessionDate')) {
          return (data: null, errorReason: 'Missing required date "sessionDate".');
        }
        if (!map.containsKey('charges')) {
          return (data: null, errorReason: 'Missing required charges amount.');
        }
        if (!map.containsKey('paymentStatus')) {
          return (
            data: null,
            errorReason: 'Missing paymentStatus (must be Paid, Unpaid, or Fee Waiver).',
          );
        }
        final patientId = (map['patientId'] ?? '').toString().trim();
        if (patientId.isEmpty) {
          return (data: null, errorReason: 'Missing patientId.');
        }
        if (!knownPatientIds.contains(patientId)) {
          return (
            data: null,
            errorReason:
                'Orphan session: patientId "$patientId" does not exist in Firestore or queued Patients CSV.',
          );
        }
        final therapistId = (map['therapistId'] ?? '').toString().trim();
        if (therapistId.isNotEmpty && !knownUserIds.contains(therapistId)) {
          return (
            data: null,
            errorReason:
                'Orphan session: therapistId "$therapistId" does not exist in Firestore or queued Staff CSV.',
          );
        }
        break;

      case ImportCollectionType.massageChairBills:
        if (!map.containsKey('sessionDate')) {
          return (data: null, errorReason: 'Missing required date "sessionDate".');
        }
        if (!map.containsKey('fee')) {
          return (data: null, errorReason: 'Missing required fee amount.');
        }
        if (!map.containsKey('paymentStatus')) {
          return (
            data: null,
            errorReason: 'Missing paymentStatus (must be Paid, Unpaid, or Fee Waiver).',
          );
        }
        final customerId = (map['customerId'] ?? '').toString().trim();
        if (customerId.isEmpty) {
          return (data: null, errorReason: 'Missing customerId.');
        }
        if (!knownPatientIds.contains(customerId)) {
          return (
            data: null,
            errorReason:
                'Orphan bill: customerId "$customerId" does not exist in Firestore or queued Patients CSV.',
          );
        }
        break;

      case ImportCollectionType.activityLogs:
        if (!map.containsKey('timestamp')) {
          return (data: null, errorReason: 'Missing required date "timestamp".');
        }
        break;

      case ImportCollectionType.reassignmentLogs:
        if (!map.containsKey('assignmentDate')) {
          return (data: null, errorReason: 'Missing required date "assignmentDate".');
        }
        break;

      case ImportCollectionType.monthlyPackages:
        if (!map.containsKey('createdAt')) {
          return (data: null, errorReason: 'Missing required date "createdAt".');
        }
        if (!map.containsKey('packageAmount')) {
          return (data: null, errorReason: 'Missing required packageAmount.');
        }
        final pkgPatientId = (map['patientId'] ?? '').toString().trim();
        if (pkgPatientId.isEmpty) {
          return (data: null, errorReason: 'Missing patientId.');
        }
        if (!knownPatientIds.contains(pkgPatientId)) {
          return (
            data: null,
            errorReason:
                'Orphan package: patientId "$pkgPatientId" does not exist in Firestore or queued Patients table.',
          );
        }
        break;

      case ImportCollectionType.packagePayments:
        if (!map.containsKey('paymentDate')) {
          return (data: null, errorReason: 'Missing required date "paymentDate".');
        }
        if (!map.containsKey('amount')) {
          return (data: null, errorReason: 'Missing required amount.');
        }
        final payPatientId = (map['patientId'] ?? '').toString().trim();
        if (payPatientId.isEmpty) {
          return (data: null, errorReason: 'Missing patientId.');
        }
        if (!knownPatientIds.contains(payPatientId)) {
          return (
            data: null,
            errorReason:
                'Orphan payment: patientId "$payPatientId" does not exist in Firestore or queued Patients table.',
          );
        }
        final payPackageId = (map['packageId'] ?? '').toString().trim();
        if (payPackageId.isEmpty) {
          return (data: null, errorReason: 'Missing packageId.');
        }
        if (!knownPackageIds.contains(payPackageId)) {
          return (
            data: null,
            errorReason:
                'Orphan payment: packageId "$payPackageId" does not exist in Firestore or queued Monthly packages table.',
          );
        }
        break;

      case ImportCollectionType.clinicSettings:
        final basis = (map['packageSalaryBasis'] ?? '').toString().trim();
        if (basis != 'instalment' && basis != 'fullPaid') {
          return (
            data: null,
            errorReason: 'Invalid packageSalaryBasis "$basis". Must be instalment or fullPaid.',
          );
        }
        break;
    }

    return (data: map, errorReason: null);
  }

  static DateTime? _parseDateStrict(String value) {
    final iso = DateTime.tryParse(value);
    if (iso != null) return iso;
    final millis = int.tryParse(value);
    if (millis != null && millis > 0) {
      return DateTime.fromMillisecondsSinceEpoch(millis);
    }
    return null;
  }

  static bool? _parseBoolStrict(String value) {
    final lower = value.toLowerCase();
    if (lower == 'true') return true;
    if (lower == 'false') return false;
    return null;
  }

  static dynamic _parseUnknownOrString(String rawValue, String trimmed) {
    if ((trimmed.startsWith('{') && trimmed.endsWith('}')) ||
        (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
      try {
        return jsonDecode(trimmed);
      } catch (_) {}
    }
    return rawValue;
  }
}
