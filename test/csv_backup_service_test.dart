import 'dart:convert';
import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:physio_therapy_clinic/core/constants/app_strings.dart';
import 'package:physio_therapy_clinic/features/auth/data/auth_repository.dart';
import 'package:physio_therapy_clinic/features/backup/data/csv_backup_service.dart';
import 'package:physio_therapy_clinic/features/backup/providers/csv_backup_provider.dart';
import 'package:physio_therapy_clinic/features/backup/widgets/csv_export_dialog.dart';
import 'package:physio_therapy_clinic/models/user_model.dart';

ClinicBackupSnapshot _buildSampleSnapshot() {
  return ClinicBackupSnapshot(
    patients: [
      {
        'patientId': 'PT-101',
        'fullName': 'Ahmed, "Ali" Khan',
        'phone': '03001234567',
        'age': 34,
        'gender': 'Male',
        'address': 'Plot 12, Clifton\nKarachi',
        'medicalCondition': 'Lower Back Pain',
        'notes': 'Line 1\nLine 2, "quoted"',
        'registrationDate': DateTime(2026, 9, 10, 9, 30),
        'customerType': 'therapy',
        'consultationFee': 1500.0,
        'consultationPaymentStatus': 'Paid',
      },
    ],
    sessions: [
      {
        'sessionId': 'SE-101',
        'patientId': 'PT-101',
        'sessionDate': DateTime(2026, 9, 12, 11, 0),
        'treatmentNotes': 'Manual traction, heat pack\nPatient felt "better"',
        'charges': 2000.0,
        'paymentStatus': 'Paid',
        'nextRecommendation': 'Core exercises',
        'therapistId': 'TH-1',
        'therapistName': 'Dr. Sara',
      },
      {
        'sessionId': 'SE-102',
        'patientId': 'PT-101',
        'sessionDate': DateTime(2026, 9, 15, 14, 0),
        'treatmentNotes': 'Follow up unpaid session',
        'charges': 5000.0,
        'paymentStatus': 'Unpaid',
        'nextRecommendation': 'Rest',
        'therapistId': 'TH-1',
        'therapistName': 'Dr. Sara',
      },
      {
        'sessionId': 'SE-103',
        'patientId': 'PT-101',
        'sessionDate': DateTime(2026, 8, 20, 10, 0),
        'treatmentNotes': 'August paid session',
        'charges': 3000.0,
        'paymentStatus': 'Paid',
        'nextRecommendation': 'Walk daily',
        'therapistId': 'TH-1',
        'therapistName': 'Dr. Sara',
      },
    ],
    massageChairBills: [
      {
        'billId': 'MCB-101',
        'customerId': 'PT-101',
        'customerName': 'Ahmed, "Ali" Khan',
        'sessionDate': DateTime(2026, 9, 14, 16, 0),
        'duration': '30 mins',
        'fee': 500.0,
        'paymentStatus': 'Paid',
        'createdAt': DateTime(2026, 9, 14, 16, 0),
      },
    ],
    users: [
      {
        'userId': 'TH-1',
        'fullName': 'Dr. Sara',
        'email': 'sara@clinic.com',
        'phone': '03111111111',
        'role': 'Therapist',
        'specialization': 'Ortho',
        'qualification': 'DPT',
        'status': 'Active',
        'createdAt': DateTime(2026, 1, 5),
        'revenuePercentage': 40.0,
      },
      {
        'userId': 'AD-1',
        'fullName': 'Clinic Admin',
        'email': 'admin@clinic.com',
        'phone': '',
        'role': 'Admin',
        'specialization': '',
        'qualification': '',
        'status': 'Active',
        'createdAt': DateTime(2026, 1, 1),
        'revenuePercentage': 0.0,
      },
    ],
    activityLogs: [
      {
        'logId': 'LOG-101',
        'action': 'Session Recorded',
        'userId': 'TH-1',
        'performedByName': 'Dr. Sara',
        'role': 'Therapist',
        'timestamp': DateTime(2026, 9, 12, 11, 5),
        'details': 'Recorded SE-101',
        'metadata': {'sessionId': 'SE-101'},
      },
    ],
    reassignmentLogs: [
      {
        'reassignmentId': 'RA-101',
        'patientId': 'PT-101',
        'patientName': 'Ahmed, "Ali" Khan',
        'originalTherapistId': 'TH-1',
        'originalTherapistName': 'Dr. Sara',
        'temporaryTherapistId': 'TH-2',
        'temporaryTherapistName': 'Dr. Ali',
        'assignedById': 'AD-1',
        'assignedByName': 'Clinic Admin',
        'assignmentDate': DateTime(2026, 9, 13, 9, 0),
      },
    ],
  );
}

