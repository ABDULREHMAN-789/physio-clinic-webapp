import 'dart:math' as math;
import '../../../models/monthly_package_model.dart';
import '../../../models/package_payment_model.dart';
import '../../../models/patient_model.dart';
import '../../../models/session_model.dart';

/// Derived financial summary for a single monthly package.
/// Always computed from the package terms and its non-voided payments.
class PackageFinancialSummary {
  final double packageAmount;
  final double discountAmount;
  final double effectiveAmount;
  final double waivedAmount;
  final double paidTotal;
  final double remaining;
  final double overpayment;
  final String status;

  const PackageFinancialSummary({
    required this.packageAmount,
    required this.discountAmount,
    required this.effectiveAmount,
    required this.waivedAmount,
    required this.paidTotal,
    required this.remaining,
    required this.overpayment,
    required this.status,
  });

  String get displayStatus => MonthlyPackageModel.displayStatus(status);
}

class PackageCalculator {
  static const double _epsilon = 0.0001;

  /// Computes paidTotal, remaining, overpayment, and status from non-voided payments.
  static PackageFinancialSummary summarizePackage({
    required MonthlyPackageModel package,
    required List<PackagePaymentModel> payments,
  }) {
    final pkgAmount = math.max(0.0, package.packageAmount);
    final discount = math.max(0.0, package.discountAmount);
    final effective = math.max(0.0, pkgAmount - discount);
    final waived = math.max(0.0, package.waivedAmount);

    final paidTotal = payments
        .where((p) => p.packageId == package.packageId && !p.isVoided)
        .fold<double>(0.0, (sum, p) => sum + math.max(0.0, p.amount));

    final netDueAfterWaive = math.max(0.0, effective - waived);
    final remaining = math.max(0.0, netDueAfterWaive - paidTotal);
    final overpayment = math.max(0.0, paidTotal - netDueAfterWaive);

    final String status;
    if (waived > _epsilon && remaining <= _epsilon) {
      status = paidTotal <= _epsilon
          ? MonthlyPackageModel.statusWaived
          : MonthlyPackageModel.statusClosed;
    } else if (effective <= _epsilon) {
      status = MonthlyPackageModel.statusWaived;
    } else if (paidTotal >= netDueAfterWaive - _epsilon) {
      status = MonthlyPackageModel.statusPaid;
    } else if (paidTotal > _epsilon) {
      status = MonthlyPackageModel.statusPartiallyPaid;
    } else {
      status = MonthlyPackageModel.statusUnpaid;
    }

    return PackageFinancialSummary(
      packageAmount: pkgAmount,
      discountAmount: discount,
      effectiveAmount: effective,
      waivedAmount: waived,
      paidTotal: paidTotal,
      remaining: remaining <= _epsilon ? 0.0 : remaining,
      overpayment: overpayment <= _epsilon ? 0.0 : overpayment,
      status: status,
    );
  }

  /// Computes unallocated advance balance across all of a patient's packages.
  ///
  /// Rule (prevents double-counting):
  /// unallocatedAdvance = sum(package overpayment) - sum(non-voided carry-forward payments)
  static double computeUnallocatedAdvance({
    required List<MonthlyPackageModel> packages,
    required List<PackagePaymentModel> payments,
  }) {
    final totalOverpayment = packages.fold<double>(0.0, (sum, pkg) {
      final summary = summarizePackage(package: pkg, payments: payments);
      return sum + summary.overpayment;
    });

    final totalCarryForwardApplied = payments
        .where((p) => !p.isVoided && p.isAdvanceCarryForward)
        .fold<double>(0.0, (sum, p) => sum + math.max(0.0, p.amount));

    final balance = totalOverpayment - totalCarryForwardApplied;
    return balance <= _epsilon ? 0.0 : balance;
  }

  /// Computes how much advance should be carried forward into a newly created package.
  static double computeCarryForwardAmount({
    required double availableAdvance,
    required double newPackageEffectiveAmount,
  }) {
    if (availableAdvance <= _epsilon || newPackageEffectiveAmount <= _epsilon) {
      return 0.0;
    }
    return math.min(availableAdvance, newPackageEffectiveAmount);
  }

  /// Counts sessions belonging to a patient for a specific package monthKey (YYYY-MM).
  /// Matches either explicit session.monthKey / session.packageId or sessionDate month.
  static int countSessionsForMonth({
    required List<SessionModel> sessions,
    required String patientId,
    required String monthKey,
  }) {
    final expectedPackageId = MonthlyPackageModel.buildPackageId(patientId, monthKey);
    return sessions.where((s) {
      if (s.patientId != patientId) return false;
      if (s.packageId == expectedPackageId || s.monthKey == monthKey) return true;
      return MonthlyPackageModel.buildMonthKey(s.sessionDate) == monthKey;
    }).length;
  }

  /// Returns true when the NEXT session logged will exceed the included package count.
  static bool isNextSessionExtra({
    required int usedCount,
    required int includedCount,
  }) {
    return usedCount >= includedCount;
  }

  /// Determines whether a package should be auto-created for [monthKey] when Admin opens it.
  /// Returns the renewalSource ('first' or 'auto'), or null if it must be created manually.
  static String? autoRenewalSourceForMonth({
    required PatientModel patient,
    required List<MonthlyPackageModel> existingPackages,
    required String monthKey,
  }) {
    if (!patient.isMonthlyPackage) return null;
    if (existingPackages.any((p) => p.monthKey == monthKey)) return null;
    if (existingPackages.isEmpty) {
      return MonthlyPackageModel.renewalFirst;
    }
    return patient.autoRenewPackage ? MonthlyPackageModel.renewalAuto : null;
  }
}
