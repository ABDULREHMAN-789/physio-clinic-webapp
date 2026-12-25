import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'csv_import_service.dart';

/// Preview result for an uploaded `.xlsx` backup workbook.
class ExcelWorkbookPreview {
  final String fileName;
  final List<CsvFilePreview> sheetPreviews;
  final bool hasSalaryReportSheet;
  final List<String> ignoredSheets;

  const ExcelWorkbookPreview({
    required this.fileName,
    required this.sheetPreviews,
    required this.hasSalaryReportSheet,
    required this.ignoredSheets,
  });
}

/// Decodes `.xlsx` backup workbooks and validates every collection sheet using
/// the exact same [CsvImportService] schema and restore rules.
class ExcelImportService {
  static const Map<String, ImportCollectionType> _sheetNameToCollection = {
    'patients': ImportCollectionType.patients,
    'sessions': ImportCollectionType.sessions,
    'massagechairbills': ImportCollectionType.massageChairBills,
    'staff': ImportCollectionType.users,
    'users': ImportCollectionType.users,
    'activitylogs': ImportCollectionType.activityLogs,
    'reassignmentlogs': ImportCollectionType.reassignmentLogs,
    'monthlypackages': ImportCollectionType.monthlyPackages,
    'packagepayments': ImportCollectionType.packagePayments,
    'clinicsettings': ImportCollectionType.clinicSettings,
  };

  /// Parses an `.xlsx` workbook and builds ordered previews for all collection sheets.
  /// `SalaryReport` is marked read-only for reference and is never imported.
  ExcelWorkbookPreview buildWorkbookPreview({
    required String fileName,
    required Uint8List bytes,
    required ExistingClinicIds existingIds,
    required CsvImportService csvImportService,
    Map<String, ImportCollectionType> collectionOverrides = const {},
  }) {
    final Excel excel;
    try {
      excel = Excel.decodeBytes(bytes);
    } catch (e) {
      return ExcelWorkbookPreview(
        fileName: fileName,
        sheetPreviews: [
          CsvFilePreview(
            fileName: fileName,
            bytes: bytes,
            detectedCollection: null,
            selectedCollection: null,
            totalRows: 0,
            newRows: const [],
            existingRows: const [],
            invalidRows: [
              CsvRowIssue(
                rowNumber: 1,
                recordId: '',
                reason: 'Invalid Excel (.xlsx) file: $e',
              ),
            ],
          ),
        ],
        hasSalaryReportSheet: false,
        ignoredSheets: const [],
      );
    }

    bool hasSalaryReportSheet = false;
    final ignoredSheets = <String>[];
    final sheetTables = <({
      String sheetName,
      ImportCollectionType? detected,
      List<List<String>> rows,
    })>[];

    for (final entry in excel.sheets.entries) {
      final sheetName = entry.key;
      final normalized = sheetName.trim().toLowerCase().replaceAll(' ', '');

      if (normalized == 'salaryreport') {
        hasSalaryReportSheet = true;
        continue;
      }

      final rows = _extractSheetRows(entry.value);
      if (rows.isEmpty) {
        ignoredSheets.add(sheetName);
        continue;
      }

      final mappedByName = _sheetNameToCollection[normalized];
      final headers = rows.first.map((h) => h.trim()).toList();
      if (CsvImportService.isSalaryReportHeaders(headers)) {
        hasSalaryReportSheet = true;
        continue;
      }

      final detected =
          mappedByName ?? CsvImportService.detectCollectionFromHeaders(headers);

      sheetTables.add((
        sheetName: sheetName,
        detected: detected,
        rows: rows,
      ));
    }

    // Pass 1: collect patientIds, userIds, and packageIds from queued sheets
    // so Sessions, MassageChairBills, and PackagePayments in the same workbook pass orphan checks.
    final queuedPatientIds = <String>{};
    final queuedUserIds = <String>{};
    final queuedPackageIds = <String>{};

    for (final sheet in sheetTables) {
      final type = collectionOverrides[sheet.sheetName] ?? sheet.detected;
      if (type == null || sheet.rows.length < 2) continue;

      final headers = sheet.rows.first.map((h) => h.trim()).toList();
      final idIdx = headers.indexOf(type.idField);
      if (idIdx == -1) continue;

      for (var i = 1; i < sheet.rows.length; i++) {
        final row = sheet.rows[i];
        if (idIdx < row.length) {
          final id = row[idIdx].trim();
          if (id.isNotEmpty) {
            if (type == ImportCollectionType.patients) {
              queuedPatientIds.add(id);
            } else if (type == ImportCollectionType.users) {
              queuedUserIds.add(id);
            } else if (type == ImportCollectionType.monthlyPackages) {
              queuedPackageIds.add(id);
            }
          }
        }
      }
    }

    // Pass 2: validate each sheet with CsvImportService.buildTablePreview
    final previews = sheetTables.map((sheet) {
      final override =
          collectionOverrides[sheet.sheetName] ?? sheet.detected;
      return csvImportService.buildTablePreview(
        sourceName: sheet.sheetName,
        bytes: bytes,
        rows: sheet.rows,
        existingIds: existingIds,
        overrideCollection: override,
        queuedPatientIds: queuedPatientIds,
        queuedUserIds: queuedUserIds,
        queuedPackageIds: queuedPackageIds,
      );
    }).toList()
      ..sort((a, b) {
        final orderA = a.selectedCollection?.importOrder ?? 99;
        final orderB = b.selectedCollection?.importOrder ?? 99;
        return orderA.compareTo(orderB);
      });

    return ExcelWorkbookPreview(
      fileName: fileName,
      sheetPreviews: previews,
      hasSalaryReportSheet: hasSalaryReportSheet,
      ignoredSheets: ignoredSheets,
    );
  }

  static List<List<String>> _extractSheetRows(Sheet sheet) {
    final rows = <List<String>>[];
    for (final rawRow in sheet.rows) {
      final converted = rawRow.map(_cellToString).toList();
      // Trim trailing empty cells per row
      while (converted.isNotEmpty && converted.last.isEmpty) {
        converted.removeLast();
      }
      if (converted.isEmpty || converted.every((c) => c.trim().isEmpty)) {
        continue;
      }
      rows.add(converted);
    }
    return rows;
  }

  static String _cellToString(Data? cell) {
    final value = cell?.value;
    if (value == null) return '';
    if (value is TextCellValue) {
      return value.value.text ?? '';
    }
    if (value is IntCellValue) {
      return value.value.toString();
    }
    if (value is DoubleCellValue) {
      final d = value.value;
      if (d.isFinite && d == d.roundToDouble()) {
        return d.toInt().toString();
      }
      return d.toString();
    }
    if (value is BoolCellValue) {
      return value.value ? 'true' : 'false';
    }
    if (value is DateTimeCellValue) {
      return value.asDateTimeUtc().toIso8601String();
    }
    if (value is DateCellValue) {
      return value.asDateTimeUtc().toIso8601String();
    }
    if (value is TimeCellValue) {
      return '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
    }
    if (value is FormulaCellValue) {
      return value.formula;
    }
    return value.toString();
  }
}
