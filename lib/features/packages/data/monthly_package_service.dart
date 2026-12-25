import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../core/services/activity_log_service.dart';
import '../../../core/services/firebase_service.dart';
import '../../../models/activity_log_model.dart';
import '../../../models/clinic_settings_model.dart';
import '../../../models/monthly_package_model.dart';
import '../../../models/package_payment_model.dart';
import '../../../models/patient_model.dart';
import '../../../models/user_model.dart';
import '../domain/package_calculator.dart';

abstract class MonthlyPackageService {
  Stream<List<MonthlyPackageModel>> streamPackagesForPatient(String patientId);
  Stream<List<PackagePaymentModel>> streamPaymentsForPatient(String patientId);
  Stream<List<MonthlyPackageModel>> streamAllPackages();
  Stream<List<PackagePaymentModel>> streamAllPayments();
  Stream<ClinicSettingsModel> streamSalarySettings();
  Future<void> updatePackageSalaryBasis({
    required String basis,
    required UserModel adminUser,
  });

  Future<MonthlyPackageModel> ensurePackageForMonth({
    required PatientModel patient,
    required String monthKey,
    required String renewalSource,
    UserModel? actor,
    double? overrideAmount,
    int? overrideSessions,
  });

  Future<void> updatePackageTerms({
    required MonthlyPackageModel pkg,
    required double packageAmount,
    required int sessionsIncluded,
    required UserModel adminUser,
  });

  Future<void> applyDiscount({
    required MonthlyPackageModel pkg,
    required double discountAmount,
    required String reason,
    required UserModel adminUser,
  });

  Future<void> waiveRemaining({
    required MonthlyPackageModel pkg,
    required String reason,
    required UserModel adminUser,
  });

  Future<PackagePaymentModel> addPayment({
    required MonthlyPackageModel pkg,
    required double amount,
    required DateTime paymentDate,
    required String method,
    String? note,
    required UserModel adminUser,
  });

  Future<void> voidPayment({
    required PackagePaymentModel payment,
    required MonthlyPackageModel pkg,
    required String reason,
    required UserModel adminUser,
  });
}

