import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_strings.dart';
import 'csv_backup_service.dart';

/// Generated Excel (.xlsx) workbook payload ready for browser download.
class GeneratedExcelBackup {
  final String fileName;
  final Uint8List bytes;
  final List<String> sheetNames;
  final int totalRecords;

  const GeneratedExcelBackup({
    required this.fileName,
    required this.bytes,
    required this.sheetNames,
    required this.totalRecords,
  });
}

/// Builds a multi-sheet `.xlsx` backup workbook compatible with Microsoft Excel
/// and Google Sheets, preserving exact document IDs, ISO-8601 UTC dates, and
/// text-formatted ID/phone cells for reliable restore.
class ExcelBackupService {
  static const String xlsxMimeType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  static String buildFileName({
    required String clinicName,
    DateTime? exportDate,
  }) {
    final clinicSlug = CsvBackupService.sanitizeClinicName(clinicName);
    final datePart = DateFormat('yyyy-MM-dd').format(exportDate ?? DateTime.now());
    return '${clinicSlug}_backup_$datePart.xlsx';
  }

  /// Generates an `.xlsx` workbook for [exportType] and optional date range.
  /// Returns `null` when no records match the chosen range.
  GeneratedExcelBackup? generateWorkbook({
    required ClinicBackupSnapshot snapshot,
    required BackupExportType exportType,
    DateTime? fromDate,
    DateTime? toDate,
    String clinicName = AppStrings.appName,
    DateTime? exportDate,
  }) {
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
    final headerStyle = CellStyle(bold: true);
    final includedSheets = <String>[];
    int totalRecords = 0;

    Sheet createOrReuseSheet(String sheetName) {
      if (includedSheets.isEmpty && excel.sheets.containsKey(defaultSheet)) {
        excel.rename(defaultSheet, sheetName);
      }
      includedSheets.add(sheetName);
      return excel[sheetName];
    }

    void tryAddCollectionSheet({
      required String sheetName,
      required String idField,
      required List<String> canonicalColumns,
      required List<Map<String, dynamic>> records,
      required String dateField,
    }) {
      final filtered = records.where((doc) {
        final date = CsvBackupService.parseDate(doc[dateField]);
        return CsvBackupService.isWithinDateRange(
          date,
          fromDate: fromDate,
          toDate: toDate,
        );
      }).toList()
        ..sort((a, b) {
          final dateA = CsvBackupService.parseDate(a[dateField]);
          final dateB = CsvBackupService.parseDate(b[dateField]);
          if (dateA == null && dateB == null) return 0;
          if (dateA == null) return 1;
          if (dateB == null) return -1;
          return dateB.compareTo(dateA);
        });

      if (filtered.isEmpty) return;

      final headers = CsvBackupService.buildOrderedHeaders(
        records: filtered,
        idField: idField,
        canonicalColumns: canonicalColumns,
      );

      final sheet = createOrReuseSheet(sheetName);
      final maxWidths = List<int>.generate(headers.length, (i) => headers[i].length);

      // Bold header row
      for (var colIdx = 0; colIdx < headers.length; colIdx++) {
        final cell = sheet.cell(
          CellIndex.indexByColumnRow(columnIndex: colIdx, rowIndex: 0),
        );
        cell.value = TextCellValue(headers[colIdx]);
        cell.cellStyle = headerStyle;
      }

      // Data rows
      for (var rowIdx = 0; rowIdx < filtered.length; rowIdx++) {
        final record = filtered[rowIdx];
        final excelRow = <CellValue?>[];
        for (var colIdx = 0; colIdx < headers.length; colIdx++) {
          final colName = headers[colIdx];
          final cellValue = _toRawExcelCellValue(
            colName: colName,
            idField: idField,
            value: record[colName],
          );
          excelRow.add(cellValue);

          final displayLen = _cellDisplayLength(cellValue);
          if (displayLen > maxWidths[colIdx]) {
            maxWidths[colIdx] = displayLen;
          }
        }
        sheet.appendRow(excelRow);
      }

      _applyColumnWidths(sheet, maxWidths);
      totalRecords += filtered.length;
    }

    void tryAddSalaryReportSheet() {
      final hasDateFilter = fromDate != null || toDate != null;
      final filteredSessions = snapshot.sessions.where((doc) {
        final date = CsvBackupService.parseDate(doc['sessionDate']);
        return CsvBackupService.isWithinDateRange(
          date,
          fromDate: fromDate,
          toDate: toDate,
        );
      }).toList();

      if (hasDateFilter && filteredSessions.isEmpty) return;

      final therapists = snapshot.users.where((u) {
        final role = (u['role'] ?? '').toString().trim().toLowerCase();
        final status = (u['status'] ?? '').toString().trim();
        final isDeleted = u['isDeleted'] == true;
        return role == 'therapist' && status != 'Deleted' && !isDeleted;
      }).toList();

      if (therapists.isEmpty) return;

      const salaryHeaders = <String>[
        ...CsvBackupService.staffSalaryColumns,
        'reportPeriod',
      ];
      final periodLabel = _formatReportPeriod(fromDate: fromDate, toDate: toDate);

      final sheet = createOrReuseSheet('SalaryReport');
      final maxWidths = List<int>.generate(
        salaryHeaders.length,
        (i) => salaryHeaders[i].length,
      );

      for (var colIdx = 0; colIdx < salaryHeaders.length; colIdx++) {
        final cell = sheet.cell(
          CellIndex.indexByColumnRow(columnIndex: colIdx, rowIndex: 0),
        );
        cell.value = TextCellValue(salaryHeaders[colIdx]);
        cell.cellStyle = headerStyle;
      }

      for (final therapist in therapists) {
        final userId = (therapist['userId'] ?? '').toString();
        final fullName = (therapist['fullName'] ?? '').toString();
        final email = (therapist['email'] ?? '').toString();
        final role = (therapist['role'] ?? 'Therapist').toString();
        final revenuePct = CsvBackupService.parseDouble(therapist['revenuePercentage']);

        final therapistSessions = filteredSessions.where(
          (s) => (s['therapistId'] ?? '').toString() == userId,
        );

        final int sessionsConducted = therapistSessions.length;
        // Salary counts ONLY Paid sessions, matching Dashboard salary logic.
        final double totalPaidRevenue = therapistSessions
            .where((s) => CsvBackupService.parsePaymentStatus(s['paymentStatus']) == 'Paid')
            .fold<double>(0.0, (total, s) => total + CsvBackupService.parseDouble(s['charges']));
        final double calculatedSalary = totalPaidRevenue * (revenuePct / 100);

        final rowValues = <CellValue?>[
          TextCellValue(userId),
          TextCellValue(fullName),
          TextCellValue(email),
          TextCellValue(role),
          DoubleCellValue(CsvBackupService.roundNumber(revenuePct)),
          IntCellValue(sessionsConducted),
          DoubleCellValue(CsvBackupService.roundNumber(totalPaidRevenue)),
          DoubleCellValue(CsvBackupService.roundNumber(calculatedSalary)),
          TextCellValue(periodLabel),
        ];

        for (var colIdx = 0; colIdx < rowValues.length; colIdx++) {
          final len = _cellDisplayLength(rowValues[colIdx]);
          if (len > maxWidths[colIdx]) {
            maxWidths[colIdx] = len;
          }
        }
        sheet.appendRow(rowValues);
      }

      _applyColumnWidths(sheet, maxWidths);
      totalRecords += therapists.length;
    }

    switch (exportType) {
      case BackupExportType.allData:
        tryAddCollectionSheet(
          sheetName: 'Patients',
          idField: 'patientId',
          canonicalColumns: CsvBackupService.patientColumns,
          records: snapshot.patients,
          dateField: 'registrationDate',
        );
        tryAddCollectionSheet(
          sheetName: 'Sessions',
          idField: 'sessionId',
          canonicalColumns: CsvBackupService.sessionColumns,
          records: snapshot.sessions,
          dateField: 'sessionDate',
        );
        tryAddCollectionSheet(
          sheetName: 'MassageChairBills',
          idField: 'billId',
          canonicalColumns: CsvBackupService.massageChairBillColumns,
          records: snapshot.massageChairBills,
          dateField: 'sessionDate',
        );
        tryAddCollectionSheet(
          sheetName: 'Staff',
          idField: 'userId',
          canonicalColumns: CsvBackupService.userColumns,
          records: snapshot.users,
          dateField: 'createdAt',
        );
        tryAddCollectionSheet(
          sheetName: 'ActivityLogs',
          idField: 'logId',
          canonicalColumns: CsvBackupService.activityLogColumns,
          records: snapshot.activityLogs,
          dateField: 'timestamp',
        );
        tryAddCollectionSheet(
          sheetName: 'ReassignmentLogs',
          idField: 'reassignmentId',
          canonicalColumns: CsvBackupService.reassignmentLogColumns,
          records: snapshot.reassignmentLogs,
          dateField: 'assignmentDate',
        );
        tryAddCollectionSheet(
          sheetName: 'MonthlyPackages',
          idField: 'packageId',
          canonicalColumns: CsvBackupService.monthlyPackageColumns,
          records: snapshot.monthlyPackages,
          dateField: 'createdAt',
        );
        tryAddCollectionSheet(
          sheetName: 'PackagePayments',
          idField: 'paymentId',
          canonicalColumns: CsvBackupService.packagePaymentColumns,
          records: snapshot.packagePayments,
          dateField: 'paymentDate',
        );
        tryAddCollectionSheet(
          sheetName: 'ClinicSettings',
          idField: 'settingId',
          canonicalColumns: CsvBackupService.clinicSettingColumns,
          records: snapshot.clinicSettings,
          dateField: 'updatedAt',
        );
        tryAddSalaryReportSheet();
        break;
      case BackupExportType.patients:
        tryAddCollectionSheet(
          sheetName: 'Patients',
          idField: 'patientId',
          canonicalColumns: CsvBackupService.patientColumns,
          records: snapshot.patients,
          dateField: 'registrationDate',
        );
        break;
      case BackupExportType.sessions:
        tryAddCollectionSheet(
          sheetName: 'Sessions',
          idField: 'sessionId',
          canonicalColumns: CsvBackupService.sessionColumns,
          records: snapshot.sessions,
          dateField: 'sessionDate',
        );
        break;
      case BackupExportType.massageChairBills:
        tryAddCollectionSheet(
          sheetName: 'MassageChairBills',
          idField: 'billId',
          canonicalColumns: CsvBackupService.massageChairBillColumns,
          records: snapshot.massageChairBills,
          dateField: 'sessionDate',
        );
        break;
      case BackupExportType.staffSalaryReport:
        tryAddSalaryReportSheet();
        break;
      case BackupExportType.activityLogs:
        tryAddCollectionSheet(
          sheetName: 'ActivityLogs',
          idField: 'logId',
          canonicalColumns: CsvBackupService.activityLogColumns,
          records: snapshot.activityLogs,
          dateField: 'timestamp',
        );
        break;
      case BackupExportType.users:
        tryAddCollectionSheet(
          sheetName: 'Staff',
          idField: 'userId',
          canonicalColumns: CsvBackupService.userColumns,
          records: snapshot.users,
          dateField: 'createdAt',
        );
        break;
      case BackupExportType.reassignmentLogs:
        tryAddCollectionSheet(
          sheetName: 'ReassignmentLogs',
          idField: 'reassignmentId',
          canonicalColumns: CsvBackupService.reassignmentLogColumns,
          records: snapshot.reassignmentLogs,
          dateField: 'assignmentDate',
        );
        break;
      case BackupExportType.monthlyPackages:
        tryAddCollectionSheet(
          sheetName: 'MonthlyPackages',
          idField: 'packageId',
          canonicalColumns: CsvBackupService.monthlyPackageColumns,
          records: snapshot.monthlyPackages,
          dateField: 'createdAt',
        );
        break;
      case BackupExportType.packagePayments:
        tryAddCollectionSheet(
          sheetName: 'PackagePayments',
          idField: 'paymentId',
          canonicalColumns: CsvBackupService.packagePaymentColumns,
          records: snapshot.packagePayments,
          dateField: 'paymentDate',
        );
        break;
      case BackupExportType.clinicSettings:
        tryAddCollectionSheet(
          sheetName: 'ClinicSettings',
          idField: 'settingId',
          canonicalColumns: CsvBackupService.clinicSettingColumns,
          records: snapshot.clinicSettings,
          dateField: 'updatedAt',
        );
        break;
    }

    if (includedSheets.isEmpty) {
      return null;
    }

    final encoded = excel.encode();
    if (encoded == null || encoded.isEmpty) {
      return null;
    }

    return GeneratedExcelBackup(
      fileName: buildFileName(
        clinicName: clinicName,
        exportDate: exportDate,
      ),
      bytes: Uint8List.fromList(encoded),
      sheetNames: includedSheets,
      totalRecords: totalRecords,
    );
  }

