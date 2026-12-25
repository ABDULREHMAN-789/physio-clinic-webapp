import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../models/clinic_settings_model.dart';
import '../../../models/monthly_package_model.dart';
import '../../../models/package_payment_model.dart';
import '../../../models/patient_model.dart';
import '../../../models/user_model.dart';
import '../data/monthly_package_service.dart';

final patientPackagesStreamProvider =
    StreamProvider.family<List<MonthlyPackageModel>, String>((ref, patientId) {
  final service = ref.watch(monthlyPackageServiceProvider);
  return service.streamPackagesForPatient(patientId);
});

final patientPackagePaymentsStreamProvider =
    StreamProvider.family<List<PackagePaymentModel>, String>((ref, patientId) {
  final service = ref.watch(monthlyPackageServiceProvider);
  return service.streamPaymentsForPatient(patientId);
});

final allMonthlyPackagesStreamProvider =
    StreamProvider<List<MonthlyPackageModel>>((ref) {
  final service = ref.watch(monthlyPackageServiceProvider);
  return service.streamAllPackages();
});

final allPackagePaymentsStreamProvider =
    StreamProvider<List<PackagePaymentModel>>((ref) {
  final service = ref.watch(monthlyPackageServiceProvider);
  return service.streamAllPayments();
});

final salarySettingsStreamProvider =
    StreamProvider<ClinicSettingsModel>((ref) {
  final service = ref.watch(monthlyPackageServiceProvider);
  return service.streamSalarySettings();
});

class MonthlyPackageOperationState {
  final bool isLoading;
  final String? error;

  const MonthlyPackageOperationState({
    this.isLoading = false,
    this.error,
  });
}

class MonthlyPackageOperationNotifier extends StateNotifier<MonthlyPackageOperationState> {
  final MonthlyPackageService _service;

  MonthlyPackageOperationNotifier(this._service)
      : super(const MonthlyPackageOperationState());

  Future<bool> ensurePackageForMonth({
    required PatientModel patient,
    required String monthKey,
    required String renewalSource,
    UserModel? actor,
    double? overrideAmount,
    int? overrideSessions,
  }) async {
    state = const MonthlyPackageOperationState(isLoading: true);
    try {
      await _service.ensurePackageForMonth(
        patient: patient,
        monthKey: monthKey,
        renewalSource: renewalSource,
        actor: actor,
        overrideAmount: overrideAmount,
        overrideSessions: overrideSessions,
      );
      state = const MonthlyPackageOperationState();
      return true;
    } catch (e) {
      state = MonthlyPackageOperationState(error: e.toString());
      return false;
    }
  }

  Future<bool> updatePackageTerms({
    required MonthlyPackageModel pkg,
    required double packageAmount,
    required int sessionsIncluded,
    required UserModel adminUser,
  }) async {
    state = const MonthlyPackageOperationState(isLoading: true);
    try {
      await _service.updatePackageTerms(
        pkg: pkg,
        packageAmount: packageAmount,
        sessionsIncluded: sessionsIncluded,
        adminUser: adminUser,
      );
      state = const MonthlyPackageOperationState();
      return true;
    } catch (e) {
      state = MonthlyPackageOperationState(error: e.toString());
      return false;
    }
  }

  Future<bool> applyDiscount({
    required MonthlyPackageModel pkg,
    required double discountAmount,
    required String reason,
    required UserModel adminUser,
  }) async {
    state = const MonthlyPackageOperationState(isLoading: true);
    try {
      await _service.applyDiscount(
        pkg: pkg,
        discountAmount: discountAmount,
        reason: reason,
        adminUser: adminUser,
      );
      state = const MonthlyPackageOperationState();
      return true;
    } catch (e) {
      state = MonthlyPackageOperationState(error: e.toString());
      return false;
    }
  }

  Future<bool> waiveRemaining({
    required MonthlyPackageModel pkg,
    required String reason,
    required UserModel adminUser,
  }) async {
    state = const MonthlyPackageOperationState(isLoading: true);
    try {
      await _service.waiveRemaining(
        pkg: pkg,
        reason: reason,
        adminUser: adminUser,
      );
      state = const MonthlyPackageOperationState();
      return true;
    } catch (e) {
      state = MonthlyPackageOperationState(error: e.toString());
      return false;
    }
  }

  Future<bool> addPayment({
    required MonthlyPackageModel pkg,
    required double amount,
    required DateTime paymentDate,
    required String method,
    String? note,
    required UserModel adminUser,
  }) async {
    state = const MonthlyPackageOperationState(isLoading: true);
    try {
      await _service.addPayment(
        pkg: pkg,
        amount: amount,
        paymentDate: paymentDate,
        method: method,
        note: note,
        adminUser: adminUser,
      );
      state = const MonthlyPackageOperationState();
      return true;
    } catch (e) {
      state = MonthlyPackageOperationState(error: e.toString());
      return false;
    }
  }

  Future<bool> voidPayment({
    required PackagePaymentModel payment,
    required MonthlyPackageModel pkg,
    required String reason,
    required UserModel adminUser,
  }) async {
    state = const MonthlyPackageOperationState(isLoading: true);
    try {
      await _service.voidPayment(
        payment: payment,
        pkg: pkg,
        reason: reason,
        adminUser: adminUser,
      );
      state = const MonthlyPackageOperationState();
      return true;
    } catch (e) {
      state = MonthlyPackageOperationState(error: e.toString());
      return false;
    }
  }

  Future<bool> updatePackageSalaryBasis({
    required String basis,
    required UserModel adminUser,
  }) async {
    state = const MonthlyPackageOperationState(isLoading: true);
    try {
      await _service.updatePackageSalaryBasis(
        basis: basis,
        adminUser: adminUser,
      );
      state = const MonthlyPackageOperationState();
      return true;
    } catch (e) {
      state = MonthlyPackageOperationState(error: e.toString());
      return false;
    }
  }
}

final monthlyPackageOperationProvider = StateNotifierProvider<
    MonthlyPackageOperationNotifier, MonthlyPackageOperationState>((ref) {
  final service = ref.watch(monthlyPackageServiceProvider);
  return MonthlyPackageOperationNotifier(service);
});
