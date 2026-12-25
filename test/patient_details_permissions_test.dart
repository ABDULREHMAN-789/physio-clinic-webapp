import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:physio_therapy_clinic/features/auth/data/auth_repository.dart';
import 'package:physio_therapy_clinic/features/billing/providers/massage_chair_provider.dart';
import 'package:physio_therapy_clinic/features/packages/data/monthly_package_service.dart';
import 'package:physio_therapy_clinic/features/patients/providers/patients_provider.dart';
import 'package:physio_therapy_clinic/features/patients/screens/patient_details_screen.dart';
import 'package:physio_therapy_clinic/features/sessions/providers/sessions_provider.dart';
import 'package:physio_therapy_clinic/features/staff/providers/staff_provider.dart';
import 'package:physio_therapy_clinic/models/clinic_settings_model.dart';
import 'package:physio_therapy_clinic/models/massage_chair_bill_model.dart';
import 'package:physio_therapy_clinic/models/monthly_package_model.dart';
import 'package:physio_therapy_clinic/models/package_payment_model.dart';
import 'package:physio_therapy_clinic/models/patient_model.dart';
import 'package:physio_therapy_clinic/models/session_model.dart';
import 'package:physio_therapy_clinic/models/user_model.dart';

class _FakeAuthRepository implements AuthRepository {
  final AuthUser _user;
  _FakeAuthRepository(this._user);

  @override
  Stream<AuthUser?> authStateChanges() => Stream.value(_user);

  @override
  AuthUser? getCurrentUser() => _user;

  @override
  Future<bool> signIn(String email, String password) async => true;

  @override
  Future<void> signOut() async {}
}

class _SpyMonthlyPackageService implements MonthlyPackageService {
  int ensureCalls = 0;
  final List<MonthlyPackageModel> packages;
  final List<PackagePaymentModel> payments;

  _SpyMonthlyPackageService({
    this.packages = const [],
    this.payments = const [],
  });

  @override
  Stream<List<MonthlyPackageModel>> streamPackagesForPatient(String patientId) =>
      Stream.value(packages);

  @override
  Stream<List<PackagePaymentModel>> streamPaymentsForPatient(String patientId) =>
      Stream.value(payments);

  @override
  Stream<List<MonthlyPackageModel>> streamAllPackages() => Stream.value(packages);

  @override
  Stream<List<PackagePaymentModel>> streamAllPayments() => Stream.value(payments);

  @override
  Stream<ClinicSettingsModel> streamSalarySettings() =>
      Stream.value(const ClinicSettingsModel());

  @override
  Future<void> updatePackageSalaryBasis({
    required String basis,
    required UserModel adminUser,
  }) =>
      throw UnimplementedError();

