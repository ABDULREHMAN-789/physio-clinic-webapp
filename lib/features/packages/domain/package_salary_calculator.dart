import 'dart:math' as math;
import '../../../models/clinic_settings_model.dart';
import '../../../models/monthly_package_model.dart';
import '../../../models/package_payment_model.dart';
import '../../../models/session_model.dart';
import 'package_calculator.dart';

class PackageSalaryAllocation {
  final Map<String, double> therapistPackageRevenue;
  final double unallocatedPackageRevenue;
  final double totalRecognizedRevenue;

  const PackageSalaryAllocation({
    required this.therapistPackageRevenue,
    required this.unallocatedPackageRevenue,
    required this.totalRecognizedRevenue,
  });

  double revenueForTherapist(String therapistId) =>
      therapistPackageRevenue[therapistId] ?? 0.0;
}

class MonthlyPackagesDashboardMetrics {
  final double collectedThisMonth;
  final double totalRemainingDues;
  final int paidCount;
  final int partiallyPaidCount;
  final int unpaidCount;

  const MonthlyPackagesDashboardMetrics({
    required this.collectedThisMonth,
    required this.totalRemainingDues,
    required this.paidCount,
    required this.partiallyPaidCount,
    required this.unpaidCount,
  });
}

class TherapistSalaryBreakdown {
  final double dailyPaidRevenue;
  final double packageRevenueShare;
  final double totalRevenue;
  final int sessionsConducted;
  final double calculatedSalary;

  const TherapistSalaryBreakdown({
    required this.dailyPaidRevenue,
    required this.packageRevenueShare,
    required this.totalRevenue,
    required this.sessionsConducted,
    required this.calculatedSalary,
  });
}

class PackageSalaryCalculator {
  static const double _epsilon = 0.0001;

  /// Computes recognized package revenue for salary for a single package.
  ///
  /// - `instalment`: actual non-voided payments applied to this package, capped
  ///   at `max(0, effectiveAmount - waivedAmount)`. Overpayment stays as advance
  ///   for future months and is never double-counted.
  /// - `fullPaid`: `effectiveAmount` ONLY when status is `Paid` (fully paid), else `0`.
  /// - Waived and discount amounts NEVER count as salary revenue.
  static double recognizedRevenueForPackage({
    required MonthlyPackageModel package,
    required List<PackagePaymentModel> allPayments,
    required String basis,
  }) {
    final summary = PackageCalculator.summarizePackage(
      package: package,
      payments: allPayments,
    );

    final netDueAfterWaive = math.max(0.0, summary.effectiveAmount - summary.waivedAmount);

    if (basis == ClinicSettingsModel.basisFullPaid) {
      return summary.status == MonthlyPackageModel.statusPaid
          ? summary.effectiveAmount
          : 0.0;
    }

    // Default: instalment basis — actual non-voided payments applied to this package.
    final applied = math.min(summary.paidTotal, netDueAfterWaive);
    return applied <= _epsilon ? 0.0 : applied;
  }

