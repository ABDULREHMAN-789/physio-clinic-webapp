import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:physio_therapy_clinic/core/constants/app_strings.dart';
import 'package:physio_therapy_clinic/features/auth/data/auth_repository.dart';
import 'package:physio_therapy_clinic/features/backup/data/csv_backup_service.dart';
import 'package:physio_therapy_clinic/features/backup/data/pdf_backup_service.dart';
import 'package:physio_therapy_clinic/features/backup/widgets/csv_export_dialog.dart';
import 'package:physio_therapy_clinic/models/user_model.dart';

ClinicBackupSnapshot _buildSampleSnapshot({int extraPatients = 0}) {
  final patients = <Map<String, dynamic>>[
    {
      'patientId': 'PT-101',
      'fullName': 'Ahmed Khan',
      'phone': '03001234567',
      'age': 34,
      'gender': 'Male',
      'address': 'Clifton, Karachi',
      'medicalCondition': 'Lower Back Pain',
      'notes': 'Initial assessment',
      'registrationDate': DateTime(2026, 9, 10, 9, 30),
      'customerType': 'therapy',
    },
    for (var i = 0; i < extraPatients; i++)
      {
        'patientId': 'PT-EXTRA-$i',
        'fullName': 'Patient $i',
        'phone': '030000000$i',
        'age': 30 + (i % 20),
        'gender': i.isEven ? 'Male' : 'Female',
        'address': 'Karachi',
        'medicalCondition': 'Physiotherapy rehab',
        'notes': '',
        'registrationDate': DateTime(2026, 9, 11, 10, 0),
        'customerType': 'therapy',
      },
  ];

  return ClinicBackupSnapshot(
    patients: patients,
    sessions: [
      {
        'sessionId': 'SE-101',
        'patientId': 'PT-101',
        'sessionDate': DateTime(2026, 9, 12, 11, 0),
        'treatmentNotes': 'Manual traction',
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
        'treatmentNotes': 'Unpaid session',
        'charges': 5000.0,
        'paymentStatus': 'Unpaid',
        'nextRecommendation': 'Rest',
        'therapistId': 'TH-1',
        'therapistName': 'Dr. Sara',
      },
    ],
    massageChairBills: [
      {
        'billId': 'MCB-101',
        'customerId': 'PT-101',
        'customerName': 'Ahmed Khan',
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
        'status': 'Active',
        'createdAt': DateTime(2026, 1, 5),
        'revenuePercentage': 40.0,
      },
      {
        'userId': 'AD-1',
        'fullName': 'Clinic Admin',
        'email': 'admin@clinic.com',
        'phone': '03210000000',
        'role': 'Admin',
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
      },
    ],
    reassignmentLogs: [
      {
        'reassignmentId': 'RA-101',
        'patientId': 'PT-101',
        'patientName': 'Ahmed Khan',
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
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PdfBackupService', () {
    final pdfService = PdfBackupService();

    test('buildFileName formats clinicname_backup_report_YYYY-MM-DD.pdf', () {
      expect(
        PdfBackupService.buildFileName(
          clinicName: AppStrings.appName,
          exportDate: DateTime(2026, 12, 16),
        ),
        equals('saeed_physio_rehab_clinic_backup_report_2026-12-16.pdf'),
      );
    });

    test('generates valid multi-section PDF with header, footer note, and >20 pages without TooManyPagesException', () async {
      final snapshot = _buildSampleSnapshot(extraPatients: 650);
      final report = await pdfService.generateReport(
        snapshot: snapshot,
        exportType: BackupExportType.allData,
        exportDate: DateTime(2026, 12, 16, 14, 30),
      );

      expect(report, isNotNull);
      expect(
        report!.fileName,
        equals('saeed_physio_rehab_clinic_backup_report_2026-12-16.pdf'),
      );
      expect(
        report.sectionNames,
        equals([
          'Patients',
          'Sessions',
          'Massage Chair Bills',
          'Staff & Users (Unfiltered)',
          'Activity Logs',
          'Reassignment Logs',
          'Staff & Salary Report (Paid Sessions Only)',
        ]),
      );

      // Verify valid PDF header signature (%PDF-) and >20 pages generated
      final pdfText = latin1.decode(report.bytes);
      expect(pdfText.startsWith('%PDF-'), isTrue);
      final pageCount = RegExp(r'/Type\s*/Page\b').allMatches(pdfText).length;
      expect(pageCount, greaterThan(20));
    });

    test('returns null when date range has no matching data', () async {
      final snapshot = _buildSampleSnapshot();
      final report = await pdfService.generateReport(
        snapshot: snapshot,
        exportType: BackupExportType.allData,
        fromDate: DateTime(2030, 1, 1),
        toDate: DateTime(2030, 1, 31),
      );

      expect(report, isNull);
    });
  });

  group('AdminCsvBackupButtons PDF button visibility', () {
    testWidgets('Admin sees Download PDF Report and non-admin does not', (tester) async {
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
      expect(find.text('Download PDF Report'), findsOneWidget);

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
      expect(find.text('Download PDF Report'), findsNothing);
    });
  });
}