class _FakeAuthRepository implements AuthRepository {
  final AuthUser? _user;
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

void main() {
  group('CsvBackupService', () {
    final service = CsvBackupService();

    test('buildFileName formats clinicname_backuptype_YYYY-MM-DD.csv dynamically', () {
      final date = DateTime(2026, 12, 16);
      expect(
        CsvBackupService.buildFileName(
          clinicName: AppStrings.appName,
          backupType: 'patients',
          exportDate: date,
        ),
        equals('saeed_physio_rehab_clinic_patients_2026-12-16.csv'),
      );

      expect(
        CsvBackupService.buildFileName(
          clinicName: 'Care & Cure Physio',
          backupType: 'sessions',
          exportDate: date,
        ),
        equals('care_cure_physio_sessions_2026-12-16.csv'),
      );
    });

    test('allData export produces 7 CSV files with exact ID columns first and UTF-8 BOM', () {
      final snapshot = _buildSampleSnapshot();
      final result = service.generateExportFiles(
        snapshot: snapshot,
        exportType: BackupExportType.allData,
        exportDate: DateTime(2026, 12, 16),
      );

      expect(result.isEmpty, isFalse);
      expect(result.files.length, equals(7));

      final expectedFirstIdByType = {
        'patients': 'patientId',
        'sessions': 'sessionId',
        'massage_chair_bills': 'billId',
        'users': 'userId',
        'activity_logs': 'logId',
        'reassignment_logs': 'reassignmentId',
        'staff_salary_report': 'userId',
      };

      const decoder = CsvDecoder();
      for (final file in result.files) {
        // Verify UTF-8 BOM (EF BB BF)
        expect(file.bytes.length, greaterThan(3));
        expect(file.bytes.sublist(0, 3), equals([0xEF, 0xBB, 0xBF]));

        // Strip BOM and decode CSV to verify headers & escaping
        final text = utf8.decode(file.bytes.sublist(3));
        final rows = decoder.convert(text);
        expect(rows.length, greaterThanOrEqualTo(2));
        expect(rows.first.first, equals(expectedFirstIdByType[file.backupType]));
      }

      // Verify special characters (commas, quotes, newlines) in patients CSV round-trip
      final patientsFile = result.files.firstWhere((f) => f.backupType == 'patients');
      final patientsText = utf8.decode(patientsFile.bytes.sublist(3));
      final patientRows = decoder.convert(patientsText);
      expect(patientRows[1][0], equals('PT-101'));
      expect(patientRows[1][1], equals('Ahmed, "Ali" Khan'));
      expect(patientRows[1][5], equals('Plot 12, Clifton\nKarachi'));
      expect(patientRows[1][7], equals('Line 1\nLine 2, "quoted"'));
    });

    test('staffSalaryReport counts ONLY Paid sessions for revenue and calculatedSalary', () {
      final snapshot = _buildSampleSnapshot();

      // Filter only September 2026 sessions: SE-101 (Paid 2000) and SE-102 (Unpaid 5000)
      final sepResult = service.generateExportFiles(
        snapshot: snapshot,
        exportType: BackupExportType.staffSalaryReport,
        fromDate: DateTime(2026, 9, 1),
        toDate: DateTime(2026, 9, 30),
      );

      expect(sepResult.files.length, equals(1));
      final csvText = utf8.decode(sepResult.files.first.bytes.sublist(3));
      final rows = const CsvDecoder().convert(csvText);

      // Headers: userId, staffName, email, role, revenuePercentage, sessionsConducted, totalRevenue, calculatedSalary
      expect(rows[0], equals([
        'userId',
        'staffName',
        'email',
        'role',
        'revenuePercentage',
        'sessionsConducted',
        'totalRevenue',
        'calculatedSalary',
      ]));

      expect(rows[1][0], equals('TH-1'));
      expect(rows[1][1], equals('Dr. Sara'));
      expect(rows[1][4], equals('40.0'));
      expect(rows[1][5], equals('2')); // 2 sessions conducted in Sep
      expect(rows[1][6], equals('2000.0')); // Only Paid session counted; Unpaid 5000 excluded
      expect(rows[1][7], equals('800.0')); // 40% of 2000
    });

    test('empty date range returns empty result without generating files', () {
      final snapshot = _buildSampleSnapshot();
      final result = service.generateExportFiles(
        snapshot: snapshot,
        exportType: BackupExportType.allData,
        fromDate: DateTime(2030, 1, 1),
        toDate: DateTime(2030, 1, 31),
      );

      expect(result.isEmpty, isTrue);
      expect(result.files, isEmpty);
      expect(CsvBackupService.emptyRangeMessage, equals('Is date range mein koi data nahi hai'));
    });

    test('serializes dates as ISO-8601 UTC with Z timezone', () {
      final snapshot = _buildSampleSnapshot();
      final result = service.generateExportFiles(
        snapshot: snapshot,
        exportType: BackupExportType.patients,
      );

      final csvText = utf8.decode(result.files.first.bytes.sublist(3));
      final rows = const CsvDecoder().convert(csvText);
      final headers = rows.first;
      final regIdx = headers.indexOf('registrationDate');
      final isoValue = rows[1][regIdx].toString();

      expect(isoValue.endsWith('Z'), isTrue);
      expect(DateTime.parse(isoValue), equals(DateTime(2026, 9, 10, 9, 30).toUtc()));
    });

    test('BackupFetchException reports exact failing collection names', () {
      const error = BackupFetchException({
        'users': '[cloud_firestore/permission-denied] Missing or insufficient permissions.',
        'activity_logs': '[cloud_firestore/permission-denied] Missing or insufficient permissions.',
      });

      final message = error.toString();
      expect(message, contains('Incomplete backup'));
      expect(message, contains('users:'));
      expect(message, contains('activity_logs:'));
    });
  });

  group('AdminCsvBackupButtons role visibility', () {
    testWidgets('Admin user sees Download Full Backup (CSV) and Download All buttons', (tester) async {
      final adminUser = AuthUser(
        uid: 'AD-1',
        email: 'admin@clinic.com',
        role: 'Admin',
        userModel: UserModel(
          userId: 'AD-1',
          fullName: 'Clinic Admin',
          email: 'admin@clinic.com',
          phone: '',
          role: 'Admin',
          status: 'Active',
          createdAt: DateTime(2026, 1, 1),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(_FakeAuthRepository(adminUser)),
          ],
          child: const MaterialApp(
            home: Scaffold(body: AdminCsvBackupButtons()),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Download Full Backup (CSV)'), findsOneWidget);
      expect(find.text('Download All'), findsOneWidget);
    });

    testWidgets('Therapist user does NOT see backup buttons', (tester) async {
      final therapistUser = AuthUser(
        uid: 'TH-1',
        email: 'sara@clinic.com',
        role: 'Therapist',
        userModel: UserModel(
          userId: 'TH-1',
          fullName: 'Dr. Sara',
          email: 'sara@clinic.com',
          phone: '',
          role: 'Therapist',
          status: 'Active',
          createdAt: DateTime(2026, 1, 1),
          revenuePercentage: 40.0,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(_FakeAuthRepository(therapistUser)),
          ],
          child: const MaterialApp(
            home: Scaffold(body: AdminCsvBackupButtons()),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Download Full Backup (CSV)'), findsNothing);
      expect(find.text('Download All'), findsNothing);
    });

    test('CsvBackupController rejects non-admin export attempts', () async {
      final therapistUser = AuthUser(
        uid: 'TH-1',
        email: 'sara@clinic.com',
        role: 'Therapist',
        userModel: UserModel(
          userId: 'TH-1',
          fullName: 'Dr. Sara',
          email: 'sara@clinic.com',
          phone: '',
          role: 'Therapist',
          status: 'Active',
          createdAt: DateTime(2026, 1, 1),
          revenuePercentage: 40.0,
        ),
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepository(therapistUser)),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authRepositoryProvider).authStateChanges().first;
      final outcome = await container
          .read(csvBackupControllerProvider.notifier)
          .exportBackup(exportType: BackupExportType.allData);

      expect(outcome.isAuthorized, isFalse);
      expect(outcome.fileCount, equals(0));
    });
  });
}