  static bool _isTextForcedColumn(String colName, String idField) {
    final lower = colName.toLowerCase();
    return colName == idField ||
        lower == 'id' ||
        lower.endsWith('id') ||
        lower.contains('phone');
  }

  static CellValue _toRawExcelCellValue({
    required String colName,
    required String idField,
    required dynamic value,
  }) {
    if (value == null) return TextCellValue('');

    // Preserve IDs and phone numbers strictly as TEXT so Excel never drops
    // leading zeros or converts values into scientific notation.
    if (_isTextForcedColumn(colName, idField)) {
      if (value is Timestamp) {
        return TextCellValue(value.toDate().toUtc().toIso8601String());
      }
      if (value is DateTime) {
        return TextCellValue(value.toUtc().toIso8601String());
      }
      if (value is Map || value is List) {
        return TextCellValue(jsonEncode(CsvBackupService.normalizeJsonEncodable(value)));
      }
      return TextCellValue(value.toString());
    }

    // Raw backup sheets keep dates/timestamps as ISO-8601 text with Z timezone.
    if (value is Timestamp) {
      return TextCellValue(value.toDate().toUtc().toIso8601String());
    }
    if (value is DateTime) {
      return TextCellValue(value.toUtc().toIso8601String());
    }
    if (value is bool) {
      return BoolCellValue(value);
    }
    if (value is int) {
      return IntCellValue(value);
    }
    if (value is double) {
      return DoubleCellValue(value);
    }
    if (value is Map || value is List) {
      return TextCellValue(jsonEncode(CsvBackupService.normalizeJsonEncodable(value)));
    }
    return TextCellValue(value.toString());
  }