class RealMonthlyPackageServiceImpl implements MonthlyPackageService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final ActivityLogService _logService;
  final _uuid = const Uuid();

  RealMonthlyPackageServiceImpl(this._logService);

  String _newLogId() => _firestore.collection('activity_logs').doc().id;

  @override
  Stream<List<MonthlyPackageModel>> streamPackagesForPatient(String patientId) {
    return _firestore
        .collection('monthly_packages')
        .where('patientId', isEqualTo: patientId)
        .snapshots()
        .map((snapshot) {
      final list = snapshot.docs
          .map((doc) => MonthlyPackageModel.fromMap(doc.data(), docId: doc.id))
          .toList();
      list.sort((a, b) => b.monthKey.compareTo(a.monthKey));
      return list;
    });
  }

  @override
  Stream<List<PackagePaymentModel>> streamPaymentsForPatient(String patientId) {
    return _firestore
        .collection('package_payments')
        .where('patientId', isEqualTo: patientId)
        .snapshots()
        .map((snapshot) {
      final list = snapshot.docs
          .map((doc) => PackagePaymentModel.fromMap(doc.data(), docId: doc.id))
          .toList();
      list.sort((a, b) => b.paymentDate.compareTo(a.paymentDate));
      return list;
    });
  }

  @override
  Stream<List<MonthlyPackageModel>> streamAllPackages() {
    return _firestore.collection('monthly_packages').snapshots().map((snapshot) {
      final list = snapshot.docs
          .map((doc) => MonthlyPackageModel.fromMap(doc.data(), docId: doc.id))
          .toList();
      list.sort((a, b) => b.monthKey.compareTo(a.monthKey));
      return list;
    });
  }

  @override
  Stream<List<PackagePaymentModel>> streamAllPayments() {
    return _firestore.collection('package_payments').snapshots().map((snapshot) {
      final list = snapshot.docs
          .map((doc) => PackagePaymentModel.fromMap(doc.data(), docId: doc.id))
          .toList();
      list.sort((a, b) => b.paymentDate.compareTo(a.paymentDate));
      return list;
    });
  }

  @override
  Stream<ClinicSettingsModel> streamSalarySettings() {
    return _firestore
        .collection('clinic_settings')
        .doc(ClinicSettingsModel.salaryDocId)
        .snapshots()
        .map((doc) => ClinicSettingsModel.fromMap(doc.data()));
  }

  @override
  Future<void> updatePackageSalaryBasis({
    required String basis,
    required UserModel adminUser,
  }) async {
    if (adminUser.role != 'Admin') {
      throw StateError('Only Admin can change salary settings.');
    }
    final normalized = basis == ClinicSettingsModel.basisFullPaid
        ? ClinicSettingsModel.basisFullPaid
        : ClinicSettingsModel.basisInstalment;
    final now = DateTime.now();
    await _firestore
        .collection('clinic_settings')
        .doc(ClinicSettingsModel.salaryDocId)
        .set(
          ClinicSettingsModel(
            packageSalaryBasis: normalized,
            updatedAt: now,
            updatedBy: adminUser.userId,
          ).toMap(),
          SetOptions(merge: true),
        );
    await _logService.logActivity(ActivityLogModel(
      logId: _newLogId(),
      action: 'Salary Basis Updated',
      userId: adminUser.userId,
      performedByName: adminUser.fullName,
      role: adminUser.role,
      timestamp: now,
      details: 'Updated package salary basis to $normalized',
    ));
  }

  Future<List<MonthlyPackageModel>> _fetchPackagesForPatient(String patientId) async {
    final snap = await _firestore
        .collection('monthly_packages')
        .where('patientId', isEqualTo: patientId)
        .get();
    return snap.docs
        .map((doc) => MonthlyPackageModel.fromMap(doc.data(), docId: doc.id))
        .toList();
  }

  Future<List<PackagePaymentModel>> _fetchPaymentsForPatient(String patientId) async {
    final snap = await _firestore
        .collection('package_payments')
        .where('patientId', isEqualTo: patientId)
        .get();
    return snap.docs
        .map((doc) => PackagePaymentModel.fromMap(doc.data(), docId: doc.id))
        .toList();
  }

  @override
  Future<MonthlyPackageModel> ensurePackageForMonth({
    required PatientModel patient,
    required String monthKey,
    required String renewalSource,
    UserModel? actor,
    double? overrideAmount,
    int? overrideSessions,
  }) async {
    if (actor != null && actor.role != 'Admin') {
      throw StateError('Only Admin can create a monthly package.');
    }
    final packageId = MonthlyPackageModel.buildPackageId(patient.patientId, monthKey);
    final pkgRef = _firestore.collection('monthly_packages').doc(packageId);

    // Pre-fetch existing packages & payments to calculate carry-forward advance cleanly.
    final existingPackages = await _fetchPackagesForPatient(patient.patientId);
    final existingPayments = await _fetchPaymentsForPatient(patient.patientId);
    final availableAdvance = PackageCalculator.computeUnallocatedAdvance(
      packages: existingPackages,
      payments: existingPayments,
    );

    bool createdNew = false;
    double carriedForward = 0.0;

    final result = await _firestore.runTransaction<MonthlyPackageModel>((tx) async {
      final existingDoc = await tx.get(pkgRef);
      if (existingDoc.exists && existingDoc.data() != null) {
        return MonthlyPackageModel.fromMap(existingDoc.data()!, docId: existingDoc.id);
      }

      createdNew = true;
      final now = DateTime.now();
      final amount = overrideAmount ?? patient.monthlyPackageAmount ?? 0.0;
      final sessions = overrideSessions ?? patient.monthlySessionsIncluded;

      var newPkg = MonthlyPackageModel(
        packageId: packageId,
        patientId: patient.patientId,
        monthKey: monthKey,
        packageAmount: amount,
        sessionsIncluded: sessions,
        renewalSource: renewalSource,
        createdAt: now,
        updatedAt: now,
        createdBy: actor?.userId,
      );

      final cfAmount = PackageCalculator.computeCarryForwardAmount(
        availableAdvance: availableAdvance,
        newPackageEffectiveAmount: newPkg.effectiveAmount,
      );

      if (cfAmount > 0) {
        carriedForward = cfAmount;
        final cfPaymentId = 'CF_$packageId';
        final cfPaymentRef = _firestore.collection('package_payments').doc(cfPaymentId);
        final cfPayment = PackagePaymentModel(
          paymentId: cfPaymentId,
          packageId: packageId,
          patientId: patient.patientId,
          amount: cfAmount,
          paymentDate: now,
          method: 'Other',
          note: 'Advance carried forward from previous month',
          isAdvanceCarryForward: true,
          isVoided: false,
          recordedBy: actor?.userId,
          createdAt: now,
        );
        tx.set(cfPaymentRef, cfPayment.toMap());

        final summary = PackageCalculator.summarizePackage(
          package: newPkg,
          payments: [cfPayment],
        );
        newPkg = newPkg.copyWith(status: summary.status);
      }

      tx.set(pkgRef, newPkg.toMap());
      return newPkg;
    });

    if (createdNew && actor != null) {
      await _logService.logActivity(ActivityLogModel(
        logId: _newLogId(),
        action: 'Package Created',
        userId: actor.userId,
        performedByName: actor.fullName,
        role: actor.role,
        timestamp: DateTime.now(),
        details:
            'Created monthly package $packageId (month: $monthKey, amount: Rs. ${result.packageAmount.toStringAsFixed(0)}, sessions: ${result.sessionsIncluded}, source: $renewalSource'
            '${carriedForward > 0 ? ', advance carried: Rs. ${carriedForward.toStringAsFixed(0)}' : ''})',
      ));
    }

    return result;
  }

  @override
  Future<void> updatePackageTerms({
    required MonthlyPackageModel pkg,
    required double packageAmount,
    required int sessionsIncluded,
    required UserModel adminUser,
  }) async {
    final payments = await _fetchPaymentsForPatient(pkg.patientId);
    final updatedDraft = pkg.copyWith(
      packageAmount: packageAmount,
      sessionsIncluded: sessionsIncluded,
      updatedAt: DateTime.now(),
    );
    final summary = PackageCalculator.summarizePackage(
      package: updatedDraft,
      payments: payments,
    );
    final updated = updatedDraft.copyWith(status: summary.status);

    await _firestore.collection('monthly_packages').doc(pkg.packageId).update(updated.toMap());
    await _logService.logActivity(ActivityLogModel(
      logId: _newLogId(),
      action: 'Package Terms Updated',
      userId: adminUser.userId,
      performedByName: adminUser.fullName,
      role: adminUser.role,
      timestamp: DateTime.now(),
      details:
          'Updated package ${pkg.packageId}: amount Rs. ${pkg.packageAmount.toStringAsFixed(0)} -> Rs. ${packageAmount.toStringAsFixed(0)}, sessions ${pkg.sessionsIncluded} -> $sessionsIncluded',
    ));
  }

  @override
  Future<void> applyDiscount({
    required MonthlyPackageModel pkg,
    required double discountAmount,
    required String reason,
    required UserModel adminUser,
  }) async {
    final payments = await _fetchPaymentsForPatient(pkg.patientId);
    final updatedDraft = pkg.copyWith(
      discountAmount: discountAmount,
      discountReason: reason.trim(),
      updatedAt: DateTime.now(),
    );
    final summary = PackageCalculator.summarizePackage(
      package: updatedDraft,
      payments: payments,
    );
    final updated = updatedDraft.copyWith(status: summary.status);

    await _firestore.collection('monthly_packages').doc(pkg.packageId).update(updated.toMap());
    await _logService.logActivity(ActivityLogModel(
      logId: _newLogId(),
      action: 'Package Discount Applied',
      userId: adminUser.userId,
      performedByName: adminUser.fullName,
      role: adminUser.role,
      timestamp: DateTime.now(),
      details:
          'Applied discount Rs. ${discountAmount.toStringAsFixed(0)} on package ${pkg.packageId}. Reason: ${reason.trim()}',
    ));
  }

  @override
  Future<void> waiveRemaining({
    required MonthlyPackageModel pkg,
    required String reason,
    required UserModel adminUser,
  }) async {
    final payments = await _fetchPaymentsForPatient(pkg.patientId);
    final currentSummary = PackageCalculator.summarizePackage(
      package: pkg,
      payments: payments,
    );
    final toWaive = currentSummary.remaining;
    if (toWaive <= 0) return;

    final updatedDraft = pkg.copyWith(
      waivedAmount: pkg.waivedAmount + toWaive,
      waiveReason: reason.trim(),
      updatedAt: DateTime.now(),
    );
    final newSummary = PackageCalculator.summarizePackage(
      package: updatedDraft,
      payments: payments,
    );
    final updated = updatedDraft.copyWith(status: newSummary.status);

    await _firestore.collection('monthly_packages').doc(pkg.packageId).update(updated.toMap());
    await _logService.logActivity(ActivityLogModel(
      logId: _newLogId(),
      action: 'Package Remaining Waived',
      userId: adminUser.userId,
      performedByName: adminUser.fullName,
      role: adminUser.role,
      timestamp: DateTime.now(),
      details:
          'Waived Rs. ${toWaive.toStringAsFixed(0)} on package ${pkg.packageId} (status: ${newSummary.status}). Reason: ${reason.trim()}',
    ));
  }

  @override
  Future<PackagePaymentModel> addPayment({
    required MonthlyPackageModel pkg,
    required double amount,
    required DateTime paymentDate,
    required String method,
    String? note,
    required UserModel adminUser,
  }) async {
    final now = DateTime.now();
    final paymentId = 'PKP-${_uuid.v4().substring(0, 8).toUpperCase()}';
    final payment = PackagePaymentModel(
      paymentId: paymentId,
      packageId: pkg.packageId,
      patientId: pkg.patientId,
      amount: amount,
      paymentDate: paymentDate,
      method: method,
      note: (note != null && note.trim().isNotEmpty) ? note.trim() : null,
      isAdvanceCarryForward: false,
      isVoided: false,
      recordedBy: adminUser.userId,
      createdAt: now,
    );

    await _firestore.collection('package_payments').doc(paymentId).set(payment.toMap());

    // Recompute and update package derived status snapshot.
    final payments = await _fetchPaymentsForPatient(pkg.patientId);
    final summary = PackageCalculator.summarizePackage(package: pkg, payments: payments);
    await _firestore.collection('monthly_packages').doc(pkg.packageId).update({
      'status': summary.status,
      'updatedAt': now,
    });

    await _logService.logActivity(ActivityLogModel(
      logId: _newLogId(),
      action: 'Package Payment Recorded',
      userId: adminUser.userId,
      performedByName: adminUser.fullName,
      role: adminUser.role,
      timestamp: now,
      details:
          'Recorded payment $paymentId of Rs. ${amount.toStringAsFixed(0)} ($method) for package ${pkg.packageId}. Remaining: Rs. ${summary.remaining.toStringAsFixed(0)}'
          '${summary.overpayment > 0 ? ', advance: Rs. ${summary.overpayment.toStringAsFixed(0)}' : ''}',
    ));

    return payment;
  }

  @override
  Future<void> voidPayment({
    required PackagePaymentModel payment,
    required MonthlyPackageModel pkg,
    required String reason,
    required UserModel adminUser,
  }) async {
    final now = DateTime.now();
    await _firestore.collection('package_payments').doc(payment.paymentId).update({
      'isVoided': true,
      'voidReason': reason.trim(),
    });

    final payments = await _fetchPaymentsForPatient(pkg.patientId);
    final summary = PackageCalculator.summarizePackage(package: pkg, payments: payments);
    await _firestore.collection('monthly_packages').doc(pkg.packageId).update({
      'status': summary.status,
      'updatedAt': now,
    });

    await _logService.logActivity(ActivityLogModel(
      logId: _newLogId(),
      action: 'Package Payment Voided',
      userId: adminUser.userId,
      performedByName: adminUser.fullName,
      role: adminUser.role,
      timestamp: now,
      details:
          'Voided payment ${payment.paymentId} of Rs. ${payment.amount.toStringAsFixed(0)} on package ${pkg.packageId}. Reason: ${reason.trim()}',
    ));
  }
}

