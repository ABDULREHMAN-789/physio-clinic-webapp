import 'package:flutter_test/flutter_test.dart';
import 'package:physio_therapy_clinic/models/patient_model.dart';

void main() {
  group('PatientModel Monthly Package fields & validation', () {
    test('legacy patient document without package fields reads as Daily with defaults', () {
      final legacyMap = <String, dynamic>{
        'patientId': 'PT-LEGACY',
        'fullName': 'Legacy Patient',
        'phone': '03001234567',
        'age': 40,
        'gender': 'Male',
        'address': 'Test Street',
        'medicalCondition': 'Back Pain',
        'notes': 'Old record',
        'registrationDate': '2026-01-10T10:00:00.000Z',
      };

      final patient = PatientModel.fromMap(legacyMap);

      expect(patient.billingType, equals('Daily'));
      expect(patient.isMonthlyPackage, isFalse);
      expect(patient.monthlyPackageAmount, isNull);
      expect(patient.monthlySessionsIncluded, equals(26));
      expect(patient.autoRenewPackage, isTrue);

      // Saving a Daily patient keeps existing fields intact
      final saved = patient.toMap();
      expect(saved['patientId'], equals('PT-LEGACY'));
      expect(saved['fullName'], equals('Legacy Patient'));
      expect(saved['medicalCondition'], equals('Back Pain'));
      expect(saved['billingType'], equals('Daily'));
      expect(saved['monthlyPackageAmount'], isNull);
      expect(saved['monthlySessionsIncluded'], equals(26));
      expect(saved['autoRenewPackage'], isTrue);
    });

    test('monthly package patient saves and loads all fields via toMap/fromMap', () {
      final patient = PatientModel(
        patientId: 'PT-PKG-1',
        fullName: 'Monthly Patient',
        phone: '03009876543',
        age: 35,
        gender: 'Female',
        address: 'Clinic Road',
        medicalCondition: 'Knee Rehab',
        notes: 'Enrolled in monthly package',
        registrationDate: DateTime(2026, 12, 1),
        billingType: PatientModel.billingTypeMonthlyPackage,
        monthlyPackageAmount: 25000.0,
        monthlySessionsIncluded: 24,
        autoRenewPackage: false,
      );

      expect(patient.isMonthlyPackage, isTrue);

      final map = patient.toMap();
      expect(map['billingType'], equals('MonthlyPackage'));
      expect(map['monthlyPackageAmount'], equals(25000.0));
      expect(map['monthlySessionsIncluded'], equals(24));
      expect(map['autoRenewPackage'], isFalse);

      final reloaded = PatientModel.fromMap(map);
      expect(reloaded.billingType, equals('MonthlyPackage'));
      expect(reloaded.isMonthlyPackage, isTrue);
      expect(reloaded.monthlyPackageAmount, equals(25000.0));
      expect(reloaded.monthlySessionsIncluded, equals(24));
      expect(reloaded.autoRenewPackage, isFalse);

      // revertAssignment preserves package fields
      final reverted = reloaded.revertAssignment();
      expect(reverted.billingType, equals('MonthlyPackage'));
      expect(reverted.monthlyPackageAmount, equals(25000.0));
      expect(reverted.monthlySessionsIncluded, equals(24));
      expect(reverted.autoRenewPackage, isFalse);
    });

    test('validation rejects monthly package amount <= 0, empty, or non-numeric', () {
      expect(
        PatientModel.validateMonthlyPackageAmount(null, isMonthlyPackage: true),
        isNotNull,
      );
      expect(
        PatientModel.validateMonthlyPackageAmount('', isMonthlyPackage: true),
        isNotNull,
      );
      expect(
        PatientModel.validateMonthlyPackageAmount('0', isMonthlyPackage: true),
        isNotNull,
      );
      expect(
        PatientModel.validateMonthlyPackageAmount('-500', isMonthlyPackage: true),
        isNotNull,
      );
      expect(
        PatientModel.validateMonthlyPackageAmount('abc', isMonthlyPackage: true),
        isNotNull,
      );
      expect(
        PatientModel.validateMonthlyPackageAmount('25000', isMonthlyPackage: true),
        isNull,
      );

      // Daily patients skip monthly amount validation
      expect(
        PatientModel.validateMonthlyPackageAmount('', isMonthlyPackage: false),
        isNull,
      );
      expect(
        PatientModel.validateMonthlyPackageAmount('0', isMonthlyPackage: false),
        isNull,
      );
    });

    test('validation rejects invalid monthly sessions count', () {
      expect(
        PatientModel.validateMonthlySessionsIncluded('0', isMonthlyPackage: true),
        isNotNull,
      );
      expect(
        PatientModel.validateMonthlySessionsIncluded('-5', isMonthlyPackage: true),
        isNotNull,
      );
      expect(
        PatientModel.validateMonthlySessionsIncluded('26.5', isMonthlyPackage: true),
        isNotNull,
      );
      expect(
        PatientModel.validateMonthlySessionsIncluded('26', isMonthlyPackage: true),
        isNull,
      );
      expect(
        PatientModel.validateMonthlySessionsIncluded('', isMonthlyPackage: false),
        isNull,
      );
    });
  });
}
