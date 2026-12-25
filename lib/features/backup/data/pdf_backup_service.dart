import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../../core/constants/app_strings.dart';
import 'csv_backup_service.dart';

/// Generated PDF backup report payload ready for browser download.
class GeneratedPdfBackup {
  final String fileName;
  final Uint8List bytes;
  final List<String> sectionNames;
  final int totalRecords;

  const GeneratedPdfBackup({
    required this.fileName,
    required this.bytes,
    required this.sectionNames,
    required this.totalRecords,
  });
}

/// Builds a multi-page PDF "Full Data Backup Report" reusing the `pdf` package.
/// Read-only archival report — for data restore, CSV or Excel (.xlsx) is used.
class PdfBackupService {
  static const String pdfMimeType = 'application/pdf';
  static const String footerNote =
      'Ye PDF sirf record ke liye hai - is se data wapas import nahi hoga. Restore ke liye CSV / Excel file use karen.';

  static String buildFileName({
    required String clinicName,
    DateTime? exportDate,
  }) {
    final clinicSlug = CsvBackupService.sanitizeClinicName(clinicName);
    final datePart = DateFormat('yyyy-MM-dd').format(exportDate ?? DateTime.now());
    return '${clinicSlug}_backup_report_$datePart.pdf';
  }

  /// Generates a PDF report for [exportType] and optional date range.
  /// Returns `null` when no records match the chosen range.
  Future<GeneratedPdfBackup?> generateReport({
    required ClinicBackupSnapshot snapshot,
    required BackupExportType exportType,
    DateTime? fromDate,
    DateTime? toDate,
    String clinicName = AppStrings.appName,
    DateTime? exportDate,
    Uint8List? logoBytesOverride,
  }) async {
    final effectiveExportDate = exportDate ?? DateTime.now();
    final dateTimeFmt = DateFormat('dd MMM yyyy, hh:mm a');
    final dateOnlyFmt = DateFormat('dd MMM yyyy');
    final numFmt = NumberFormat('#,##0.##');

    Uint8List? logoBytes = logoBytesOverride;
    if (logoBytes == null) {
      try {
        final data = await rootBundle.load('assets/images/clinic_logo.jpg');
        logoBytes = data.buffer.asUint8List();
      } catch (_) {
        logoBytes = null;
      }
    }
    final pw.ImageProvider? logoImage =
        logoBytes != null ? pw.MemoryImage(logoBytes) : null;

    final primaryColor = PdfColor.fromHex('#1E88E5');
    final primaryDark = PdfColor.fromHex('#1565C0');
    final textPrimary = PdfColor.fromHex('#1E293B');
    final textSecondary = PdfColor.fromHex('#64748B');
    final headerBg = PdfColor.fromHex('#E3F2FD');
    final stripeBg = PdfColor.fromHex('#F8FAFC');

    final sections = <pw.Widget>[];
    final sectionNames = <String>[];
    int totalRecords = 0;

    List<Map<String, dynamic>> filterAndSort(
      List<Map<String, dynamic>> records,
      String dateField,
    ) {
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
      return filtered;
    }

    String formatDateCell(dynamic value) {
      final dt = CsvBackupService.parseDate(value);
      if (dt == null) return '-';
      return dateTimeFmt.format(dt);
    }

    String truncateText(dynamic value, [int maxLen = 90]) {
      final str = (value ?? '').toString().replaceAll('\n', ' ').trim();
      if (str.isEmpty) return '-';
      if (str.length <= maxLen) return str;
      return '${str.substring(0, maxLen - 3)}...';
    }

    void addSection({
      required String title,
      required List<String> headers,
      required List<List<String>> rows,
      Map<int, pw.TableColumnWidth>? columnWidths,
    }) {
      if (rows.isEmpty) return;
      sectionNames.add(title);
      totalRecords += rows.length;

      sections.add(
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                title,
                style: pw.TextStyle(
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                  color: primaryDark,
                ),
              ),
              pw.Text(
                'Records: ${rows.length}',
                style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                  color: textSecondary,
                ),
              ),
            ],
          ),
        ),
      );

      sections.add(
        pw.TableHelper.fromTextArray(
          headers: headers,
          data: rows,
          headerCount: 1,
          border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
          headerStyle: pw.TextStyle(
            fontSize: 8.5,
            fontWeight: pw.FontWeight.bold,
            color: textPrimary,
          ),
          headerDecoration: pw.BoxDecoration(color: headerBg),
          cellStyle: pw.TextStyle(fontSize: 8, color: textPrimary),
          oddRowDecoration: pw.BoxDecoration(color: stripeBg),
          cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          columnWidths: columnWidths,
        ),
      );
    }

    void buildPatientsSection() {
      final items = filterAndSort(snapshot.patients, 'registrationDate');
      addSection(
        title: 'Patients',
        headers: const [
          'patientId',
          'Full Name',
          'Phone',
          'Age / Gender',
          'Medical Condition',
          'Type',
          'Registered',
        ],
        columnWidths: const {
          0: pw.FlexColumnWidth(1.2),
          1: pw.FlexColumnWidth(1.6),
          2: pw.FlexColumnWidth(1.1),
          3: pw.FlexColumnWidth(1.0),
          4: pw.FlexColumnWidth(2.0),
          5: pw.FlexColumnWidth(0.9),
          6: pw.FlexColumnWidth(1.5),
        },
        rows: items.map((p) {
          final age = (p['age'] ?? '').toString();
          final gender = (p['gender'] ?? '').toString();
          return [
            truncateText(p['patientId'], 32),
            truncateText(p['fullName'], 40),
            truncateText(p['phone'], 20),
            '$age / $gender',
            truncateText(p['medicalCondition'], 50),
            truncateText(p['customerType'] ?? 'therapy', 20),
            formatDateCell(p['registrationDate']),
          ];
        }).toList(),
      );
    }

    void buildSessionsSection() {
      final items = filterAndSort(snapshot.sessions, 'sessionDate');
      addSection(
        title: 'Sessions',
        headers: const [
          'sessionId',
          'Patient ID',
          'Therapist',
          'Session Date',
          'Charges',
          'Status',
          'Treatment Notes',
        ],
        columnWidths: const {
          0: pw.FlexColumnWidth(1.2),
          1: pw.FlexColumnWidth(1.1),
          2: pw.FlexColumnWidth(1.4),
          3: pw.FlexColumnWidth(1.5),
          4: pw.FlexColumnWidth(1.0),
          5: pw.FlexColumnWidth(0.9),
          6: pw.FlexColumnWidth(2.2),
        },
        rows: items.map((s) {
          final charges = CsvBackupService.parseDouble(s['charges']);
          return [
            truncateText(s['sessionId'], 32),
            truncateText(s['patientId'], 32),
            truncateText(s['therapistName'], 35),
            formatDateCell(s['sessionDate']),
            'Rs. ${numFmt.format(charges)}',
            CsvBackupService.parsePaymentStatus(s['paymentStatus']),
            truncateText(s['treatmentNotes'], 60),
          ];
        }).toList(),
      );
    }

    void buildMassageChairSection() {
      final items = filterAndSort(snapshot.massageChairBills, 'sessionDate');
      addSection(
        title: 'Massage Chair Bills',
        headers: const [
          'billId',
          'Customer ID',
          'Customer Name',
          'Session Date',
          'Duration',
          'Fee',
          'Status',
        ],
        columnWidths: const {
          0: pw.FlexColumnWidth(1.2),
          1: pw.FlexColumnWidth(1.2),
          2: pw.FlexColumnWidth(1.8),
          3: pw.FlexColumnWidth(1.5),
          4: pw.FlexColumnWidth(1.0),
          5: pw.FlexColumnWidth(1.0),
          6: pw.FlexColumnWidth(0.9),
        },
        rows: items.map((b) {
          final fee = CsvBackupService.parseDouble(b['fee']);
          return [
            truncateText(b['billId'], 32),
            truncateText(b['customerId'], 32),
            truncateText(b['customerName'], 40),
            formatDateCell(b['sessionDate']),
            truncateText(b['duration'], 25),
            'Rs. ${numFmt.format(fee)}',
            CsvBackupService.parsePaymentStatus(b['paymentStatus']),
          ];
        }).toList(),
      );
    }

    void buildUsersSection() {
      final items = filterAndSort(snapshot.users, 'createdAt');
      addSection(
        title: 'Staff & Users (Unfiltered)',
        headers: const [
          'userId',
          'Full Name',
          'Email',
          'Role',
          'Status',
          'Rev %',
          'Created',
        ],
        columnWidths: const {
          0: pw.FlexColumnWidth(1.4),
          1: pw.FlexColumnWidth(1.5),
          2: pw.FlexColumnWidth(2.0),
          3: pw.FlexColumnWidth(0.9),
          4: pw.FlexColumnWidth(0.9),
          5: pw.FlexColumnWidth(0.7),
          6: pw.FlexColumnWidth(1.4),
        },
        rows: items.map((u) {
          final pct = CsvBackupService.parseDouble(u['revenuePercentage']);
          return [
            truncateText(u['userId'], 32),
            truncateText(u['fullName'], 35),
            truncateText(u['email'], 40),
            truncateText(u['role'], 20),
            truncateText(u['status'], 20),
            '${numFmt.format(pct)}%',
            formatDateCell(u['createdAt']),
          ];
        }).toList(),
      );
    }

    void buildActivityLogsSection() {
      final items = filterAndSort(snapshot.activityLogs, 'timestamp');
      addSection(
        title: 'Activity Logs',
        headers: const [
          'logId',
          'Action',
          'Performed By',
          'Role',
          'Timestamp',
          'Details',
        ],
        columnWidths: const {
          0: pw.FlexColumnWidth(1.2),
          1: pw.FlexColumnWidth(1.3),
          2: pw.FlexColumnWidth(1.3),
          3: pw.FlexColumnWidth(0.8),
          4: pw.FlexColumnWidth(1.5),
          5: pw.FlexColumnWidth(2.5),
        },
        rows: items.map((l) {
          return [
            truncateText(l['logId'], 32),
            truncateText(l['action'], 30),
            truncateText(l['performedByName'], 30),
            truncateText(l['role'], 20),
            formatDateCell(l['timestamp']),
            truncateText(l['details'], 70),
          ];
        }).toList(),
      );
    }

    void buildReassignmentLogsSection() {
      final items = filterAndSort(snapshot.reassignmentLogs, 'assignmentDate');
      addSection(
        title: 'Reassignment Logs',
        headers: const [
          'reassignmentId',
          'Patient',
          'Original Therapist',
          'Temporary Therapist',
          'Assigned Date',
          'Reverted',
        ],
        columnWidths: const {
          0: pw.FlexColumnWidth(1.2),
          1: pw.FlexColumnWidth(1.5),
          2: pw.FlexColumnWidth(1.4),
          3: pw.FlexColumnWidth(1.4),
          4: pw.FlexColumnWidth(1.5),
          5: pw.FlexColumnWidth(1.4),
        },
        rows: items.map((r) {
          return [
            truncateText(r['reassignmentId'], 32),
            truncateText(r['patientName'], 35),
            truncateText(r['originalTherapistName'], 30),
            truncateText(r['temporaryTherapistName'], 30),
            formatDateCell(r['assignmentDate']),
            r['revertDate'] != null ? formatDateCell(r['revertDate']) : 'Active',
          ];
        }).toList(),
      );
    }

    void buildSalaryReportSection() {
      final hasDateFilter = fromDate != null || toDate != null;
      final filteredSessions = filterAndSort(snapshot.sessions, 'sessionDate');
      if (hasDateFilter && filteredSessions.isEmpty) return;

      final therapists = snapshot.users.where((u) {
        final role = (u['role'] ?? '').toString().trim().toLowerCase();
        final status = (u['status'] ?? '').toString().trim();
        final isDeleted = u['isDeleted'] == true;
        return role == 'therapist' && status != 'Deleted' && !isDeleted;
      }).toList();

      if (therapists.isEmpty) return;

      final rows = therapists.map((therapist) {
        final userId = (therapist['userId'] ?? '').toString();
        final fullName = (therapist['fullName'] ?? '').toString();
        final email = (therapist['email'] ?? '').toString();
        final role = (therapist['role'] ?? 'Therapist').toString();
        final revenuePct =
            CsvBackupService.parseDouble(therapist['revenuePercentage']);

        final therapistSessions = filteredSessions.where(
          (s) => (s['therapistId'] ?? '').toString() == userId,
        );

        final int sessionsConducted = therapistSessions.length;
        // Salary counts ONLY Paid sessions, matching Dashboard salary logic.
        final double totalPaidRevenue = therapistSessions
            .where((s) =>
                CsvBackupService.parsePaymentStatus(s['paymentStatus']) == 'Paid')
            .fold<double>(
              0.0,
              (total, s) => total + CsvBackupService.parseDouble(s['charges']),
            );
        final double calculatedSalary = totalPaidRevenue * (revenuePct / 100);

        return [
          userId,
          truncateText(fullName, 35),
          email,
          role,
          '${numFmt.format(revenuePct)}%',
          '$sessionsConducted',
          'Rs. ${numFmt.format(CsvBackupService.roundNumber(totalPaidRevenue))}',
          'Rs. ${numFmt.format(CsvBackupService.roundNumber(calculatedSalary))}',
        ];
      }).toList();

      addSection(
        title: 'Staff & Salary Report (Paid Sessions Only)',
        headers: const [
          'userId',
          'Staff Name',
          'Email',
          'Role',
          'Rev %',
          'Sessions Conducted',
          'Paid Revenue',
          'Calculated Salary',
        ],
        rows: rows,
      );
    }

    void buildMonthlyPackagesSection() {
      final items = filterAndSort(snapshot.monthlyPackages, 'createdAt');
      addSection(
        title: 'Monthly Packages',
        headers: const [
          'packageId',
          'Patient ID',
          'Month',
          'Amount',
          'Discount',
          'Waived',
          'Sessions',
          'Status',
        ],
        rows: items.map((pkg) {
          return [
            truncateText(pkg['packageId'], 32),
            truncateText(pkg['patientId'], 24),
            truncateText(pkg['monthKey'], 12),
            'Rs. ${numFmt.format(CsvBackupService.parseDouble(pkg['packageAmount']))}',
            'Rs. ${numFmt.format(CsvBackupService.parseDouble(pkg['discountAmount']))}',
            'Rs. ${numFmt.format(CsvBackupService.parseDouble(pkg['waivedAmount']))}',
            truncateText(pkg['sessionsIncluded'], 8),
            truncateText(pkg['status'], 16),
          ];
        }).toList(),
      );
    }

    void buildPackagePaymentsSection() {
      final items = filterAndSort(snapshot.packagePayments, 'paymentDate');
      addSection(
        title: 'Package Payments',
        headers: const [
          'paymentId',
          'Package ID',
          'Patient ID',
          'Amount',
          'Date',
          'Method',
          'Carry-Fwd',
          'Voided',
        ],
        rows: items.map((pay) {
          return [
            truncateText(pay['paymentId'], 24),
            truncateText(pay['packageId'], 32),
            truncateText(pay['patientId'], 20),
            'Rs. ${numFmt.format(CsvBackupService.parseDouble(pay['amount']))}',
            formatDateCell(pay['paymentDate']),
            truncateText(pay['method'], 16),
            pay['isAdvanceCarryForward'] == true ? 'Yes' : 'No',
            pay['isVoided'] == true ? 'Yes' : 'No',
          ];
        }).toList(),
      );
    }

    void buildClinicSettingsSection() {
      final items = filterAndSort(snapshot.clinicSettings, 'updatedAt');
      addSection(
        title: 'Clinic Settings',
        headers: const [
          'settingId',
          'Package Salary Basis',
          'Updated At',
          'Updated By',
        ],
        rows: items.map((s) {
          return [
            truncateText(s['settingId'], 20),
            truncateText(s['packageSalaryBasis'], 20),
            formatDateCell(s['updatedAt']),
            truncateText(s['updatedBy'], 24),
          ];
        }).toList(),
      );
    }

    switch (exportType) {
      case BackupExportType.allData:
        buildPatientsSection();
        buildSessionsSection();
        buildMassageChairSection();
        buildUsersSection();
        buildActivityLogsSection();
        buildReassignmentLogsSection();
        buildMonthlyPackagesSection();
        buildPackagePaymentsSection();
        buildClinicSettingsSection();
        buildSalaryReportSection();
        break;
      case BackupExportType.patients:
        buildPatientsSection();
        break;
      case BackupExportType.sessions:
        buildSessionsSection();
        break;
      case BackupExportType.massageChairBills:
        buildMassageChairSection();
        break;
      case BackupExportType.staffSalaryReport:
        buildSalaryReportSection();
        break;
      case BackupExportType.activityLogs:
        buildActivityLogsSection();
        break;
      case BackupExportType.users:
        buildUsersSection();
        break;
      case BackupExportType.reassignmentLogs:
        buildReassignmentLogsSection();
        break;
      case BackupExportType.monthlyPackages:
        buildMonthlyPackagesSection();
        break;
      case BackupExportType.packagePayments:
        buildPackagePaymentsSection();
        break;
      case BackupExportType.clinicSettings:
        buildClinicSettingsSection();
        break;
    }

    if (sections.isEmpty) {
      return null;
    }

    final rangeLabel = _formatDateRange(
      fromDate: fromDate,
      toDate: toDate,
      fmt: dateOnlyFmt,
    );

    final pdf = pw.Document();
    pdf.addPage(
      pw.MultiPage(
        maxPages: 1000,
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.fromLTRB(24, 24, 24, 28),
        header: (context) {
          if (context.pageNumber != 1) {
            return pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 8),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    '$clinicName - Full Data Backup Report',
                    style: pw.TextStyle(
                      fontSize: 9,
                      fontWeight: pw.FontWeight.bold,
                      color: textSecondary,
                    ),
                  ),
                  pw.Text(
                    'Date Range: $rangeLabel',
                    style: pw.TextStyle(fontSize: 8.5, color: textSecondary),
                  ),
                ],
              ),
            );
          }

          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Row(
                    children: [
                      if (logoImage != null) ...[
                        pw.Container(
                          width: 44,
                          height: 44,
                          decoration: pw.BoxDecoration(
                            borderRadius: pw.BorderRadius.circular(6),
                            border: pw.Border.all(color: PdfColors.grey300),
                          ),
                          child: pw.ClipRRect(
                            horizontalRadius: 6,
                            verticalRadius: 6,
                            child: pw.Image(logoImage, fit: pw.BoxFit.cover),
                          ),
                        ),
                        pw.SizedBox(width: 12),
                      ],
                      pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            clinicName,
                            style: pw.TextStyle(
                              fontSize: 18,
                              fontWeight: pw.FontWeight.bold,
                              color: primaryDark,
                            ),
                          ),
                          pw.SizedBox(height: 2),
                          pw.Text(
                            'Full Data Backup Report',
                            style: pw.TextStyle(
                              fontSize: 13,
                              fontWeight: pw.FontWeight.bold,
                              color: primaryColor,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        'Export Date: ${dateTimeFmt.format(effectiveExportDate)}',
                        style: pw.TextStyle(fontSize: 9, color: textPrimary),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        'Date Range: $rangeLabel',
                        style: pw.TextStyle(fontSize: 9, color: textSecondary),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        'Scope: ${exportType.label}',
                        style: pw.TextStyle(fontSize: 9, color: textSecondary),
                      ),
                    ],
                  ),
                ],
              ),
              pw.SizedBox(height: 8),
              pw.Divider(color: primaryColor, thickness: 1.2),
            ],
          );
        },
        footer: (context) {
          return pw.Column(
            mainAxisSize: pw.MainAxisSize.min,
            children: [
              pw.Divider(color: PdfColors.grey300, thickness: 0.6),
              pw.SizedBox(height: 4),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Expanded(
                    child: pw.Text(
                      footerNote,
                      style: pw.TextStyle(
                        fontSize: 8,
                        fontWeight: pw.FontWeight.bold,
                        color: textSecondary,
                      ),
                    ),
                  ),
                  pw.SizedBox(width: 12),
                  pw.Text(
                    'Page ${context.pageNumber} of ${context.pagesCount}',
                    style: pw.TextStyle(fontSize: 8, color: textSecondary),
                  ),
                ],
              ),
            ],
          );
        },
        build: (context) => sections,
      ),
    );

    final bytes = await pdf.save();
    return GeneratedPdfBackup(
      fileName: buildFileName(
        clinicName: clinicName,
        exportDate: effectiveExportDate,
      ),
      bytes: bytes,
      sectionNames: sectionNames,
      totalRecords: totalRecords,
    );
  }

  static String _formatDateRange({
    DateTime? fromDate,
    DateTime? toDate,
    required DateFormat fmt,
  }) {
    if (fromDate == null && toDate == null) return 'All Dates';
    if (fromDate != null && toDate != null) {
      return '${fmt.format(fromDate)} - ${fmt.format(toDate)}';
    }
    if (fromDate != null) return 'From ${fmt.format(fromDate)}';
    return 'Until ${fmt.format(toDate!)}';
  }
}