class MockMonthlyPackageServiceImpl implements MonthlyPackageService {
  final ActivityLogService _logService;
  final List<MonthlyPackageModel> _packages = [];
  final List<PackagePaymentModel> _payments = [];
  ClinicSettingsModel _salarySettings = const ClinicSettingsModel();
  final _packagesController = StreamController<List<MonthlyPackageModel>>.broadcast();
  final _paymentsController = StreamController<List<PackagePaymentModel>>.broadcast();
  final _settingsController = StreamController<ClinicSettingsModel>.broadcast();
  final _uuid = const Uuid();

  MockMonthlyPackageServiceImpl(this._logService);

  void _emit() {
    _packagesController.add(List.unmodifiable(_packages));
    _paymentsController.add(List.unmodifiable(_payments));
    _settingsController.add(_salarySettings);
  }

  String _newLogId() => 'MOCK-LOG-${_uuid.v4().substring(0, 8).toUpperCase()}';

  @override
  Stream<List<MonthlyPackageModel>> streamPackagesForPatient(String patientId) {
    Future.microtask(_emit);
    return _packagesController.stream.map((all) {
      final list = all.where((p) => p.patientId == patientId).toList();
      list.sort((a, b) => b.monthKey.compareTo(a.monthKey));
      return list;
    });
  }