  static int _cellDisplayLength(CellValue? cellValue) {
    if (cellValue == null) return 0;
    if (cellValue is TextCellValue) {
      final text = cellValue.value.text ?? '';
      final firstLine = text.split('\n').first;
      return firstLine.length;
    }
    if (cellValue is IntCellValue) return cellValue.value.toString().length;
    if (cellValue is DoubleCellValue) return cellValue.value.toString().length;
    if (cellValue is BoolCellValue) return 5;
    return cellValue.toString().length;
  }

  static void _applyColumnWidths(Sheet sheet, List<int> maxWidths) {
    for (var colIdx = 0; colIdx < maxWidths.length; colIdx++) {
      final width = math.min(48.0, math.max(12.0, maxWidths[colIdx] + 4.0));
      sheet.setColumnWidth(colIdx, width);
    }
  }

  static String _formatReportPeriod({DateTime? fromDate, DateTime? toDate}) {
    if (fromDate == null && toDate == null) return 'All Dates';
    final fmt = DateFormat('dd MMM yyyy');
    if (fromDate != null && toDate != null) {
      return '${fmt.format(fromDate)} - ${fmt.format(toDate)}';
    }
    if (fromDate != null) {
      return 'From ${fmt.format(fromDate)}';
    }
    return 'Until ${fmt.format(toDate!)}';
  }
}
