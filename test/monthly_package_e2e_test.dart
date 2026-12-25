import 'package:flutter_test/flutter_test.dart';
import 'package:physio_therapy_clinic/core/services/activity_log_service.dart';
import 'package:physio_therapy_clinic/features/backup/data/csv_backup_service.dart';
import 'package:physio_therapy_clinic/features/backup/data/csv_import_service.dart';
import 'package:physio_therapy_clinic/features/backup/data/excel_backup_service.dart';
import 'package:physio_therapy_clinic/features/backup/data/excel_import_service.dart';
import 'package:physio_therapy_clinic/features/packages/data/monthly_package_service.dart';
import 'package:physio_therapy_clinic/features/packages/domain/package_calculator.dart';
import 'package:physio_therapy_clinic/features/packages/domain/package_salary_calculator.dart';
import 'package:physio_therapy_clinic/features/packages/domain/package_statement_builder.dart';
import 'package:physio_therapy_clinic/models/clinic_settings_model.dart';
import 'package:physio_therapy_clinic/models/monthly_package_model.dart';
import 'package:physio_therapy_clinic/models/patient_model.dart';
import 'package:physio_therapy_clinic/models/session_model.dart';
import 'package:physio_therapy_clinic/models/user_model.dart';

void main() {
  test('Full Monthly Package E2E scenario + regressions (mock)', () async {
    final admin = UserModel(
      userId: 'admin-1',
      fullName: 'Clinic Admin',
      email: 'admin@physioclinic.com',
      phone: '03000000000',
      role: 'Admin',
      status: 'Active',
      createdAt: DateTime(2026, 1, 1),
    );
    final therapistA = UserModel(
      userId: 'T-A',
      fullName: 'Therapist A',
      email: 'ta@physioclinic.com',
      phone: '03000000001',
      role: 'Therapist',
      status: 'Active',
      createdAt: DateTime(2026, 1, 1),
      revenuePercentage: 40,
    );
    final therapistB = UserModel(
      userId: 'T-B',
      fullName: 'Therapist B',
      email: 'tb@physioclinic.com',
      phone: '03000000002',
      role: 'Therapist',
      status: 'Active',
      createdAt: DateTime(2026, 1, 1),
      revenuePercentage: 30,
    );

    final logService = MockActivityLogServiceImpl();
    final pkgService = MockMonthlyPackageServiceImpl(logService);

    // 1. Create monthly patient 15,000 / 26 with auto-renew ON
    final patient = PatientModel(
      patientId: 'PT-E2E-1',
      fullName: 'E2E Monthly Patient',
      phone: '03009998887',
      age: 38,
      gender: 'Male',
      address: 'Clinic Street',
      medicalCondition: 'ACL Rehab',
      notes: '',
      registrationDate: DateTime(2026, 12, 1),
      billingType: PatientModel.billingTypeMonthlyPackage,
      monthlyPackageAmount: 15000,
      monthlySessionsIncluded: 26,
      autoRenewPackage: true,
    );

    // 2. Ensure Dec package created (idempotent)
    final decPkg = await pkgService.ensurePackageForMonth(
      patient: patient,
      monthKey: '2026-12',
      renewalSource: MonthlyPackageModel.renewalFirst,
      actor: admin,
    );
    expect(decPkg.packageAmount, equals(15000.0));
    expect(decPkg.sessionsIncluded, equals(26));
    expect(decPkg.status, equals(MonthlyPackageModel.statusUnpaid));

    // 3. Pay 5,000 + 5,000 + 5,000 instalments -> Paid, remaining 0
    await pkgService.addPayment(
      pkg: decPkg,
      amount: 5000,
      paymentDate: DateTime(2026, 12, 2),
      method: 'Cash',
      adminUser: admin,
    );
    var payments = await pkgService.streamPaymentsForPatient(patient.patientId).first;
    var summary = PackageCalculator.summarizePackage(package: decPkg, payments: payments);
    expect(summary.status, equals(MonthlyPackageModel.statusPartiallyPaid));
    expect(summary.remaining, equals(10000.0));

    await pkgService.addPayment(
      pkg: decPkg,
      amount: 5000,
      paymentDate: DateTime(2026, 12, 10),
      method: 'EasyPaisa',
      adminUser: admin,
    );
    await pkgService.addPayment(
      pkg: decPkg,
      amount: 5000,
      paymentDate: DateTime(2026, 12, 20),
      method: 'Bank Transfer',
      adminUser: admin,
    );
    payments = await pkgService.streamPaymentsForPatient(patient.patientId).first;
    summary = PackageCalculator.summarizePackage(package: decPkg, payments: payments);
    expect(summary.status, equals(MonthlyPackageModel.statusPaid));
    expect(summary.paidTotal, equals(15000.0));
    expect(summary.remaining, equals(0.0));

    // 4. Log sessions by two therapists: 20 by A, 6 by B, then 1 extra session by A (27 total)
    final sessions = <SessionModel>[
      ...List.generate(
        20,
        (i) => SessionModel(
          sessionId: 'SE-A-$i',
          patientId: patient.patientId,
          sessionDate: DateTime(2026, 12, (i % 28) + 1),
          treatmentNotes: 'Session A-$i',
          charges: 0.0,
          paymentStatus: 'Paid',
          nextRecommendation: '',
          therapistId: therapistA.userId,
          therapistName: therapistA.fullName,
          packageId: decPkg.packageId,
          monthKey: '2026-12',
        ),
      ),
      ...List.generate(
        6,
        (i) => SessionModel(
          sessionId: 'SE-B-$i',
          patientId: patient.patientId,
          sessionDate: DateTime(2026, 12, (i % 28) + 1),
          treatmentNotes: 'Session B-$i',
          charges: 0.0,
          paymentStatus: 'Paid',
          nextRecommendation: '',
          therapistId: therapistB.userId,
          therapistName: therapistB.fullName,
          packageId: decPkg.packageId,
          monthKey: '2026-12',
        ),
      ),
    ];

    // Check 26-session split before extra
    final alloc26 = PackageSalaryCalculator.allocateForMonth(
      monthKey: '2026-12',
      packages: [decPkg],
      payments: payments,
      sessions: sessions,
      basis: ClinicSettingsModel.basisInstalment,
    );
    expect(alloc26.revenueForTherapist('T-A'), closeTo(15000.0 * 20 / 26, 0.01));
    expect(alloc26.revenueForTherapist('T-B'), closeTo(15000.0 * 6 / 26, 0.01));
    expect(PackageCalculator.isNextSessionExtra(usedCount: 26, includedCount: 26), isTrue);

    // Add 27th (extra) session by A at Rs. 0
    sessions.add(SessionModel(
      sessionId: 'SE-EXTRA-27',
      patientId: patient.patientId,
      sessionDate: DateTime(2026, 12, 30),
      treatmentNotes: 'Extra session 27',
      charges: 0.0,
      paymentStatus: 'Paid',
      nextRecommendation: '',
      therapistId: therapistA.userId,
      therapistName: therapistA.fullName,
      packageId: decPkg.packageId,
      monthKey: '2026-12',
    ));

    // Verify both instalment and fullPaid bases with 27 actual sessions (21/6)
    for (final basis in [ClinicSettingsModel.basisInstalment, ClinicSettingsModel.basisFullPaid]) {
      final alloc27 = PackageSalaryCalculator.allocateForMonth(
        monthKey: '2026-12',
        packages: [decPkg],
        payments: payments,
        sessions: sessions,
        basis: basis,
      );
      expect(alloc27.revenueForTherapist('T-A'), closeTo(15000.0 * 21 / 27, 0.01));
      expect(alloc27.revenueForTherapist('T-B'), closeTo(15000.0 * 6 / 27, 0.01));
      expect(alloc27.unallocatedPackageRevenue, equals(0.0));
    }

    // 5. Overpay 1,000 advance -> next month auto-renew applies advance (no double-count)
    await pkgService.addPayment(
      pkg: decPkg,
      amount: 1000,
      paymentDate: DateTime(2026, 12, 28),
      method: 'Cash',
      note: 'Advance payment',
      adminUser: admin,
    );
    var allPkgs = await pkgService.streamAllPackages().first;
    var allPayments = await pkgService.streamAllPayments().first;
    expect(
      PackageCalculator.computeUnallocatedAdvance(packages: allPkgs, payments: allPayments),
      equals(1000.0),
    );
    // Dec salary revenue stays capped at 15,000
    final decAllocAfterOverpay = PackageSalaryCalculator.allocateForMonth(
      monthKey: '2026-12',
      packages: allPkgs,
      payments: allPayments,
      sessions: sessions,
      basis: ClinicSettingsModel.basisInstalment,
    );
    expect(decAllocAfterOverpay.totalRecognizedRevenue, equals(15000.0));

    // Auto-renew Jan 2027
    final renewalSource = PackageCalculator.autoRenewalSourceForMonth(
      patient: patient,
      existingPackages: allPkgs,
      monthKey: '2027-01',
    );
    expect(renewalSource, equals(MonthlyPackageModel.renewalAuto));
    final janPkg = await pkgService.ensurePackageForMonth(
      patient: patient,
      monthKey: '2027-01',
      renewalSource: renewalSource!,
      actor: admin,
    );
    // Retry yields same single package
    final janRetry = await pkgService.ensurePackageForMonth(
      patient: patient,
      monthKey: '2027-01',
      renewalSource: renewalSource,
      actor: admin,
    );
    expect(janRetry.packageId, equals(janPkg.packageId));

    allPkgs = await pkgService.streamAllPackages().first;
    allPayments = await pkgService.streamAllPayments().first;
    final janSummary = PackageCalculator.summarizePackage(package: janPkg, payments: allPayments);
    expect(janSummary.paidTotal, equals(1000.0));
    expect(janSummary.remaining, equals(14000.0));
    expect(janSummary.status, equals(MonthlyPackageModel.statusPartiallyPaid));
    expect(
      PackageCalculator.computeUnallocatedAdvance(packages: allPkgs, payments: allPayments),
      equals(0.0),
    );

    // Statement totals match calculator
    final statement = PackageStatementBuilder.build(
      patient: patient,
      packages: allPkgs,
      payments: allPayments,
      sessions: sessions,
    );
    expect(statement.totalEffectiveAmount, equals(30000.0)); // Dec 15k + Jan 15k
    expect(statement.totalPaid, equals(17000.0)); // Dec 16k + Jan 1k CF
    expect(statement.totalRemaining, equals(14000.0)); // Jan remaining
    expect(statement.advanceBalance, equals(0.0));

    // 6. Backup export includes all collections + import preview skip-existing works
    await pkgService.updatePackageSalaryBasis(
      basis: ClinicSettingsModel.basisInstalment,
      adminUser: admin,
    );
    final settings = await pkgService.streamSalarySettings().first;
    final snapshot = ClinicBackupSnapshot(
      patients: [patient.toMap()],
      sessions: sessions.map((s) => s.toMap()).toList(),
      massageChairBills: const [],
      users: [admin.toMap(), therapistA.toMap(), therapistB.toMap()],
      activityLogs: const [],
      reassignmentLogs: const [],
      monthlyPackages: allPkgs.map((p) => p.toMap()).toList(),
      packagePayments: allPayments.map((p) => p.toMap()).toList(),
      clinicSettings: [
        {'settingId': ClinicSettingsModel.salaryDocId, ...settings.toMap()},
      ],
    );

    final csvExport = CsvBackupService().generateExportFiles(
      snapshot: snapshot,
      exportType: BackupExportType.allData,
    );
    final byType = {for (final f in csvExport.files) f.backupType: f};
    expect(byType['monthly_packages']!.recordCount, equals(2));
    expect(byType['package_payments']!.recordCount, equals(5)); // 3 + 1 overpay + 1 CF
    expect(byType['clinic_settings']!.recordCount, equals(1));
    expect(byType['sessions']!.recordCount, equals(27));

    final excelExport = ExcelBackupService().generateWorkbook(
      snapshot: snapshot,
      exportType: BackupExportType.allData,
    );
    expect(excelExport, isNotNull);

    final existingAll = ExistingClinicIds({
      ImportCollectionType.patients: {patient.patientId},
      ImportCollectionType.users: {admin.userId, therapistA.userId, therapistB.userId},
      ImportCollectionType.monthlyPackages: allPkgs.map((p) => p.packageId).toSet(),
      ImportCollectionType.packagePayments: allPayments.map((p) => p.paymentId).toSet(),
      ImportCollectionType.sessions: sessions.map((s) => s.sessionId).toSet(),
      ImportCollectionType.clinicSettings: {ClinicSettingsModel.salaryDocId},
    });
    final preview = ExcelImportService().buildWorkbookPreview(
      fileName: excelExport!.fileName,
      bytes: excelExport.bytes,
      existingIds: existingAll,
      csvImportService: CsvImportService(),
    );
    for (final sp in preview.sheetPreviews) {
      expect(sp.newCount, equals(0), reason: 'Expected all rows skipped in ${sp.fileName}');
      expect(sp.existingCount, equals(sp.totalRows));
      expect(sp.invalidCount, equals(0));
    }

    // 7. Regressions
    // Legacy patient reads as Daily
    final legacyPatient = PatientModel.fromMap({
      'patientId': 'PT-LEG',
      'fullName': 'Legacy',
      'phone': '0300',
      'age': 30,
      'gender': 'Male',
      'address': 'A',
      'medicalCondition': 'B',
      'notes': '',
      'registrationDate': '2026-01-01T00:00:00.000Z',
    });
    expect(legacyPatient.billingType, equals(PatientModel.billingTypeDaily));
    expect(legacyPatient.isMonthlyPackage, isFalse);

    // Therapist blocked from creating package or changing salary basis
    expect(
      () => pkgService.ensurePackageForMonth(
        patient: patient,
        monthKey: '2027-02',
        renewalSource: MonthlyPackageModel.renewalManual,
        actor: therapistA,
      ),
      throwsA(isA<StateError>()),
    );
    expect(
      () => pkgService.updatePackageSalaryBasis(
        basis: ClinicSettingsModel.basisFullPaid,
        adminUser: therapistA,
      ),
      throwsA(isA<StateError>()),
    );

    // Daily Paid-only salary unchanged
    final dailyBreakdown = PackageSalaryCalculator.computeTherapistBreakdown(
      therapistId: 'T-A',
      revenuePercentage: 40,
      periodSessions: [
        SessionModel(
          sessionId: 'D1',
          patientId: 'PT-LEG',
          sessionDate: DateTime(2026, 12, 1),
          treatmentNotes: '',
          charges: 2000,
          paymentStatus: 'Paid',
          nextRecommendation: '',
          therapistId: 'T-A',
        ),
        SessionModel(
          sessionId: 'D2',
          patientId: 'PT-LEG',
          sessionDate: DateTime(2026, 12, 2),
          treatmentNotes: '',
          charges: 3000,
          paymentStatus: 'Unpaid',
          nextRecommendation: '',
          therapistId: 'T-A',
        ),
      ],
      allocation: const PackageSalaryAllocation(
        therapistPackageRevenue: {},
        unallocatedPackageRevenue: 0,
        totalRecognizedRevenue: 0,
      ),
    );
    expect(dailyBreakdown.dailyPaidRevenue, equals(2000.0));
    expect(dailyBreakdown.calculatedSalary, equals(800.0));
  });
}