  @override
  Stream<List<PackagePaymentModel>> streamPaymentsForPatient(String patientId) {
    Future.microtask(_emit);
    return _paymentsController.stream.map((all) {
      final list = all.where((p) => p.patientId == patientId).toList();
      list.sort((a, b) => b.paymentDate.compareTo(a.paymentDate));
      return list;
    });
  }

  @override
  Stream<List<MonthlyPackageModel>> streamAllPackages() {
    Future.microtask(_emit);
    return _packagesController.stream;
  }

  @override
  Stream<List<PackagePaymentModel>> streamAllPayments() {
    Future.microtask(_emit);
    return _paymentsController.stream;
  }

  @override
  Stream<ClinicSettingsModel> streamSalarySettings() {
    Future.microtask(_emit);
    return _settingsController.stream;
  }

  @override
  Future<void> updatePackageSalaryBasis({
    required String basis,
    required UserModel adminUser,
  }) async {
    if (adminUser.role != 'Admin') {
      throw StateError('Only Admin can change salary settings.');
    }
    final normalized = basis == ClinicSettingsModel.basisFullPaid
        ? ClinicSettingsModel.basisFullPaid
        : ClinicSettingsModel.basisInstalment;
    _salarySettings = ClinicSettingsModel(
      packageSalaryBasis: normalized,
      updatedAt: DateTime.now(),
      updatedBy: adminUser.userId,
    );
    _emit();
    await _logService.logActivity(ActivityLogModel(
      logId: _newLogId(),
      action: 'Salary Basis Updated',
      userId: adminUser.userId,
      performedByName: adminUser.fullName,
      role: adminUser.role,
      timestamp: DateTime.now(),
      details: 'Updated package salary basis to $normalized',
    ));
  }

