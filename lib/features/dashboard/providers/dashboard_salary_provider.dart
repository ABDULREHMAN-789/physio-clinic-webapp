import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../models/clinic_settings_model.dart';
import '../../../models/monthly_package_model.dart';
import '../../../models/package_payment_model.dart';
import '../../../models/user_model.dart';
import '../../packages/domain/package_salary_calculator.dart';
import '../../packages/providers/monthly_package_provider.dart';
import '../../sessions/providers/sessions_provider.dart';
import '../../staff/providers/staff_provider.dart';

/// StateProvider holding the currently selected month and year for staff salary calculations.
/// Defaults to the 1st of the current month.
final salaryMonthFilterProvider = StateProvider<DateTime>((ref) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, 1);
});

/// Data holder for aggregated staff salary and performance metrics.
class StaffSalarySummary {
  final UserModel staff;
  final int sessionsCount;
  final double dailyRevenueGenerated;
  final double packageRevenueShare;
  final double totalRevenueGenerated;
  final double calculatedSalary;

  const StaffSalarySummary({
    required this.staff,
    required this.sessionsCount,
    this.dailyRevenueGenerated = 0.0,
    this.packageRevenueShare = 0.0,
    required this.totalRevenueGenerated,
    required this.calculatedSalary,
  });
}

/// Computes package salary allocation for the currently selected month.
final currentMonthPackageAllocationProvider = Provider<PackageSalaryAllocation>((ref) {
  final sessionsList = ref.watch(sessionsStreamProvider).valueOrNull ?? [];
  final packages = ref.watch(allMonthlyPackagesStreamProvider).valueOrNull ?? const <MonthlyPackageModel>[];
  final payments = ref.watch(allPackagePaymentsStreamProvider).valueOrNull ?? const <PackagePaymentModel>[];
  final settings = ref.watch(salarySettingsStreamProvider).valueOrNull ?? const ClinicSettingsModel();
  final selectedMonth = ref.watch(salaryMonthFilterProvider);
  final monthKey = MonthlyPackageModel.buildMonthKey(selectedMonth);

  return PackageSalaryCalculator.allocateForMonth(
    monthKey: monthKey,
    packages: packages,
    payments: payments,
    sessions: sessionsList,
    basis: settings.packageSalaryBasis,
  );
});

/// Unallocated package revenue (money received with 0 sessions conducted yet).
final unallocatedPackageRevenueProvider = Provider<double>((ref) {
  return ref.watch(currentMonthPackageAllocationProvider).unallocatedPackageRevenue;
});

/// Selector/Provider that computes staff salary and performance summary for the selected month.
/// Listens to [staffProvider], [sessionsStreamProvider], [salaryMonthFilterProvider],
/// and monthly package streams + clinic salary basis setting.
final staffSalarySummaryProvider = Provider<List<StaffSalarySummary>>((ref) {
  final staffList = ref.watch(staffProvider).valueOrNull ?? [];
  final sessionsList = ref.watch(sessionsStreamProvider).valueOrNull ?? [];
  final selectedMonth = ref.watch(salaryMonthFilterProvider);
  final allocation = ref.watch(currentMonthPackageAllocationProvider);

  // Filter conducted sessions to only those in the selected month & year
  final monthSessions = sessionsList.where((s) =>
    s.sessionDate.year == selectedMonth.year &&
    s.sessionDate.month == selectedMonth.month,
  ).toList();

  return staffList.map((therapist) {
    final breakdown = PackageSalaryCalculator.computeTherapistBreakdown(
      therapistId: therapist.userId,
      revenuePercentage: therapist.revenuePercentage,
      periodSessions: monthSessions,
      allocation: allocation,
    );

    return StaffSalarySummary(
      staff: therapist,
      sessionsCount: breakdown.sessionsConducted,
      dailyRevenueGenerated: breakdown.dailyPaidRevenue,
      packageRevenueShare: breakdown.packageRevenueShare,
      totalRevenueGenerated: breakdown.totalRevenue,
      calculatedSalary: breakdown.calculatedSalary,
    );
  }).toList();
});
