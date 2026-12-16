import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:physio_therapy_clinic/features/auth/data/auth_repository.dart';
import 'package:physio_therapy_clinic/features/backup/data/csv_backup_service.dart';
import 'package:physio_therapy_clinic/features/backup/data/csv_import_service.dart';
import 'package:physio_therapy_clinic/features/backup/providers/csv_import_provider.dart';
import 'package:physio_therapy_clinic/features/backup/widgets/csv_export_dialog.dart';
import 'package:physio_therapy_clinic/models/user_model.dart';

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
  group('CsvImportService', () {
    final importService = CsvImportService();
    final exportService = CsvBackupService();

    test('round-trips exported CSV back to original Firestore types and omits empty cells', () {
      final snapshot = ClinicBackupSnapshot(
        patients: [
          {
            'patientId': 'PT-101',
            'fullName': 'Ahmed Khan',
            'phone': '03001234567',
            'age': 34,
            'gender': 'Male',
            'address': 'Clifton',
            'medicalCondition': 'Back Pain',
            'notes': '', // Empty on export -> omitted on restore
            'registrationDate': DateTime(2026, 9, 10, 9, 30),
            'isFeeWaiver': false,
          },
        ],
        sessions: [
          {
            'sessionId': 'SE-101',
            'patientId': 'PT-101',
            'sessionDate': DateTime(2026, 9, 12, 11, 0),
            'treatmentNotes': 'Manual therapy',
            'charges': 2500.0,
            'paymentStatus': 'Paid',
            'nextRecommendation': '',
            'therapistId': 'TH-1',
            'therapistName': 'Dr. Sara',
          },
        ],
        massageChairBills: const [],
        users: [
          {
            'userId': 'TH-1',
            'fullName': 'Dr. Sara',
            'email': 'sara@clinic.com',
            'phone': '03111111111',
            'role': 'Therapist',
            'status': 'Active',
            'createdAt': DateTime(2026, 1, 5),
            'revenuePercentage': 40.0,
            'isDeleted': false,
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
            'metadata': {'sessionId': 'SE-101', 'count': 1},
          },
        ],
        reassignmentLogs: const [],
      );

      final exported = exportService.generateExportFiles(
        snapshot: snapshot,
        exportType: BackupExportType.allData,
      );

      final patientsCsv = exported.files.firstWhere((f) => f.backupType == 'patients');
      final patientsPreview = importService.buildFilePreview(
        fileName: patientsCsv.fileName,
        bytes: patientsCsv.bytes,
        existingIds: const ExistingClinicIds({}),
      );

      expect(patientsPreview.selectedCollection, equals(ImportCollectionType.patients));
      expect(patientsPreview.newCount, equals(1));
      expect(patientsPreview.invalidCount, equals(0));

      final patientData = patientsPreview.newRows.first.data;
      expect(patientData['patientId'], equals('PT-101'));
      expect(patientData['age'], isA<int>());
      expect(patientData['age'], equals(34));
      expect(patientData['registrationDate'], isA<Timestamp>());
      expect(patientData['isFeeWaiver'], equals(false));
      // Empty cells must NOT be written as "" or 0
      expect(patientData.containsKey('notes'), isFalse);
      expect(patientData.containsKey('tempTherapistId'), isFalse);

      // Activity log metadata JSON decoded back to Map
      final logsCsv = exported.files.firstWhere((f) => f.backupType == 'activity_logs');
      final logsPreview = importService.buildFilePreview(
        fileName: logsCsv.fileName,
        bytes: logsCsv.bytes,
        existingIds: const ExistingClinicIds({}),
      );
      expect(logsPreview.newCount, equals(1));
      expect(
        logsPreview.newRows.first.data['metadata'],
        equals({'sessionId': 'SE-101', 'count': 1}),
      );
    });

    test('validates missing ID, invalid date, invalid amount, invalid paymentStatus, and orphan IDs', () {
      final csvContent = [
        'sessionId,patientId,sessionDate,charges,paymentStatus,therapistId',
        ',PT-101,2026-09-12T11:00:00.000Z,2000,Paid,TH-1', // Row 2: missing ID
        'SE-2,PT-101,not-a-date,2000,Paid,TH-1', // Row 3: invalid date
        'SE-3,PT-101,2026-09-12T11:00:00.000Z,-50,Paid,TH-1', // Row 4: invalid amount
        'SE-4,PT-101,2026-09-12T11:00:00.000Z,2000,Pending,TH-1', // Row 5: invalid status
        'SE-5,PT-MISSING,2026-09-12T11:00:00.000Z,2000,Paid,TH-1', // Row 6: orphan patient
        'SE-6,PT-101,2026-09-12T11:00:00.000Z,2000,Fee Waiver,TH-MISSING', // Row 7: orphan therapist
        'SE-7,PT-101,2026-09-12T11:00:00.000Z,2000,Unpaid,TH-1', // Row 8: valid new
        'SE-EXIST,PT-101,2026-09-12T11:00:00.000Z,2000,Paid,TH-1', // Row 9: existing
      ].join('\r\n');

      final preview = importService.buildFilePreview(
        fileName: 'sessions.csv',
        bytes: Uint8List.fromList(utf8.encode(csvContent)),
        existingIds: const ExistingClinicIds({
          ImportCollectionType.patients: {'PT-101'},
          ImportCollectionType.users: {'TH-1'},
          ImportCollectionType.sessions: {'SE-EXIST'},
        }),
      );

      expect(preview.totalRows, equals(8));
      expect(preview.newCount, equals(1));
      expect(preview.newRows.first.docId, equals('SE-7'));
      expect(preview.existingCount, equals(1));
      expect(preview.existingRows.first.docId, equals('SE-EXIST'));
      expect(preview.invalidCount, equals(6));
      expect(preview.invalidRows.map((r) => r.rowNumber).toList(), equals([2, 3, 4, 5, 6, 7]));
    });

    test('rejects Staff Salary Report CSV and allows queued Patients/Users in multi-file restore', () {
      const salaryCsv = 'userId,staffName,email,role,revenuePercentage,sessionsConducted,totalRevenue,calculatedSalary\r\n'
          'TH-1,Dr. Sara,sara@clinic.com,Therapist,40,2,2000,800';
      final salaryPreview = importService.buildFilePreview(
        fileName: 'salary_report.csv',
        bytes: Uint8List.fromList(utf8.encode(salaryCsv)),
        existingIds: const ExistingClinicIds({}),
      );
      expect(salaryPreview.isSalaryReportRejected, isTrue);

      // Session referencing PT-QUEUED and TH-QUEUED succeeds when queued IDs are provided
      const sessionCsv = 'sessionId,patientId,sessionDate,charges,paymentStatus,therapistId\r\n'
          'SE-99,PT-QUEUED,2026-09-12T11:00:00.000Z,1500,Paid,TH-QUEUED';
      final sessionPreview = importService.buildFilePreview(
        fileName: 'sessions.csv',
        bytes: Uint8List.fromList(utf8.encode(sessionCsv)),
        existingIds: const ExistingClinicIds({}),
        queuedPatientIds: const {'PT-QUEUED'},
        queuedUserIds: const {'TH-QUEUED'},
      );
      expect(sessionPreview.newCount, equals(1));
      expect(sessionPreview.invalidCount, equals(0));
    });

    test('executeImport skips existing by default and updates only when updateExisting is true', () async {
      const patientsCsv = 'patientId,fullName,registrationDate\r\n'
          'PT-NEW,New Patient,2026-09-10T09:00:00.000Z\r\n'
          'PT-OLD,Old Patient,2026-09-10T09:00:00.000Z';

      final preview = importService.buildFilePreview(
        fileName: 'patients.csv',
        bytes: Uint8List.fromList(utf8.encode(patientsCsv)),
        existingIds: const ExistingClinicIds({
          ImportCollectionType.patients: {'PT-OLD'},
        }),
      );

      final skipResult = await importService.executeImport(
        previews: [preview],
        updateExisting: false,
      );
      expect(skipResult.addedCount, equals(1));
      expect(skipResult.updatedCount, equals(0));
      expect(skipResult.skippedCount, equals(1));

      final updateResult = await importService.executeImport(
        previews: [preview],
        updateExisting: true,
      );
      expect(updateResult.addedCount, equals(1));
      expect(updateResult.updatedCount, equals(1));
      expect(updateResult.skippedCount, equals(0));
    });

    test('ImportCollectionType order puts Patients and Staff before Sessions, Bills, and Logs', () {
      final order = [
        ImportCollectionType.reassignmentLogs,
        ImportCollectionType.sessions,
        ImportCollectionType.users,
        ImportCollectionType.massageChairBills,
        ImportCollectionType.activityLogs,
        ImportCollectionType.patients,
      ]..sort((a, b) => a.importOrder.compareTo(b.importOrder));

      expect(
        order,
        equals([
          ImportCollectionType.patients,
          ImportCollectionType.users,
          ImportCollectionType.sessions,
          ImportCollectionType.massageChairBills,
          ImportCollectionType.activityLogs,
          ImportCollectionType.reassignmentLogs,
        ]),
      );
    });
  });

  group('AdminCsvBackupButtons Import button visibility', () {
    testWidgets('Admin sees Import / Restore (CSV) and Therapist does not', (tester) async {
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
      expect(find.text('Import / Restore (CSV)'), findsOneWidget);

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
      expect(find.text('Import / Restore (CSV)'), findsNothing);
    });

    test('CsvImportController rejects non-admin import attempts', () async {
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
      await container.read(csvImportControllerProvider.notifier).confirmImport();

      final state = container.read(csvImportControllerProvider);
      expect(state.error, contains('Only administrators'));
    });
  });
}