  @override
  Future<MonthlyPackageModel> ensurePackageForMonth({
    required PatientModel patient,
    required String monthKey,
    required String renewalSource,
    UserModel? actor,
    double? overrideAmount,
    int? overrideSessions,
  }) async {
    if (actor != null && actor.role != 'Admin') {
      throw StateError('Only Admin can create a monthly package.');
    }
    final packageId = MonthlyPackageModel.buildPackageId(patient.patientId, monthKey);
    final idx = _packages.indexWhere((p) => p.packageId == packageId);
    if (idx != -1) {
      return _packages[idx];
    }

    final existingPackages = _packages.where((p) => p.patientId == patient.patientId).toList();
    final existingPayments = _payments.where((p) => p.patientId == patient.patientId).toList();
    final availableAdvance = PackageCalculator.computeUnallocatedAdvance(
      packages: existingPackages,
      payments: existingPayments,
    );

    final now = DateTime.now();
    var newPkg = MonthlyPackageModel(
      packageId: packageId,
      patientId: patient.patientId,
      monthKey: monthKey,
      packageAmount: overrideAmount ?? patient.monthlyPackageAmount ?? 0.0,
      sessionsIncluded: overrideSessions ?? patient.monthlySessionsIncluded,
      renewalSource: renewalSource,
      createdAt: now,
      updatedAt: now,
      createdBy: actor?.userId,
    );

    final cfAmount = PackageCalculator.computeCarryForwardAmount(
      availableAdvance: availableAdvance,
      newPackageEffectiveAmount: newPkg.effectiveAmount,
    );

    if (cfAmount > 0) {
      final cfPayment = PackagePaymentModel(
        paymentId: 'CF_$packageId',
        packageId: packageId,
        patientId: patient.patientId,
        amount: cfAmount,
        paymentDate: now,
        method: 'Other',
        note: 'Advance carried forward from previous month',
        isAdvanceCarryForward: true,
        isVoided: false,
        recordedBy: actor?.userId,
        createdAt: now,
      );
      _payments.add(cfPayment);
      final summary = PackageCalculator.summarizePackage(
        package: newPkg,
        payments: _payments.where((p) => p.patientId == patient.patientId).toList(),
      );
      newPkg = newPkg.copyWith(status: summary.status);
    }

    _packages.add(newPkg);
    _emit();

    if (actor != null) {
      await _logService.logActivity(ActivityLogModel(
        logId: _newLogId(),
        action: 'Package Created',
        userId: actor.userId,
        performedByName: actor.fullName,
        role: actor.role,
        timestamp: now,
        details: 'Created monthly package $packageId (month: $monthKey, amount: Rs. ${newPkg.packageAmount.toStringAsFixed(0)}, sessions: ${newPkg.sessionsIncluded})',
      ));
    }
    return newPkg;
  }

