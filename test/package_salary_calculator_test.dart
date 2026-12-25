import 'package:flutter_test/flutter_test.dart';
import 'package:physio_therapy_clinic/features/packages/domain/package_salary_calculator.dart';
import 'package:physio_therapy_clinic/models/clinic_settings_model.dart';
import 'package:physio_therapy_clinic/models/monthly_package_model.dart';
import 'package:physio_therapy_clinic/models/package_payment_model.dart';
import 'package:physio_therapy_clinic/models/session_model.dart';

void main() {
  const monthKey = '2026-12';

  List<SessionModel> makeMonthlySessions({
    required String patientId,
    required String therapistId,
    required int count,
    String targetMonthKey = monthKey,
  }) {
    final parts = targetMonthKey.split('-');
    final year = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    return List.generate(
      count,
      (i) => SessionModel(
        sessionId: 'SE-$patientId-$therapistId-$i',
        patientId: patientId,
        sessionDate: DateTime(year, month, (i % 28) + 1),
        treatmentNotes: 'Monthly session',
        charges: 0.0,
        paymentStatus: 'Paid',
        nextRecommendation: '',
        therapistId: therapistId,
        therapistName: therapistId,
        packageId: MonthlyPackageModel.buildPackageId(patientId, targetMonthKey),
        monthKey: targetMonthKey,
      ),
    );
  }

  group('PackageSalaryCalculator', () {
    test('13,000 package with 20 vs 6 sessions splits 10,000 / 3,000 before percentage', () {
      final pkg = MonthlyPackageModel(
        packageId: 'PT-1_$monthKey',
        patientId: 'PT-1',
        monthKey: monthKey,
        packageAmount: 13000,
        sessionsIncluded: 26,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );
      final payments = [
        PackagePaymentModel(
          paymentId: 'PKP-1',
          packageId: pkg.packageId,
          patientId: 'PT-1',
          amount: 13000,
          paymentDate: DateTime(2026, 12, 1),
          method: 'Cash',
          createdAt: DateTime(2026, 12, 1),
        ),
      ];
      final sessions = [
        ...makeMonthlySessions(patientId: 'PT-1', therapistId: 'T-A', count: 20),
        ...makeMonthlySessions(patientId: 'PT-1', therapistId: 'T-B', count: 6),
      ];

      final allocation = PackageSalaryCalculator.allocateForMonth(
        monthKey: monthKey,
        packages: [pkg],
        payments: payments,
        sessions: sessions,
        basis: ClinicSettingsModel.basisInstalment,
      );

      expect(allocation.revenueForTherapist('T-A'), closeTo(10000.0, 0.01));
      expect(allocation.revenueForTherapist('T-B'), closeTo(3000.0, 0.01));
      expect(allocation.unallocatedPackageRevenue, equals(0.0));

      final breakdownA = PackageSalaryCalculator.computeTherapistBreakdown(
        therapistId: 'T-A',
        revenuePercentage: 40,
        periodSessions: sessions,
        allocation: allocation,
      );
      final breakdownB = PackageSalaryCalculator.computeTherapistBreakdown(
        therapistId: 'T-B',
        revenuePercentage: 40,
        periodSessions: sessions,
        allocation: allocation,
      );

      expect(breakdownA.sessionsConducted, equals(20));
      expect(breakdownA.calculatedSalary, closeTo(4000.0, 0.01));
      expect(breakdownB.sessionsConducted, equals(6));
      expect(breakdownB.calculatedSalary, closeTo(1200.0, 0.01));
    });

    test('instalment basis recognizes partial payment proportionally', () {
      final pkg = MonthlyPackageModel(
        packageId: 'PT-1_$monthKey',
        patientId: 'PT-1',
        monthKey: monthKey,
        packageAmount: 13000,
        sessionsIncluded: 26,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );
      final partialPayments = [
        PackagePaymentModel(
          paymentId: 'PKP-1',
          packageId: pkg.packageId,
          patientId: 'PT-1',
          amount: 6500,
          paymentDate: DateTime(2026, 12, 2),
          method: 'Cash',
          createdAt: DateTime(2026, 12, 2),
        ),
      ];
      final sessions = [
        ...makeMonthlySessions(patientId: 'PT-1', therapistId: 'T-A', count: 20),
        ...makeMonthlySessions(patientId: 'PT-1', therapistId: 'T-B', count: 6),
      ];

      final allocation = PackageSalaryCalculator.allocateForMonth(
        monthKey: monthKey,
        packages: [pkg],
        payments: partialPayments,
        sessions: sessions,
        basis: ClinicSettingsModel.basisInstalment,
      );

      expect(allocation.revenueForTherapist('T-A'), closeTo(5000.0, 0.01));
      expect(allocation.revenueForTherapist('T-B'), closeTo(1500.0, 0.01));
    });

    test('fullPaid basis gives 0 until fully paid, then full effective amount', () {
      final pkg = MonthlyPackageModel(
        packageId: 'PT-1_$monthKey',
        patientId: 'PT-1',
        monthKey: monthKey,
        packageAmount: 13000,
        sessionsIncluded: 26,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );
      final sessions = [
        ...makeMonthlySessions(patientId: 'PT-1', therapistId: 'T-A', count: 20),
        ...makeMonthlySessions(patientId: 'PT-1', therapistId: 'T-B', count: 6),
      ];

      final p1 = PackagePaymentModel(
        paymentId: 'PKP-1',
        packageId: pkg.packageId,
        patientId: 'PT-1',
        amount: 6500,
        paymentDate: DateTime(2026, 12, 2),
        method: 'Cash',
        createdAt: DateTime(2026, 12, 2),
      );
      final allocPartial = PackageSalaryCalculator.allocateForMonth(
        monthKey: monthKey,
        packages: [pkg],
        payments: [p1],
        sessions: sessions,
        basis: ClinicSettingsModel.basisFullPaid,
      );
      expect(allocPartial.revenueForTherapist('T-A'), equals(0.0));
      expect(allocPartial.revenueForTherapist('T-B'), equals(0.0));

      final p2 = PackagePaymentModel(
        paymentId: 'PKP-2',
        packageId: pkg.packageId,
        patientId: 'PT-1',
        amount: 6500,
        paymentDate: DateTime(2026, 12, 15),
        method: 'Bank Transfer',
        createdAt: DateTime(2026, 12, 15),
      );
      final allocFull = PackageSalaryCalculator.allocateForMonth(
        monthKey: monthKey,
        packages: [pkg],
        payments: [p1, p2],
        sessions: sessions,
        basis: ClinicSettingsModel.basisFullPaid,
      );
      expect(allocFull.revenueForTherapist('T-A'), closeTo(10000.0, 0.01));
      expect(allocFull.revenueForTherapist('T-B'), closeTo(3000.0, 0.01));
    });

    test('waived and discount amounts never count toward salary', () {
      final pkg = MonthlyPackageModel(
        packageId: 'PT-1_$monthKey',
        patientId: 'PT-1',
        monthKey: monthKey,
        packageAmount: 15000,
        discountAmount: 3000, // effective = 12,000
        waivedAmount: 7000,   // remaining waived after 5,000 paid -> Closed
        sessionsIncluded: 26,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );
      final payments = [
        PackagePaymentModel(
          paymentId: 'PKP-1',
          packageId: pkg.packageId,
          patientId: 'PT-1',
          amount: 5000,
          paymentDate: DateTime(2026, 12, 2),
          method: 'Cash',
          createdAt: DateTime(2026, 12, 2),
        ),
      ];
      final sessions = makeMonthlySessions(patientId: 'PT-1', therapistId: 'T-A', count: 10);

      final instalmentAlloc = PackageSalaryCalculator.allocateForMonth(
        monthKey: monthKey,
        packages: [pkg],
        payments: payments,
        sessions: sessions,
        basis: ClinicSettingsModel.basisInstalment,
      );
      expect(instalmentAlloc.revenueForTherapist('T-A'), equals(5000.0));

      final fullPaidAlloc = PackageSalaryCalculator.allocateForMonth(
        monthKey: monthKey,
        packages: [pkg],
        payments: payments,
        sessions: sessions,
        basis: ClinicSettingsModel.basisFullPaid,
      );
      expect(fullPaidAlloc.revenueForTherapist('T-A'), equals(0.0));
    });

    test('zero-session package revenue is held unallocated and never guessed', () {
      final pkg = MonthlyPackageModel(
        packageId: 'PT-1_$monthKey',
        patientId: 'PT-1',
        monthKey: monthKey,
        packageAmount: 10000,
        sessionsIncluded: 26,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );
      final payments = [
        PackagePaymentModel(
          paymentId: 'PKP-1',
          packageId: pkg.packageId,
          patientId: 'PT-1',
          amount: 10000,
          paymentDate: DateTime(2026, 12, 1),
          method: 'Cash',
          createdAt: DateTime(2026, 12, 1),
        ),
      ];

      final alloc = PackageSalaryCalculator.allocateForMonth(
        monthKey: monthKey,
        packages: [pkg],
        payments: payments,
        sessions: const [],
        basis: ClinicSettingsModel.basisInstalment,
      );

      expect(alloc.unallocatedPackageRevenue, equals(10000.0));
      expect(alloc.therapistPackageRevenue, isEmpty);
    });

    test('overpayment advance is excluded from source month and counted in target month', () {
      final decPkg = MonthlyPackageModel(
        packageId: 'PT-1_2026-12',
        patientId: 'PT-1',
        monthKey: '2026-12',
        packageAmount: 15000,
        sessionsIncluded: 26,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );
      final janPkg = MonthlyPackageModel(
        packageId: 'PT-1_2027-01',
        patientId: 'PT-1',
        monthKey: '2027-01',
        packageAmount: 15000,
        sessionsIncluded: 26,
        createdAt: DateTime(2027, 1, 1),
        updatedAt: DateTime(2027, 1, 1),
      );
      final payments = [
        PackagePaymentModel(
          paymentId: 'PKP-DEC',
          packageId: decPkg.packageId,
          patientId: 'PT-1',
          amount: 20000, // 5,000 overpayment
          paymentDate: DateTime(2026, 12, 1),
          method: 'Cash',
          createdAt: DateTime(2026, 12, 1),
        ),
        PackagePaymentModel(
          paymentId: 'CF_${janPkg.packageId}',
          packageId: janPkg.packageId,
          patientId: 'PT-1',
          amount: 5000,
          paymentDate: DateTime(2027, 1, 1),
          method: 'Other',
          isAdvanceCarryForward: true,
          createdAt: DateTime(2027, 1, 1),
        ),
      ];
      final decSessions = makeMonthlySessions(patientId: 'PT-1', therapistId: 'T-A', count: 10, targetMonthKey: '2026-12');
      final janSessions = makeMonthlySessions(patientId: 'PT-1', therapistId: 'T-A', count: 5, targetMonthKey: '2027-01');

      final decAlloc = PackageSalaryCalculator.allocateForMonth(
        monthKey: '2026-12',
        packages: [decPkg, janPkg],
        payments: payments,
        sessions: [...decSessions, ...janSessions],
        basis: ClinicSettingsModel.basisInstalment,
      );
      final janAlloc = PackageSalaryCalculator.allocateForMonth(
        monthKey: '2027-01',
        packages: [decPkg, janPkg],
        payments: payments,
        sessions: [...decSessions, ...janSessions],
        basis: ClinicSettingsModel.basisInstalment,
      );

      expect(decAlloc.revenueForTherapist('T-A'), equals(15000.0)); // capped, no overpayment counted here
      expect(janAlloc.revenueForTherapist('T-A'), equals(5000.0));  // advance counts in Jan
    });

    test('daily Paid-only unchanged and combines cleanly with package share', () {
      final dailyPaid = SessionModel(
        sessionId: 'SE-D1',
        patientId: 'PT-D1',
        sessionDate: DateTime(2026, 12, 5),
        treatmentNotes: 'Daily paid',
        charges: 2000,
        paymentStatus: 'Paid',
        nextRecommendation: '',
        therapistId: 'T-A',
      );
      final dailyUnpaid = SessionModel(
        sessionId: 'SE-D2',
        patientId: 'PT-D2',
        sessionDate: DateTime(2026, 12, 6),
        treatmentNotes: 'Daily unpaid',
        charges: 3000,
        paymentStatus: 'Unpaid',
        nextRecommendation: '',
        therapistId: 'T-A',
      );
      final monthly = makeMonthlySessions(patientId: 'PT-M1', therapistId: 'T-A', count: 10);
      final pkg = MonthlyPackageModel(
        packageId: 'PT-M1_$monthKey',
        patientId: 'PT-M1',
        monthKey: monthKey,
        packageAmount: 10000,
        sessionsIncluded: 26,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );
      final payments = [
        PackagePaymentModel(
          paymentId: 'PKP-M1',
          packageId: pkg.packageId,
          patientId: 'PT-M1',
          amount: 10000,
          paymentDate: DateTime(2026, 12, 1),
          method: 'Cash',
          createdAt: DateTime(2026, 12, 1),
        ),
      ];
      final allSessions = [dailyPaid, dailyUnpaid, ...monthly];

      final alloc = PackageSalaryCalculator.allocateForMonth(
        monthKey: monthKey,
        packages: [pkg],
        payments: payments,
        sessions: allSessions,
        basis: ClinicSettingsModel.basisInstalment,
      );
      final breakdown = PackageSalaryCalculator.computeTherapistBreakdown(
        therapistId: 'T-A',
        revenuePercentage: 50,
        periodSessions: allSessions,
        allocation: alloc,
      );

      expect(breakdown.sessionsConducted, equals(12)); // 2 daily + 10 monthly
      expect(breakdown.dailyPaidRevenue, equals(2000.0)); // unpaid 3000 excluded
      expect(breakdown.packageRevenueShare, equals(10000.0));
      expect(breakdown.totalRevenue, equals(12000.0));
      expect(breakdown.calculatedSalary, equals(6000.0)); // 50% of 12,000
    });

    test('dashboard metrics compute collected, remaining (excluding waived), and status counts', () {
      final paidPkg = MonthlyPackageModel(
        packageId: 'P1_$monthKey',
        patientId: 'P1',
        monthKey: monthKey,
        packageAmount: 10000,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );
      final partialPkg = MonthlyPackageModel(
        packageId: 'P2_$monthKey',
        patientId: 'P2',
        monthKey: monthKey,
        packageAmount: 15000,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );
      final unpaidPkg = MonthlyPackageModel(
        packageId: 'P3_$monthKey',
        patientId: 'P3',
        monthKey: monthKey,
        packageAmount: 8000,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );
      final waivedPkg = MonthlyPackageModel(
        packageId: 'P4_$monthKey',
        patientId: 'P4',
        monthKey: monthKey,
        packageAmount: 12000,
        waivedAmount: 12000,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );
      final payments = [
        PackagePaymentModel(
          paymentId: 'PAY-1',
          packageId: paidPkg.packageId,
          patientId: 'P1',
          amount: 10000,
          paymentDate: DateTime(2026, 12, 2),
          method: 'Cash',
          createdAt: DateTime(2026, 12, 2),
        ),
        PackagePaymentModel(
          paymentId: 'PAY-2',
          packageId: partialPkg.packageId,
          patientId: 'P2',
          amount: 5000,
          paymentDate: DateTime(2026, 12, 3),
          method: 'EasyPaisa',
          createdAt: DateTime(2026, 12, 3),
        ),
      ];

      final metrics = PackageSalaryCalculator.computeDashboardMetrics(
        monthKey: monthKey,
        packages: [paidPkg, partialPkg, unpaidPkg, waivedPkg],
        payments: payments,
      );

      expect(metrics.collectedThisMonth, equals(15000.0));
      expect(metrics.totalRemainingDues, equals(18000.0)); // 10,000 (partial) + 8,000 (unpaid); waived 12,000 excluded
      expect(metrics.paidCount, equals(1));
      expect(metrics.partiallyPaidCount, equals(1));
      expect(metrics.unpaidCount, equals(1));
    });
  });
}
