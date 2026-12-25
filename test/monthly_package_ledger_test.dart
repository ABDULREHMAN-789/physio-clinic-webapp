import 'package:flutter_test/flutter_test.dart';
import 'package:physio_therapy_clinic/core/services/activity_log_service.dart';
import 'package:physio_therapy_clinic/features/packages/data/monthly_package_service.dart';
import 'package:physio_therapy_clinic/features/packages/domain/package_calculator.dart';
import 'package:physio_therapy_clinic/models/monthly_package_model.dart';
import 'package:physio_therapy_clinic/models/package_payment_model.dart';
import 'package:physio_therapy_clinic/models/patient_model.dart';
import 'package:physio_therapy_clinic/models/user_model.dart';

void main() {
  final adminUser = UserModel(
    userId: 'admin-1',
    fullName: 'Clinic Admin',
    email: 'admin@physioclinic.com',
    phone: '03000000000',
    role: 'Admin',
    status: 'Active',
    createdAt: DateTime(2026, 1, 1),
  );

  final monthlyPatient = PatientModel(
    patientId: 'PT-PKG-100',
    fullName: 'Package Test Patient',
    phone: '03001112223',
    age: 45,
    gender: 'Male',
    address: 'Test Lane',
    medicalCondition: 'Lumbar Rehab',
    notes: '',
    registrationDate: DateTime(2026, 12, 1),
    billingType: PatientModel.billingTypeMonthlyPackage,
    monthlyPackageAmount: 15000.0,
    monthlySessionsIncluded: 26,
    autoRenewPackage: true,
  );

  group('PackageCalculator & MonthlyPackageService', () {
    test('15,000 package paid 5,000 + 5,000 + 5,000 -> Paid, remaining 0', () async {
      final logService = MockActivityLogServiceImpl();
      final service = MockMonthlyPackageServiceImpl(logService);

      final pkg = await service.ensurePackageForMonth(
        patient: monthlyPatient,
        monthKey: '2026-12',
        renewalSource: MonthlyPackageModel.renewalFirst,
        actor: adminUser,
      );

      final p1 = await service.addPayment(
        pkg: pkg,
        amount: 5000,
        paymentDate: DateTime(2026, 12, 1),
        method: 'Cash',
        adminUser: adminUser,
      );
      final p2 = await service.addPayment(
        pkg: pkg,
        amount: 5000,
        paymentDate: DateTime(2026, 12, 10),
        method: 'EasyPaisa',
        adminUser: adminUser,
      );
      final p3 = await service.addPayment(
        pkg: pkg,
        amount: 5000,
        paymentDate: DateTime(2026, 12, 20),
        method: 'Bank Transfer',
        adminUser: adminUser,
      );

      final summary = PackageCalculator.summarizePackage(
        package: pkg,
        payments: [p1, p2, p3],
      );

      expect(summary.paidTotal, equals(15000.0));
      expect(summary.remaining, equals(0.0));
      expect(summary.overpayment, equals(0.0));
      expect(summary.status, equals(MonthlyPackageModel.statusPaid));
    });

    test('partial payment -> Partially Paid with remaining balance', () {
      final pkg = MonthlyPackageModel(
        packageId: 'PT-PKG-100_2026-12',
        patientId: 'PT-PKG-100',
        monthKey: '2026-12',
        packageAmount: 15000,
        sessionsIncluded: 26,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );
      final p1 = PackagePaymentModel(
        paymentId: 'P1',
        packageId: pkg.packageId,
        patientId: pkg.patientId,
        amount: 5000,
        paymentDate: DateTime(2026, 12, 2),
        method: 'Cash',
        createdAt: DateTime(2026, 12, 2),
      );

      final summary = PackageCalculator.summarizePackage(package: pkg, payments: [p1]);
      expect(summary.paidTotal, equals(5000.0));
      expect(summary.remaining, equals(10000.0));
      expect(summary.status, equals(MonthlyPackageModel.statusPartiallyPaid));
      expect(summary.displayStatus, equals('Partially Paid'));
    });

    test('voiding a payment restores remaining balance and updates status', () async {
      final logService = MockActivityLogServiceImpl();
      final service = MockMonthlyPackageServiceImpl(logService);

      final pkg = await service.ensurePackageForMonth(
        patient: monthlyPatient,
        monthKey: '2026-12',
        renewalSource: MonthlyPackageModel.renewalFirst,
        actor: adminUser,
      );
      final p1 = await service.addPayment(
        pkg: pkg,
        amount: 15000,
        paymentDate: DateTime(2026, 12, 1),
        method: 'Cash',
        adminUser: adminUser,
      );

      await service.voidPayment(
        payment: p1,
        pkg: pkg,
        reason: 'Entered wrong patient',
        adminUser: adminUser,
      );

      final payments = await service.streamPaymentsForPatient(monthlyPatient.patientId).first;
      final summary = PackageCalculator.summarizePackage(package: pkg, payments: payments);

      expect(payments.first.isVoided, isTrue);
      expect(payments.first.voidReason, equals('Entered wrong patient'));
      expect(summary.paidTotal, equals(0.0));
      expect(summary.remaining, equals(15000.0));
      expect(summary.status, equals(MonthlyPackageModel.statusUnpaid));
    });

    test('waive remaining closes package with salary-safe status', () async {
      final logService = MockActivityLogServiceImpl();
      final service = MockMonthlyPackageServiceImpl(logService);

      // Case A: partially paid then waived -> Closed
      final pkgA = await service.ensurePackageForMonth(
        patient: monthlyPatient,
        monthKey: '2026-12',
        renewalSource: MonthlyPackageModel.renewalFirst,
        actor: adminUser,
      );
      await service.addPayment(
        pkg: pkgA,
        amount: 5000,
        paymentDate: DateTime(2026, 12, 2),
        method: 'Cash',
        adminUser: adminUser,
      );
      await service.waiveRemaining(
        pkg: pkgA,
        reason: 'Patient discontinued due to travel',
        adminUser: adminUser,
      );

      final packagesA = await service.streamPackagesForPatient(monthlyPatient.patientId).first;
      final paymentsA = await service.streamPaymentsForPatient(monthlyPatient.patientId).first;
      final updatedA = packagesA.firstWhere((p) => p.packageId == pkgA.packageId);
      final summaryA = PackageCalculator.summarizePackage(package: updatedA, payments: paymentsA);

      expect(updatedA.waivedAmount, equals(10000.0));
      expect(summaryA.remaining, equals(0.0));
      expect(summaryA.status, equals(MonthlyPackageModel.statusClosed));

      // Case B: nothing paid then waived -> Waived
      final pkgB = await service.ensurePackageForMonth(
        patient: monthlyPatient,
        monthKey: '2027-01',
        renewalSource: MonthlyPackageModel.renewalManual,
        actor: adminUser,
      );
      await service.waiveRemaining(
        pkg: pkgB,
        reason: 'Full fee waiver',
        adminUser: adminUser,
      );

      final packagesB = await service.streamPackagesForPatient(monthlyPatient.patientId).first;
      final paymentsB = await service.streamPaymentsForPatient(monthlyPatient.patientId).first;
      final updatedB = packagesB.firstWhere((p) => p.packageId == pkgB.packageId);
      final summaryB = PackageCalculator.summarizePackage(package: updatedB, payments: paymentsB);

      expect(summaryB.remaining, equals(0.0));
      expect(summaryB.status, equals(MonthlyPackageModel.statusWaived));
    });

    test('overpayment creates advance and carries forward to next month without double-counting', () async {
      final logService = MockActivityLogServiceImpl();
      final service = MockMonthlyPackageServiceImpl(logService);

      final decPkg = await service.ensurePackageForMonth(
        patient: monthlyPatient,
        monthKey: '2026-12',
        renewalSource: MonthlyPackageModel.renewalFirst,
        actor: adminUser,
      );

      await service.addPayment(
        pkg: decPkg,
        amount: 20000, // 5,000 overpayment
        paymentDate: DateTime(2026, 12, 1),
        method: 'Bank Transfer',
        adminUser: adminUser,
      );

      final decPackages = await service.streamPackagesForPatient(monthlyPatient.patientId).first;
      final decPayments = await service.streamPaymentsForPatient(monthlyPatient.patientId).first;
      final decSummary = PackageCalculator.summarizePackage(package: decPkg, payments: decPayments);

      expect(decSummary.paidTotal, equals(20000.0));
      expect(decSummary.remaining, equals(0.0));
      expect(decSummary.overpayment, equals(5000.0));
      expect(
        PackageCalculator.computeUnallocatedAdvance(packages: decPackages, payments: decPayments),
        equals(5000.0),
      );

      // Now create January package -> 5,000 advance automatically carries forward
      final janPkg = await service.ensurePackageForMonth(
        patient: monthlyPatient,
        monthKey: '2027-01',
        renewalSource: MonthlyPackageModel.renewalAuto,
        actor: adminUser,
      );

      final allPackages = await service.streamPackagesForPatient(monthlyPatient.patientId).first;
      final allPayments = await service.streamPaymentsForPatient(monthlyPatient.patientId).first;
      final janSummary = PackageCalculator.summarizePackage(package: janPkg, payments: allPayments);
      final cfPayments = allPayments.where((p) => p.packageId == janPkg.packageId && p.isAdvanceCarryForward).toList();

      expect(cfPayments.length, equals(1));
      expect(cfPayments.first.amount, equals(5000.0));
      expect(janSummary.paidTotal, equals(5000.0));
      expect(janSummary.remaining, equals(10000.0));
      expect(janSummary.status, equals(MonthlyPackageModel.statusPartiallyPaid));
      expect(
        PackageCalculator.computeUnallocatedAdvance(packages: allPackages, payments: allPayments),
        equals(0.0),
      );
    });

    test('ensurePackageForMonth is idempotent (no duplicate on double-tap/retry)', () async {
      final logService = MockActivityLogServiceImpl();
      final service = MockMonthlyPackageServiceImpl(logService);

      final first = await service.ensurePackageForMonth(
        patient: monthlyPatient,
        monthKey: '2026-12',
        renewalSource: MonthlyPackageModel.renewalFirst,
        actor: adminUser,
      );
      final second = await service.ensurePackageForMonth(
        patient: monthlyPatient,
        monthKey: '2026-12',
        renewalSource: MonthlyPackageModel.renewalFirst,
        actor: adminUser,
      );

      final packages = await service.streamPackagesForPatient(monthlyPatient.patientId).first;
      expect(packages.length, equals(1));
      expect(second.packageId, equals(first.packageId));
    });

    test('discount lowers effective amount and status calculates against effective amount', () async {
      final logService = MockActivityLogServiceImpl();
      final service = MockMonthlyPackageServiceImpl(logService);

      final pkg = await service.ensurePackageForMonth(
        patient: monthlyPatient,
        monthKey: '2026-12',
        renewalSource: MonthlyPackageModel.renewalFirst,
        actor: adminUser,
      );
      await service.applyDiscount(
        pkg: pkg,
        discountAmount: 3000,
        reason: 'Senior citizen discount',
        adminUser: adminUser,
      );
      await service.addPayment(
        pkg: pkg,
        amount: 12000,
        paymentDate: DateTime(2026, 12, 5),
        method: 'Cash',
        adminUser: adminUser,
      );

      final packages = await service.streamPackagesForPatient(monthlyPatient.patientId).first;
      final payments = await service.streamPaymentsForPatient(monthlyPatient.patientId).first;
      final updated = packages.firstWhere((p) => p.packageId == pkg.packageId);
      final summary = PackageCalculator.summarizePackage(package: updated, payments: payments);

      expect(summary.effectiveAmount, equals(12000.0));
      expect(summary.remaining, equals(0.0));
      expect(summary.status, equals(MonthlyPackageModel.statusPaid));
    });
  });
}