  @override
  Future<void> updatePackageTerms({
    required MonthlyPackageModel pkg,
    required double packageAmount,
    required int sessionsIncluded,
    required UserModel adminUser,
  }) async {
    final idx = _packages.indexWhere((p) => p.packageId == pkg.packageId);
    if (idx == -1) return;
    final updatedDraft = _packages[idx].copyWith(
      packageAmount: packageAmount,
      sessionsIncluded: sessionsIncluded,
      updatedAt: DateTime.now(),
    );
    final summary = PackageCalculator.summarizePackage(
      package: updatedDraft,
      payments: _payments.where((p) => p.patientId == pkg.patientId).toList(),
    );
    _packages[idx] = updatedDraft.copyWith(status: summary.status);
    _emit();

    await _logService.logActivity(ActivityLogModel(
      logId: _newLogId(),
      action: 'Package Terms Updated',
      userId: adminUser.userId,
      performedByName: adminUser.fullName,
      role: adminUser.role,
      timestamp: DateTime.now(),
      details: 'Updated package ${pkg.packageId}: amount Rs. ${packageAmount.toStringAsFixed(0)}, sessions $sessionsIncluded',
    ));
  }

  @override
  Future<void> applyDiscount({
    required MonthlyPackageModel pkg,
    required double discountAmount,
    required String reason,
    required UserModel adminUser,
  }) async {
    final idx = _packages.indexWhere((p) => p.packageId == pkg.packageId);
    if (idx == -1) return;
    final updatedDraft = _packages[idx].copyWith(
      discountAmount: discountAmount,
      discountReason: reason.trim(),
      updatedAt: DateTime.now(),
    );
    final summary = PackageCalculator.summarizePackage(
      package: updatedDraft,
      payments: _payments.where((p) => p.patientId == pkg.patientId).toList(),
    );
    _packages[idx] = updatedDraft.copyWith(status: summary.status);
    _emit();

    await _logService.logActivity(ActivityLogModel(
      logId: _newLogId(),
      action: 'Package Discount Applied',
      userId: adminUser.userId,
      performedByName: adminUser.fullName,
      role: adminUser.role,
      timestamp: DateTime.now(),
      details: 'Applied discount Rs. ${discountAmount.toStringAsFixed(0)} on package ${pkg.packageId}. Reason: ${reason.trim()}',
    ));
  }

