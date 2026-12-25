import 'package:flutter_test/flutter_test.dart';
import 'package:physio_therapy_clinic/features/backup/data/csv_backup_service.dart';
import 'package:physio_therapy_clinic/features/backup/data/csv_import_service.dart';
import 'package:physio_therapy_clinic/features/backup/data/excel_backup_service.dart';
import 'package:physio_therapy_clinic/features/backup/data/excel_import_service.dart';
import 'package:physio_therapy_clinic/features/backup/data/pdf_backup_service.dart';
import 'package:physio_therapy_clinic/features/packages/domain/package_calculator.dart';
import 'package:physio_therapy_clinic/features/packages/domain/package_statement_builder.dart';
import 'package:physio_therapy_clinic/models/monthly_package_model.dart';
import 'package:physio_therapy_clinic/models/package_payment_model.dart';
import 'package:physio_therapy_clinic/models/patient_model.dart';
import 'package:physio_therapy_clinic/models/session_model.dart';

void main() {
  final snapshot = ClinicBackupSnapshot(
    patients: [
      {
        'patientId': 'PT-M1',
        'fullName': 'Monthly Patient',
        'phone': '03001112222',
        'age': 40,
        'gender': 'Male',
        'address': 'Clinic Rd',
        'medicalCondition': 'Back Pain',
        'notes': '',
        'registrationDate': DateTime.utc(2026, 12, 1),
        'customerType': 'therapy',
        'billingType': 'MonthlyPackage',
        'monthlyPackageAmount': 15000.0,
        'monthlySessionsIncluded': 26,
        'autoRenewPackage': true,
      },
    ],
    sessions: [
      {
        'sessionId': 'SE-M1',
        'patientId': 'PT-M1',
        'sessionDate': DateTime.utc(2026, 12, 5),
        'treatmentNotes': 'Package rehab',
        'charges': 0.0,
        'paymentStatus': 'Paid',
        'nextRecommendation': '',
        'therapistId': 'U-T1',
        'therapistName': 'Dr. T1',
        'packageId': 'PT-M1_2026-12',
        'monthKey': '2026-12',
      },
    ],
    massageChairBills: const [],
    users: [
      {
        'userId': 'U-T1',
        'fullName': 'Dr. T1',
        'email': 't1@clinic.com',
        'phone': '03000000001',
        'role': 'Therapist',
        'status': 'Active',
        'createdAt': DateTime.utc(2026, 1, 1),
        'revenuePercentage': 40.0,
      },
    ],
    activityLogs: const [],
    reassignmentLogs: const [],
    monthlyPackages: [
      {
        'packageId': 'PT-M1_2026-12',
        'patientId': 'PT-M1',
        'monthKey': '2026-12',
        'packageAmount': 15000.0,
        'sessionsIncluded': 26,
        'discountAmount': 2000.0,
        'discountReason': 'Senior',
        'waivedAmount': 0.0,
        'waiveReason': '',
        'status': 'PartiallyPaid',
        'renewalSource': 'first',
        'createdAt': DateTime.utc(2026, 12, 1),
        'updatedAt': DateTime.utc(2026, 12, 2),
        'createdBy': 'admin-1',
      },
    ],
    packagePayments: [
      {
        'paymentId': 'PKP-1',
        'packageId': 'PT-M1_2026-12',
        'patientId': 'PT-M1',
        'amount': 5000.0,
        'paymentDate': DateTime.utc(2026, 12, 2),
        'method': 'Cash',
        'note': 'First instalment',
        'isAdvanceCarryForward': false,
        'isVoided': false,
        'voidReason': '',
        'recordedBy': 'admin-1',
        'createdAt': DateTime.utc(2026, 12, 2),
      },
    ],
    clinicSettings: [
      {
        'settingId': 'salary',
        'packageSalaryBasis': 'instalment',
        'updatedAt': DateTime.utc(2026, 12, 1),
        'updatedBy': 'admin-1',
      },
    ],
  );

  group('Monthly Package Backup / Import / Statement', () {
    test('CSV export includes new collections, counts, and patient/session package fields', () {
      final export = CsvBackupService().generateExportFiles(
        snapshot: snapshot,
        exportType: BackupExportType.allData,
        exportDate: DateTime(2026, 12, 25),
      );

      final byType = {for (final f in export.files) f.backupType: f};
      expect(byType.containsKey('monthly_packages'), isTrue);
      expect(byType.containsKey('package_payments'), isTrue);
      expect(byType.containsKey('clinic_settings'), isTrue);
      expect(byType['monthly_packages']!.recordCount, equals(1));
      expect(byType['package_payments']!.recordCount, equals(1));
      expect(byType['clinic_settings']!.recordCount, equals(1));

      final patientHeaders = CsvImportService.decodeCsvBytes(byType['patients']!.bytes).first;
      expect(patientHeaders, containsAll([
        'billingType',
        'monthlyPackageAmount',
        'monthlySessionsIncluded',
        'autoRenewPackage',
      ]));

      final sessionHeaders = CsvImportService.decodeCsvBytes(byType['sessions']!.bytes).first;
      expect(sessionHeaders, containsAll(['packageId', 'monthKey']));
    });

    test('CSV import round-trip validates packages/payments/settings and supports skip-existing', () {
      final export = CsvBackupService().generateExportFiles(
        snapshot: snapshot,
        exportType: BackupExportType.allData,
      );
      final byType = {for (final f in export.files) f.backupType: f};
      final importer = CsvImportService();

      const emptyIds = ExistingClinicIds({});
      final pkgPreview = importer.buildFilePreview(
        fileName: 'monthly_packages.csv',
        bytes: byType['monthly_packages']!.bytes,
        existingIds: emptyIds,
        queuedPatientIds: {'PT-M1'},
      );
      expect(pkgPreview.invalidCount, equals(0));
      expect(pkgPreview.newCount, equals(1));

      final payPreview = importer.buildFilePreview(
        fileName: 'package_payments.csv',
        bytes: byType['package_payments']!.bytes,
        existingIds: emptyIds,
        queuedPatientIds: {'PT-M1'},
        queuedPackageIds: {'PT-M1_2026-12'},
      );
      expect(payPreview.invalidCount, equals(0));
      expect(payPreview.newCount, equals(1));

      final settingsPreview = importer.buildFilePreview(
        fileName: 'clinic_settings.csv',
        bytes: byType['clinic_settings']!.bytes,
        existingIds: emptyIds,
      );
      expect(settingsPreview.invalidCount, equals(0));
      expect(settingsPreview.newCount, equals(1));

      // Skip-existing check
      final existingPkgIds = ExistingClinicIds({
        ImportCollectionType.monthlyPackages: {'PT-M1_2026-12'},
      });
      final skipPreview = importer.buildFilePreview(
        fileName: 'monthly_packages.csv',
        bytes: byType['monthly_packages']!.bytes,
        existingIds: existingPkgIds,
        queuedPatientIds: {'PT-M1'},
      );
      expect(skipPreview.newCount, equals(0));
      expect(skipPreview.existingCount, equals(1));
    });

    test('Excel export + import round-trip respects dependency order', () {
      final workbook = ExcelBackupService().generateWorkbook(
        snapshot: snapshot,
        exportType: BackupExportType.allData,
      );
      expect(workbook, isNotNull);
      expect(workbook!.sheetNames, containsAll([
        'Patients',
        'MonthlyPackages',
        'PackagePayments',
        'Sessions',
        'ClinicSettings',
        'SalaryReport',
      ]));

      final preview = ExcelImportService().buildWorkbookPreview(
        fileName: workbook.fileName,
        bytes: workbook.bytes,
        existingIds: const ExistingClinicIds({}),
        csvImportService: CsvImportService(),
      );

      expect(preview.hasSalaryReportSheet, isTrue);
      for (final sp in preview.sheetPreviews) {
        expect(sp.invalidCount, equals(0), reason: 'Unexpected invalid rows in ${sp.fileName}: ${sp.invalidRows.map((e) => e.reason).join('; ')}');
      }

      // Verify dependency order: patients -> monthly_packages -> package_payments -> sessions
      final orders = {
        for (final sp in preview.sheetPreviews)
          sp.selectedCollection!: sp.selectedCollection!.importOrder,
      };
      expect(orders[ImportCollectionType.patients]! < orders[ImportCollectionType.monthlyPackages]!, isTrue);
      expect(orders[ImportCollectionType.monthlyPackages]! < orders[ImportCollectionType.packagePayments]!, isTrue);
      expect(orders[ImportCollectionType.packagePayments]! < orders[ImportCollectionType.sessions]!, isTrue);
    });

    test('PDF backup export includes Monthly Packages, Package Payments, and Clinic Settings sections', () async {
      final pdf = await PdfBackupService().generateReport(
        snapshot: snapshot,
        exportType: BackupExportType.allData,
        logoBytesOverride: null,
      );
      expect(pdf, isNotNull);
      expect(pdf!.sectionNames, containsAll([
        'Monthly Packages',
        'Package Payments',
        'Clinic Settings',
      ]));
      expect(pdf.bytes.isNotEmpty, isTrue);
    });

    test('patient package statement totals match PackageCalculator and generate PDF bytes', () async {
      final patient = PatientModel(
        patientId: 'PT-M1',
        fullName: 'Monthly Patient',
        phone: '03001112222',
        age: 40,
        gender: 'Male',
        address: 'Clinic Rd',
        medicalCondition: 'Back Pain',
        notes: '',
        registrationDate: DateTime(2026, 12, 1),
        billingType: PatientModel.billingTypeMonthlyPackage,
        monthlyPackageAmount: 15000,
        monthlySessionsIncluded: 26,
      );
      final pkgDec = MonthlyPackageModel(
        packageId: 'PT-M1_2026-12',
        patientId: 'PT-M1',
        monthKey: '2026-12',
        packageAmount: 15000,
        discountAmount: 2000,
        sessionsIncluded: 26,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );
      final pay1 = PackagePaymentModel(
        paymentId: 'P1',
        packageId: pkgDec.packageId,
        patientId: 'PT-M1',
        amount: 5000,
        paymentDate: DateTime(2026, 12, 2),
        method: 'Cash',
        createdAt: DateTime(2026, 12, 2),
      );
      final s1 = SessionModel(
        sessionId: 'SE-1',
        patientId: 'PT-M1',
        sessionDate: DateTime(2026, 12, 3),
        treatmentNotes: 'Rehab',
        charges: 0,
        paymentStatus: 'Paid',
        nextRecommendation: '',
        packageId: pkgDec.packageId,
        monthKey: '2026-12',
      );

      final expected = PackageCalculator.summarizePackage(
        package: pkgDec,
        payments: [pay1],
      );
      final statement = PackageStatementBuilder.build(
        patient: patient,
        packages: [pkgDec],
        payments: [pay1],
        sessions: [s1],
      );

      expect(statement.totalEffectiveAmount, equals(expected.effectiveAmount));
      expect(statement.totalPaid, equals(expected.paidTotal));
      expect(statement.totalRemaining, equals(expected.remaining));
      expect(statement.months.first.sessionsUsed, equals(1));

      final pdfBytes = await PackageStatementBuilder.generatePdfBytes(statement: statement);
      expect(pdfBytes.isNotEmpty, isTrue);
    });
  });
}
