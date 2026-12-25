import 'package:flutter_test/flutter_test.dart';
import 'package:physio_therapy_clinic/core/services/activity_log_service.dart';
import 'package:physio_therapy_clinic/features/packages/data/monthly_package_service.dart';
import 'package:physio_therapy_clinic/features/packages/domain/package_calculator.dart';
import 'package:physio_therapy_clinic/models/monthly_package_model.dart';
import 'package:physio_therapy_clinic/models/patient_model.dart';
import 'package:physio_therapy_clinic/models/session_model.dart';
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

  final therapistUser = UserModel(
    userId: 'therapist-1',
    fullName: 'Dr. Therapist',
    email: 'therapist@physioclinic.com',
    phone: '03000000001',
    role: 'Therapist',
    status: 'Active',
    createdAt: DateTime(2026, 1, 1),
  );

  final autoRenewPatient = PatientModel(
    patientId: 'PT-AUTO-1',
    fullName: 'Auto Renew Patient',
    phone: '03001112223',
    age: 40,
    gender: 'Male',
    address: 'Street 1',
    medicalCondition: 'Back Pain',
    notes: '',
    registrationDate: DateTime(2026, 12, 1),
    billingType: PatientModel.billingTypeMonthlyPackage,
    monthlyPackageAmount: 15000,
    monthlySessionsIncluded: 26,
    autoRenewPackage: true,
  );

  final manualRenewPatient = autoRenewPatient.copyWith(
    patientId: 'PT-MANUAL-1',
    autoRenewPackage: false,
  );

  group('Monthly Package Sessions & Renewal', () {
    test('monthly session saves charges 0 + packageId/monthKey; legacy session unaffected', () {
      final monthlySession = SessionModel(
        sessionId: 'SE-M1',
        patientId: 'PT-AUTO-1',
        sessionDate: DateTime(2026, 12, 10),
        treatmentNotes: 'Package rehab session',
        charges: 0.0,
        paymentStatus: 'Paid',
        nextRecommendation: 'Continue',
        therapistId: 'therapist-1',
        therapistName: 'Dr. Therapist',
        packageId: 'PT-AUTO-1_2026-12',
        monthKey: '2026-12',
      );

      final map = monthlySession.toMap();
      expect(map['charges'], equals(0.0));
      expect(map['packageId'], equals('PT-AUTO-1_2026-12'));
      expect(map['monthKey'], equals('2026-12'));

      final reloaded = SessionModel.fromMap(map);
      expect(reloaded.isMonthlyPackageSession, isTrue);
      expect(reloaded.charges, equals(0.0));
      expect(reloaded.packageId, equals('PT-AUTO-1_2026-12'));
      expect(reloaded.monthKey, equals('2026-12'));

      // Legacy session without packageId/monthKey reads cleanly as daily
      final legacy = SessionModel.fromMap({
        'sessionId': 'SE-OLD',
        'patientId': 'PT-D1',
        'sessionDate': '2026-11-01T10:00:00.000Z',
        'treatmentNotes': 'Legacy session',
        'charges': 2000.0,
        'paymentStatus': 'Unpaid',
        'nextRecommendation': '',
      });
      expect(legacy.isMonthlyPackageSession, isFalse);
      expect(legacy.packageId, isNull);
      expect(legacy.monthKey, isNull);
      expect(legacy.charges, equals(2000.0));
      expect(legacy.paymentStatus, equals('Unpaid'));
    });

    test('27th and 28th sessions allowed inside same package and counted as extra', () {
      final sessions = List.generate(
        26,
        (i) => SessionModel(
          sessionId: 'SE-$i',
          patientId: 'PT-AUTO-1',
          sessionDate: DateTime(2026, 12, (i % 28) + 1),
          treatmentNotes: 'Session ${i + 1}',
          charges: 0.0,
          paymentStatus: 'Paid',
          nextRecommendation: '',
          packageId: 'PT-AUTO-1_2026-12',
          monthKey: '2026-12',
        ),
      );

      final count26 = PackageCalculator.countSessionsForMonth(
        sessions: sessions,
        patientId: 'PT-AUTO-1',
        monthKey: '2026-12',
      );
      expect(count26, equals(26));
      expect(PackageCalculator.isNextSessionExtra(usedCount: count26, includedCount: 26), isTrue);

      sessions.addAll([
        SessionModel(
          sessionId: 'SE-27',
          patientId: 'PT-AUTO-1',
          sessionDate: DateTime(2026, 12, 29),
          treatmentNotes: 'Extra 27',
          charges: 0.0,
          paymentStatus: 'Paid',
          nextRecommendation: '',
          packageId: 'PT-AUTO-1_2026-12',
          monthKey: '2026-12',
        ),
        SessionModel(
          sessionId: 'SE-28',
          patientId: 'PT-AUTO-1',
          sessionDate: DateTime(2026, 12, 30),
          treatmentNotes: 'Extra 28',
          charges: 0.0,
          paymentStatus: 'Paid',
          nextRecommendation: '',
          packageId: 'PT-AUTO-1_2026-12',
          monthKey: '2026-12',
        ),
      ]);

      final count28 = PackageCalculator.countSessionsForMonth(
        sessions: sessions,
        patientId: 'PT-AUTO-1',
        monthKey: '2026-12',
      );
      expect(count28, equals(28));
      expect(sessions.every((s) => s.charges == 0.0), isTrue);
    });

    test('daily session remains unchanged (charges, status, no package link)', () {
      final dailySession = SessionModel(
        sessionId: 'SE-D1',
        patientId: 'PT-D1',
        sessionDate: DateTime(2026, 12, 10),
        treatmentNotes: 'Daily session',
        charges: 2500.0,
        paymentStatus: 'Unpaid',
        nextRecommendation: 'Follow up',
      );

      expect(dailySession.isMonthlyPackageSession, isFalse);
      expect(dailySession.charges, equals(2500.0));
      expect(dailySession.paymentStatus, equals('Unpaid'));
      expect(dailySession.packageId, isNull);
    });

    test('auto-renew creates next month package once; autoRenew=false requires manual create', () async {
      final service = MockMonthlyPackageServiceImpl(MockActivityLogServiceImpl());

      final decPkg = await service.ensurePackageForMonth(
        patient: autoRenewPatient,
        monthKey: '2026-12',
        renewalSource: MonthlyPackageModel.renewalFirst,
        actor: adminUser,
      );

      final sourceAuto = PackageCalculator.autoRenewalSourceForMonth(
        patient: autoRenewPatient,
        existingPackages: [decPkg],
        monthKey: '2027-01',
      );
      expect(sourceAuto, equals(MonthlyPackageModel.renewalAuto));

      final sourceManual = PackageCalculator.autoRenewalSourceForMonth(
        patient: manualRenewPatient,
        existingPackages: [decPkg],
        monthKey: '2027-01',
      );
      expect(sourceManual, isNull);

      // Calling ensurePackageForMonth twice yields only 1 Jan package
      final jan1 = await service.ensurePackageForMonth(
        patient: autoRenewPatient,
        monthKey: '2027-01',
        renewalSource: sourceAuto!,
        actor: adminUser,
      );
      final jan2 = await service.ensurePackageForMonth(
        patient: autoRenewPatient,
        monthKey: '2027-01',
        renewalSource: sourceAuto,
        actor: adminUser,
      );
      expect(jan1.packageId, equals(jan2.packageId));

      final allPkgs = await service.streamPackagesForPatient(autoRenewPatient.patientId).first;
      expect(allPkgs.where((p) => p.monthKey == '2027-01').length, equals(1));
    });

    test('manual renewal blocked for Therapist and allowed for Admin', () async {
      final service = MockMonthlyPackageServiceImpl(MockActivityLogServiceImpl());

      expect(
        () => service.ensurePackageForMonth(
          patient: manualRenewPatient,
          monthKey: '2027-01',
          renewalSource: MonthlyPackageModel.renewalManual,
          actor: therapistUser,
        ),
        throwsA(isA<StateError>()),
      );

      final created = await service.ensurePackageForMonth(
        patient: manualRenewPatient,
        monthKey: '2027-01',
        renewalSource: MonthlyPackageModel.renewalManual,
        actor: adminUser,
        overrideAmount: 18000,
        overrideSessions: 20,
      );
      expect(created.packageAmount, equals(18000));
      expect(created.sessionsIncluded, equals(20));
    });

    test('advance carry-forward applies automatically on renewal', () async {
      final service = MockMonthlyPackageServiceImpl(MockActivityLogServiceImpl());

      final decPkg = await service.ensurePackageForMonth(
        patient: autoRenewPatient,
        monthKey: '2026-12',
        renewalSource: MonthlyPackageModel.renewalFirst,
        actor: adminUser,
      );
      await service.addPayment(
        pkg: decPkg,
        amount: 19000, // 4,000 advance
        paymentDate: DateTime(2026, 12, 2),
        method: 'Cash',
        adminUser: adminUser,
      );

      final janPkg = await service.ensurePackageForMonth(
        patient: autoRenewPatient,
        monthKey: '2027-01',
        renewalSource: MonthlyPackageModel.renewalAuto,
        actor: adminUser,
      );

      final allPackages = await service.streamPackagesForPatient(autoRenewPatient.patientId).first;
      final allPayments = await service.streamPaymentsForPatient(autoRenewPatient.patientId).first;
      final janSummary = PackageCalculator.summarizePackage(package: janPkg, payments: allPayments);

      expect(janSummary.paidTotal, equals(4000.0));
      expect(janSummary.remaining, equals(11000.0));
      expect(janSummary.status, equals(MonthlyPackageModel.statusPartiallyPaid));
      expect(
        PackageCalculator.computeUnallocatedAdvance(packages: allPackages, payments: allPayments),
        equals(0.0),
      );
    });
  });
}