  @override
  Future<void> waiveRemaining({
    required MonthlyPackageModel pkg,
    required String reason,
    required UserModel adminUser,
  }) async {
    final idx = _packages.indexWhere((p) => p.packageId == pkg.packageId);
    if (idx == -1) return;
    final currentPayments = _payments.where((p) => p.patientId == pkg.patientId).toList();
    final currentSummary = PackageCalculator.summarizePackage(
      package: _packages[idx],
      payments: currentPayments,
    );
    if (currentSummary.remaining <= 0) return;

    final updatedDraft = _packages[idx].copyWith(
      waivedAmount: _packages[idx].waivedAmount + currentSummary.remaining,
      waiveReason: reason.trim(),
      updatedAt: DateTime.now(),
    );
    final newSummary = PackageCalculator.summarizePackage(
      package: updatedDraft,
      payments: currentPayments,
    );
    _packages[idx] = updatedDraft.copyWith(status: newSummary.status);
    _emit();

    await _logService.logActivity(ActivityLogModel(
      logId: _newLogId(),
      action: 'Package Remaining Waived',
      userId: adminUser.userId,
      performedByName: adminUser.fullName,
      role: adminUser.role,
      timestamp: DateTime.now(),
      details: 'Waived Rs. ${currentSummary.remaining.toStringAsFixed(0)} on package ${pkg.packageId}. Reason: ${reason.trim()}',
    ));
  }

  @override
  Future<PackagePaymentModel> addPayment({
    required MonthlyPackageModel pkg,
    required double amount,
    required DateTime paymentDate,
    required String method,
    String? note,
    required UserModel adminUser,
  }) async {
    final now = DateTime.now();
    final payment = PackagePaymentModel(
      paymentId: 'PKP-${_uuid.v4().substring(0, 8).toUpperCase()}',
      packageId: pkg.packageId,
      patientId: pkg.patientId,
      amount: amount,
      paymentDate: paymentDate,
      method: method,
      note: (note != null && note.trim().isNotEmpty) ? note.trim() : null,
      isAdvanceCarryForward: false,
      isVoided: false,
      recordedBy: adminUser.userId,
      createdAt: now,
    );
    _payments.add(payment);

    final idx = _packages.indexWhere((p) => p.packageId == pkg.packageId);
    if (idx != -1) {
      final summary = PackageCalculator.summarizePackage(
        package: _packages[idx],
        payments: _payments.where((p) => p.patientId == pkg.patientId).toList(),
      );
      _packages[idx] = _packages[idx].copyWith(status: summary.status, updatedAt: now);
    }
    _emit();

    await _logService.logActivity(ActivityLogModel(
      logId: _newLogId(),
      action: 'Package Payment Recorded',
      userId: adminUser.userId,
      performedByName: adminUser.fullName,
      role: adminUser.role,
      timestamp: now,
      details: 'Recorded payment ${payment.paymentId} of Rs. ${amount.toStringAsFixed(0)} ($method) for package ${pkg.packageId}',
    ));
    return payment;
  }

  @override
  Future<void> voidPayment({
    required PackagePaymentModel payment,
    required MonthlyPackageModel pkg,
    required String reason,
    required UserModel adminUser,
  }) async {
    final pIdx = _payments.indexWhere((p) => p.paymentId == payment.paymentId);
    if (pIdx != -1) {
      _payments[pIdx] = _payments[pIdx].copyWith(
        isVoided: true,
        voidReason: reason.trim(),
      );
    }

    final pkgIdx = _packages.indexWhere((p) => p.packageId == pkg.packageId);
    if (pkgIdx != -1) {
      final summary = PackageCalculator.summarizePackage(
        package: _packages[pkgIdx],
        payments: _payments.where((p) => p.patientId == pkg.patientId).toList(),
      );
      _packages[pkgIdx] = _packages[pkgIdx].copyWith(status: summary.status, updatedAt: DateTime.now());
    }
    _emit();

    await _logService.logActivity(ActivityLogModel(
      logId: _newLogId(),
      action: 'Package Payment Voided',
      userId: adminUser.userId,
      performedByName: adminUser.fullName,
      role: adminUser.role,
      timestamp: DateTime.now(),
      details: 'Voided payment ${payment.paymentId} on package ${pkg.packageId}. Reason: ${reason.trim()}',
    ));
  }
}

final monthlyPackageServiceProvider = Provider<MonthlyPackageService>((ref) {
  final logService = ref.watch(activityLogServiceProvider);
  if (FirebaseService.isFirebaseAvailable) {
    return RealMonthlyPackageServiceImpl(logService);
  }
  return MockMonthlyPackageServiceImpl(logService);
});
