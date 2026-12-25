import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../../core/constants/app_strings.dart';
import '../../../models/monthly_package_model.dart';
import '../../../models/package_payment_model.dart';
import '../../../models/patient_model.dart';
import '../../../models/session_model.dart';
import 'package_calculator.dart';

class PackageStatementMonthEntry {
  final MonthlyPackageModel package;
  final PackageFinancialSummary summary;
  final int sessionsUsed;
  final List<PackagePaymentModel> payments;

  const PackageStatementMonthEntry({
    required this.package,
    required this.summary,
    required this.sessionsUsed,
    required this.payments,
  });
}

class PatientPackageStatement {
  final String patientId;
  final String patientName;
  final List<PackageStatementMonthEntry> months;
  final double totalEffectiveAmount;
  final double totalWaivedAmount;
  final double totalPaid;
  final double totalRemaining;
  final double advanceBalance;

  const PatientPackageStatement({
    required this.patientId,
    required this.patientName,
    required this.months,
    required this.totalEffectiveAmount,
    required this.totalWaivedAmount,
    required this.totalPaid,
    required this.totalRemaining,
    required this.advanceBalance,
  });
}

class PackageStatementBuilder {
  /// Builds a month-wise statement whose totals always come from [PackageCalculator].
  static PatientPackageStatement build({
    required PatientModel patient,
    required List<MonthlyPackageModel> packages,
    required List<PackagePaymentModel> payments,
    required List<SessionModel> sessions,
  }) {
    final sortedPackages = packages
        .where((p) => p.patientId == patient.patientId)
        .toList()
      ..sort((a, b) => b.monthKey.compareTo(a.monthKey));

    double totalEffective = 0.0;
    double totalWaived = 0.0;
    double totalPaid = 0.0;
    double totalRemaining = 0.0;
    final months = <PackageStatementMonthEntry>[];

    for (final pkg in sortedPackages) {
      final summary = PackageCalculator.summarizePackage(
        package: pkg,
        payments: payments,
      );
      final sessionsUsed = PackageCalculator.countSessionsForMonth(
        sessions: sessions,
        patientId: patient.patientId,
        monthKey: pkg.monthKey,
      );
      final pkgPayments = payments
          .where((p) => p.packageId == pkg.packageId)
          .toList()
        ..sort((a, b) => b.paymentDate.compareTo(a.paymentDate));

      totalEffective += summary.effectiveAmount;
      totalWaived += summary.waivedAmount;
      totalPaid += summary.paidTotal;
      totalRemaining += summary.remaining;

      months.add(PackageStatementMonthEntry(
        package: pkg,
        summary: summary,
        sessionsUsed: sessionsUsed,
        payments: pkgPayments,
      ));
    }

    final advanceBalance = PackageCalculator.computeUnallocatedAdvance(
      packages: sortedPackages,
      payments: payments,
    );

    return PatientPackageStatement(
      patientId: patient.patientId,
      patientName: patient.fullName,
      months: months,
      totalEffectiveAmount: totalEffective,
      totalWaivedAmount: totalWaived,
      totalPaid: totalPaid,
      totalRemaining: totalRemaining,
      advanceBalance: advanceBalance,
    );
  }

  /// Generates a printable PDF for the patient's month-wise package statement.
  static Future<Uint8List> generatePdfBytes({
    required PatientPackageStatement statement,
    String clinicName = AppStrings.appName,
  }) async {
    final doc = pw.Document();
    final numFmt = NumberFormat('#,##0');
    final dateFmt = DateFormat('dd MMM yyyy');
    String rs(double v) => 'Rs. ${numFmt.format(v)}';

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) {
          final widgets = <pw.Widget>[
            pw.Text(
              clinicName,
              style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: PdfColors.blue800),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              'Monthly Package Statement',
              style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            pw.Text('Patient: ${statement.patientName} (${statement.patientId})'),
            pw.Text('Generated: ${dateFmt.format(DateTime.now())}'),
            pw.SizedBox(height: 12),
            pw.Divider(),
            pw.SizedBox(height: 8),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Total Effective: ${rs(statement.totalEffectiveAmount)}'),
                pw.Text('Total Paid: ${rs(statement.totalPaid)}'),
                pw.Text('Total Remaining: ${rs(statement.totalRemaining)}'),
              ],
            ),
            if (statement.totalWaivedAmount > 0 || statement.advanceBalance > 0) ...[
              pw.SizedBox(height: 4),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('Total Waived: ${rs(statement.totalWaivedAmount)}'),
                  pw.Text('Advance Balance: ${rs(statement.advanceBalance)}'),
                ],
              ),
            ],
            pw.SizedBox(height: 16),
          ];

          for (final entry in statement.months) {
            widgets.add(
              pw.Container(
                margin: const pw.EdgeInsets.only(bottom: 14),
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey400, width: 0.7),
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text(
                          '${entry.package.monthKey} (${entry.sessionsUsed}/${entry.package.sessionsIncluded} sessions)',
                          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
                        ),
                        pw.Text(
                          entry.summary.displayStatus,
                          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11),
                        ),
                      ],
                    ),
                    pw.SizedBox(height: 6),
                    pw.Text(
                      'Amount: ${rs(entry.summary.packageAmount)}  |  '
                      'Discount: ${rs(entry.summary.discountAmount)}  |  '
                      'Waived: ${rs(entry.summary.waivedAmount)}  |  '
                      'Paid: ${rs(entry.summary.paidTotal)}  |  '
                      'Remaining: ${rs(entry.summary.remaining)}',
                      style: const pw.TextStyle(fontSize: 9.5),
                    ),
                    if (entry.payments.isNotEmpty) ...[
                      pw.SizedBox(height: 6),
                      pw.TableHelper.fromTextArray(
                        headers: const ['Date', 'Method', 'Amount', 'Note', 'Flags'],
                        headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.5),
                        cellStyle: const pw.TextStyle(fontSize: 8.5),
                        data: entry.payments.map((p) {
                          final flags = <String>[];
                          if (p.isAdvanceCarryForward) flags.add('Carry-Forward');
                          if (p.isVoided) flags.add('VOIDED');
                          return [
                            dateFmt.format(p.paymentDate),
                            p.method,
                            rs(p.amount),
                            p.note ?? '-',
                            flags.isEmpty ? '-' : flags.join(', '),
                          ];
                        }).toList(),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }

          return widgets;
        },
      ),
    );

    return doc.save();
  }
}