  /// Splits package revenue across therapists who actually conducted sessions
  /// for each package's patient in that month.
  ///
  /// If a package has recognized revenue but 0 sessions conducted yet,
  /// the revenue is held in `unallocatedPackageRevenue` (never guessed).
  static PackageSalaryAllocation allocateForMonth({
    required String monthKey,
    required List<MonthlyPackageModel> packages,
    required List<PackagePaymentModel> payments,
    required List<SessionModel> sessions,
    required String basis,
  }) {
    final monthPackages = packages.where((p) => p.monthKey == monthKey).toList();
    final therapistTotals = <String, double>{};
    double unallocated = 0.0;
    double totalRecognized = 0.0;

    for (final pkg in monthPackages) {
      final recognized = recognizedRevenueForPackage(
        package: pkg,
        allPayments: payments,
        basis: basis,
      );
      if (recognized <= _epsilon) continue;
      totalRecognized += recognized;

      final pkgSessions = sessions.where((s) {
        if (s.patientId != pkg.patientId) return false;
        if (s.packageId == pkg.packageId || s.monthKey == pkg.monthKey) return true;
        return MonthlyPackageModel.buildMonthKey(s.sessionDate) == pkg.monthKey;
      }).toList();

      if (pkgSessions.isEmpty) {
        unallocated += recognized;
        continue;
      }

      final totalSessionsThatMonth = pkgSessions.length;
      final countsByTherapist = <String, int>{};
      int unassignedCount = 0;

      for (final s in pkgSessions) {
        final tid = (s.therapistId ?? '').trim();
        if (tid.isEmpty) {
          unassignedCount++;
        } else {
          countsByTherapist[tid] = (countsByTherapist[tid] ?? 0) + 1;
        }
      }

      for (final entry in countsByTherapist.entries) {
        final share = recognized * (entry.value / totalSessionsThatMonth);
        therapistTotals[entry.key] = (therapistTotals[entry.key] ?? 0.0) + share;
      }
      if (unassignedCount > 0) {
        unallocated += recognized * (unassignedCount / totalSessionsThatMonth);
      }
    }

    return PackageSalaryAllocation(
      therapistPackageRevenue: therapistTotals,
      unallocatedPackageRevenue: unallocated <= _epsilon ? 0.0 : unallocated,
      totalRecognizedRevenue: totalRecognized <= _epsilon ? 0.0 : totalRecognized,
    );
  }

  /// Unified salary computation used identically by Dashboard, Reports table,
  /// PDF export, and DOCX export.
  ///
  /// - Daily Paid-only revenue: sum of charges for sessions where
  ///   `!s.isMonthlyPackageSession && s.paymentStatus == 'Paid'`.
  /// - Package share: from [allocation].
  /// - Sessions Conducted: ALL sessions by this therapist (includes monthly).
  static TherapistSalaryBreakdown computeTherapistBreakdown({
    required String therapistId,
    required double revenuePercentage,
    required List<SessionModel> periodSessions,
    required PackageSalaryAllocation allocation,
  }) {
    final therapistSessions = periodSessions.where((s) => s.therapistId == therapistId).toList();
    final dailyPaidRevenue = therapistSessions
        .where((s) => !s.isMonthlyPackageSession && s.paymentStatus == 'Paid')
        .fold<double>(0.0, (sum, s) => sum + s.charges);
    final packageShare = allocation.revenueForTherapist(therapistId);
    final totalRevenue = dailyPaidRevenue + packageShare;
    final salary = totalRevenue * (revenuePercentage / 100);

    return TherapistSalaryBreakdown(
      dailyPaidRevenue: dailyPaidRevenue,
      packageRevenueShare: packageShare,
      totalRevenue: totalRevenue,
      sessionsConducted: therapistSessions.length,
      calculatedSalary: salary,
    );
  }

  /// Aggregates Monthly Packages metrics for the Dashboard card.
  /// Remaining dues exclude waived and discount amounts.
  static MonthlyPackagesDashboardMetrics computeDashboardMetrics({
    required String monthKey,
    required List<MonthlyPackageModel> packages,
    required List<PackagePaymentModel> payments,
  }) {
    final monthPackages = packages.where((p) => p.monthKey == monthKey).toList();
    double collected = 0.0;
    double remainingDues = 0.0;
    int paidCount = 0;
    int partiallyPaidCount = 0;
    int unpaidCount = 0;

    for (final pkg in monthPackages) {
      final summary = PackageCalculator.summarizePackage(
        package: pkg,
        payments: payments,
      );
      collected += math.min(summary.paidTotal, summary.effectiveAmount);
      remainingDues += summary.remaining;

      if (summary.status == MonthlyPackageModel.statusPaid) {
        paidCount++;
      } else if (summary.status == MonthlyPackageModel.statusPartiallyPaid) {
        partiallyPaidCount++;
      } else if (summary.status == MonthlyPackageModel.statusUnpaid) {
        unpaidCount++;
      }
    }

    return MonthlyPackagesDashboardMetrics(
      collectedThisMonth: collected,
      totalRemainingDues: remainingDues,
      paidCount: paidCount,
      partiallyPaidCount: partiallyPaidCount,
      unpaidCount: unpaidCount,
    );
  }
}