  @override
  Future<MonthlyPackageModel> ensurePackageForMonth({
    required PatientModel patient,
    required String monthKey,
    required String renewalSource,
    UserModel? actor,
    double? overrideAmount,
    int? overrideSessions,
  }) async {
    ensureCalls++;
    return MonthlyPackageModel(
      packageId: MonthlyPackageModel.buildPackageId(patient.patientId, monthKey),
      patientId: patient.patientId,
      monthKey: monthKey,
      packageAmount: patient.monthlyPackageAmount ?? 0.0,
      sessionsIncluded: patient.monthlySessionsIncluded,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }

  @override
  Future<PackagePaymentModel> addPayment({
    required MonthlyPackageModel pkg,
    required double amount,
    required DateTime paymentDate,
    required String method,
    String? note,
    required UserModel adminUser,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> applyDiscount({
    required MonthlyPackageModel pkg,
    required double discountAmount,
    required String reason,
    required UserModel adminUser,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> updatePackageTerms({
    required MonthlyPackageModel pkg,
    required double packageAmount,
    required int sessionsIncluded,
    required UserModel adminUser,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> voidPayment({
    required PackagePaymentModel payment,
    required MonthlyPackageModel pkg,
    required String reason,
    required UserModel adminUser,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> waiveRemaining({
    required MonthlyPackageModel pkg,
    required String reason,
    required UserModel adminUser,
  }) =>
      throw UnimplementedError();
}

void main() {
  final currentMonthKey = MonthlyPackageModel.buildMonthKey(DateTime.now());

  final therapistUser = UserModel(
    userId: 'therapist-1',
    fullName: 'Dr. Therapist',
    email: 'therapist@physioclinic.com',
    phone: '03000000001',
    role: 'Therapist',
    status: 'Active',
    createdAt: DateTime(2026, 1, 1),
  );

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
    patientId: 'PT-M1',
    fullName: 'Monthly Demo',
    phone: '03001112222',
    age: 40,
    gender: 'Male',
    address: 'Main St',
    medicalCondition: 'Back Pain',
    notes: '',
    registrationDate: DateTime(2026, 12, 1),
    assignedTherapistId: 'therapist-1',
    assignedTherapistName: 'Dr. Therapist',
    billingType: PatientModel.billingTypeMonthlyPackage,
    monthlyPackageAmount: 15000,
    monthlySessionsIncluded: 26,
    autoRenewPackage: true,
  );

  final dailyPatient = PatientModel(
    patientId: 'PT-D1',
    fullName: 'Daily Demo',
    phone: '03003334444',
    age: 32,
    gender: 'Female',
    address: 'Second St',
    medicalCondition: 'Neck Pain',
    notes: '',
    registrationDate: DateTime(2026, 12, 1),
    assignedTherapistId: 'therapist-1',
    assignedTherapistName: 'Dr. Therapist',
    billingType: PatientModel.billingTypeDaily,
  );

  final samplePkg = MonthlyPackageModel(
    packageId: 'PT-M1_$currentMonthKey',
    patientId: 'PT-M1',
    monthKey: currentMonthKey,
    packageAmount: 15000,
    sessionsIncluded: 26,
    status: MonthlyPackageModel.statusUnpaid,
    createdAt: DateTime(2026, 12, 1),
    updatedAt: DateTime(2026, 12, 1),
  );

  Widget buildTestApp({
    required AuthUser authUser,
    required PatientModel patient,
    required _SpyMonthlyPackageService spyService,
    required Stream<List<SessionModel>> sessionsStream,
  }) {
    return ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(_FakeAuthRepository(authUser)),
        patientsStreamProvider.overrideWith((ref) => Stream.value([patient])),
        patientSessionsStreamProvider(patient.patientId).overrideWith((ref) => sessionsStream),
        staffProvider.overrideWith((ref) => Stream.value([therapistUser])),
        massageChairBillsStreamProvider.overrideWith((ref) => Stream.value(<MassageChairBillModel>[])),
        monthlyPackageServiceProvider.overrideWithValue(spyService),
      ],
      child: MaterialApp(
        home: PatientDetailsScreen(patientId: patient.patientId),
      ),
    );
  }

  testWidgets('Therapist opening Monthly patient with session permission error still renders view-only package card and never writes', (tester) async {
    tester.view.physicalSize = const Size(2400, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final spy = _SpyMonthlyPackageService(packages: [samplePkg], payments: const []);

    await tester.pumpWidget(buildTestApp(
      authUser: AuthUser(
        uid: therapistUser.userId,
        email: therapistUser.email,
        role: 'Therapist',
        userModel: therapistUser,
      ),
      patient: monthlyPatient,
      spyService: spy,
      sessionsStream: Stream.error('[cloud_firestore/permission-denied] Missing or insufficient permissions'),
    ));
    await tester.pumpAndSettle();

    // Profile & Monthly Package card render
    expect(find.text('Monthly Demo'), findsOneWidget);
    expect(find.text('Monthly Package'), findsOneWidget);
    expect(find.text('View-only'), findsOneWidget);

    // Inline error shown (page is NOT blanked)
    expect(find.textContaining('Error loading session history'), findsOneWidget);

    // No financial action buttons for Therapist
    expect(find.text('Add Payment'), findsNothing);
    expect(find.text('Edit Terms'), findsNothing);
    expect(find.text('Discount'), findsNothing);
    expect(find.text('Waive'), findsNothing);
    expect(find.byTooltip('Void Payment'), findsNothing);

    // Therapist never attempts to create/ensure a package
    expect(spy.ensureCalls, equals(0));
  });

  testWidgets('Therapist opening Daily patient renders profile and inline session error when denied', (tester) async {
    tester.view.physicalSize = const Size(2400, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final spy = _SpyMonthlyPackageService();

    await tester.pumpWidget(buildTestApp(
      authUser: AuthUser(
        uid: therapistUser.userId,
        email: therapistUser.email,
        role: 'Therapist',
        userModel: therapistUser,
      ),
      patient: dailyPatient,
      spyService: spy,
      sessionsStream: Stream.error('[cloud_firestore/permission-denied]'),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Daily Demo'), findsOneWidget);
    expect(find.text('Monthly Package'), findsNothing);
    expect(find.textContaining('Error loading session history'), findsOneWidget);
    expect(spy.ensureCalls, equals(0));
  });

  testWidgets('Admin opening Monthly patient sees full package actions and ensures current month package', (tester) async {
    tester.view.physicalSize = const Size(2400, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final spy = _SpyMonthlyPackageService(packages: [samplePkg], payments: const []);

    await tester.pumpWidget(buildTestApp(
      authUser: AuthUser(
        uid: adminUser.userId,
        email: adminUser.email,
        role: 'Admin',
        userModel: adminUser,
      ),
      patient: monthlyPatient,
      spyService: spy,
      sessionsStream: Stream.value(<SessionModel>[]),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Monthly Demo'), findsOneWidget);
    expect(find.text('Monthly Package'), findsOneWidget);
    expect(find.text('View-only'), findsNothing);
    expect(find.text('Add Payment'), findsOneWidget);
    expect(find.text('Edit Terms'), findsOneWidget);
    expect(find.text('Discount'), findsOneWidget);
    expect(find.text('Waive'), findsOneWidget);
    // Current-month package already exists in stream, so no redundant write is triggered
    expect(spy.ensureCalls, equals(0));
  });

  testWidgets('Admin opening Monthly patient with no current-month package triggers ensure once', (tester) async {
    tester.view.physicalSize = const Size(2400, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final spy = _SpyMonthlyPackageService(packages: const [], payments: const []);

    await tester.pumpWidget(buildTestApp(
      authUser: AuthUser(
        uid: adminUser.userId,
        email: adminUser.email,
        role: 'Admin',
        userModel: adminUser,
      ),
      patient: monthlyPatient,
      spyService: spy,
      sessionsStream: Stream.value(<SessionModel>[]),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Monthly Demo'), findsOneWidget);
    expect(find.text('Monthly Package'), findsOneWidget);
    expect(spy.ensureCalls, equals(1));
  });
}
