import 'package:flutter_test/flutter_test.dart';
import 'package:physio_therapy_clinic/features/packages/domain/package_salary_calculator.dart';
import 'package:physio_therapy_clinic/models/clinic_settings_model.dart';
import 'package:physio_therapy_clinic/models/monthly_package_model.dart';
import 'package:physio_therapy_clinic/models/package_payment_model.dart';
import 'package:physio_therapy_clinic/models/session_model.dart';

void main() {
  test('daily 0 + package revenue share 2,500 at 30% -> Calculated Salary 750; totals sum matches', () {
    const monthKey = '2026-12';
    final pkg = MonthlyPackageModel(
      packageId: 'PT-1_$monthKey',
      patientId: 'PT-1',
      monthKey: monthKey,
      packageAmount: 5000,
      sessionsIncluded: 26,
      createdAt: DateTime(2026, 12, 1),
      updatedAt: DateTime(2026, 12, 1),
    );
    final payments = [
      PackagePaymentModel(
        paymentId: 'PAY-1',
        packageId: pkg.packageId,
        patientId: 'PT-1',
        amount: 5000,
        paymentDate: DateTime(2026, 12, 2),
        method: 'Cash',
        createdAt: DateTime(2026, 12, 2),
      ),
    ];
    final sessions = [
      SessionModel(
        sessionId: 'S-1',
        patientId: 'PT-1',
        sessionDate: DateTime(2026, 12, 3),
        treatmentNotes: '',
        charges: 0,
        paymentStatus: 'Paid',
        nextRecommendation: '',
        therapistId: 'T-1',
        packageId: pkg.packageId,
        monthKey: monthKey,
      ),
      SessionModel(
        sessionId: 'S-2',
        patientId: 'PT-1',
        sessionDate: DateTime(2026, 12, 4),
        treatmentNotes: '',
        charges: 0,
        paymentStatus: 'Paid',
        nextRecommendation: '',
        therapistId: 'T-2',
        packageId: pkg.packageId,
        monthKey: monthKey,
      ),
    ];

    final allocation = PackageSalaryCalculator.allocateForMonth(
      monthKey: monthKey,
      packages: [pkg],
      payments: payments,
      sessions: sessions,
      basis: ClinicSettingsModel.basisInstalment,
    );

    final t1 = PackageSalaryCalculator.computeTherapistBreakdown(
      therapistId: 'T-1',
      revenuePercentage: 30,
      periodSessions: sessions,
      allocation: allocation,
    );
    final t2 = PackageSalaryCalculator.computeTherapistBreakdown(
      therapistId: 'T-2',
      revenuePercentage: 40,
      periodSessions: sessions,
      allocation: allocation,
    );

    expect(t1.dailyPaidRevenue, equals(0.0));
    expect(t1.packageRevenueShare, equals(2500.0));
    expect(t1.totalRevenue, equals(2500.0));
    expect(t1.calculatedSalary, equals(750.0));

    expect(t2.packageRevenueShare, equals(2500.0));
    expect(t2.calculatedSalary, equals(1000.0));

    final totalSalaryExpense = t1.calculatedSalary + t2.calculatedSalary;
    expect(totalSalaryExpense, equals(1750.0));
  });
}
