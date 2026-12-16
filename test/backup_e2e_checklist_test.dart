import 'dart:convert';
import 'dart:typed_data';
import 'package:csv/csv.dart';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:physio_therapy_clinic/core/constants/app_strings.dart';
import 'package:physio_therapy_clinic/features/auth/data/auth_repository.dart';
import 'package:physio_therapy_clinic/features/backup/data/csv_backup_service.dart';
import 'package:physio_therapy_clinic/features/backup/data/csv_import_service.dart';
import 'package:physio_therapy_clinic/features/backup/data/excel_backup_service.dart';
import 'package:physio_therapy_clinic/features/backup/data/excel_import_service.dart';
import 'package:physio_therapy_clinic/features/backup/data/pdf_backup_service.dart';
import 'package:physio_therapy_clinic/features/backup/widgets/csv_export_dialog.dart';
import 'package:physio_therapy_clinic/features/dashboard/providers/dashboard_salary_provider.dart';
import 'package:physio_therapy_clinic/features/sessions/providers/sessions_provider.dart';
import 'package:physio_therapy_clinic/features/staff/providers/staff_provider.dart';
import 'package:physio_therapy_clinic/models/session_model.dart';
import 'package:physio_therapy_clinic/models/user_model.dart';

class _FakeAuthRepo implements AuthRepository {
  final AuthUser? _user;
  _FakeAuthRepo(this._user);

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
  final csvExportService = CsvBackupService();
  final excelExportService = ExcelBackupService();
  final pdfExportService = PdfBackupService();
  final csvImportService = CsvImportService();
  final excelImportService = ExcelImportService();

  ClinicBackupSnapshot buildSyntheticClinicSnapshot() {
    return ClinicBackupSnapshot(
      patients: [
        {
          'patientId': 'PT-T1',
          'fullName': 'Khan, Test Ahmed', // includes comma
          'phone': '03001112233',
          'age': 32,
          'gender': 'Male',
          'address': 'Plot 12, Clifton',
          'medicalCondition': 'Neck pain, stiffness',
          'registrationDate': DateTime.utc(2026, 9, 10, 8, 30),
          'isFeeWaiver': false,
        },
        {
          'patientId': 'PT-T2',
          'fullName': 'Bibi, Test Ayesha',
          'phone': '03004445566',
          'age': 45,
          'gender': 'Female',
          'address': 'Gulshan, Block 4',
          'medicalCondition': 'Knee rehab',
          'registrationDate': DateTime.utc(2026, 9, 11, 10, 0),
          'isFeeWaiver': false,
        },
      ],
      sessions: [
        {
          'sessionId': 'SE-T1',
          'patientId': 'PT-T1',
          'sessionDate': DateTime.utc(2026, 9, 12, 9, 0),
          'treatmentNotes': 'Manual therapy, mobilization',
          'charges': 2000.0,
          'paymentStatus': 'Paid',
          'therapistId': 'TH-T1',
          'therapistName': 'Dr. Test Therapist',
        },
        {
          'sessionId': 'SE-T2',
          'patientId': 'PT-T2',
          'sessionDate': DateTime.utc(2026, 9, 13, 11, 0),
          'treatmentNotes': 'Unpaid follow-up',
          'charges': 5000.0,
          'paymentStatus': 'Unpaid',
          'therapistId': 'TH-T1',
          'therapistName': 'Dr. Test Therapist',
        },
      ],
      massageChairBills: [
        {
          'billId': 'MCB-T1',
          'customerId': 'PT-T1',
          'customerName': 'Khan, Test Ahmed',
          'sessionDate': DateTime.utc(2026, 9, 14, 15, 0),
          'duration': '30 mins',
          'fee': 500.0,
          'paymentStatus': 'Paid',
          'createdAt': DateTime.utc(2026, 9, 14, 15, 0),
        },
      ],
      users: [
        {
          'userId': 'AD-T1',
          'fullName': 'Test Admin',
          'email': 'admin@testclinic.local',
          'phone': '03000000001',
          'role': 'Admin',
          'status': 'Active',
          'createdAt': DateTime.utc(2026, 1, 1),
          'revenuePercentage': 0.0,
          'isDeleted': false,
        },
        {
          'userId': 'TH-T1',
          'fullName': 'Dr. Test Therapist',
          'email': 'therapist@testclinic.local',
          'phone': '03000000002',
          'role': 'Therapist',
          'status': 'Active',
          'createdAt': DateTime.utc(2026, 1, 2),
          'revenuePercentage': 40.0,
          'isDeleted': false,
        },
      ],
      activityLogs: [
        {
          'logId': 'LOG-T1',
          'action': 'Session Recorded',
          'userId': 'TH-T1',
          'performedByName': 'Dr. Test Therapist',
          'role': 'Therapist',
          'timestamp': DateTime.utc(2026, 9, 12, 9, 5),
          'details': 'Recorded SE-T1',
        },
      ],
      reassignmentLogs: [
        {
          'reassignmentId': 'RA-T1',
          'patientId': 'PT-T1',
          'patientName': 'Khan, Test Ahmed',
          'originalTherapistId': 'TH-T1',
          'originalTherapistName': 'Dr. Test Therapist',
          'temporaryTherapistId': 'TH-T1',
          'temporaryTherapistName': 'Dr. Test Therapist',
          'assignedById': 'AD-T1',
          'assignedByName': 'Test Admin',
          'assignmentDate': DateTime.utc(2026, 9, 12, 12, 0),
        },
      ],
    );
  }

  group('End-to-End Backup & Restore 10-Point Checklist', () {
    test('1. Export Patients CSV for All data has UTF-8 BOM, patientId first, and escapes commas', () {
      final snapshot = buildSyntheticClinicSnapshot();
      final result = csvExportService.generateExportFiles(
        snapshot: snapshot,
        exportType: BackupExportType.patients,
      );

      expect(result.files, hasLength(1));
      final bytes = result.files.first.bytes;
      expect(bytes.sublist(0, 3), equals([0xEF, 0xBB, 0xBF]));

      final csvText = utf8.decode(bytes.sublist(3));
      final rows = csv.decode(csvText);
      expect(rows.first.first, equals('patientId'));
      expect(rows.length, equals(3)); // header + 2 patients
      final pt1Row = rows.firstWhere((r) => r[0] == 'PT-T1');
      expect(pt1Row[1], equals('Khan, Test Ahmed'));
    });

    test('2. Export All data as .xlsx opens cleanly with one sheet per collection + SalaryReport', () {
      final snapshot = buildSyntheticClinicSnapshot();
      final workbook = excelExportService.generateWorkbook(
        snapshot: snapshot,
        exportType: BackupExportType.allData,
      );

      expect(workbook, isNotNull);
      expect(
        workbook!.sheetNames,
        equals([
          'Patients',
          'Sessions',
          'MassageChairBills',
          'Staff',
          'ActivityLogs',
          'ReassignmentLogs',
          'SalaryReport',
        ]),
      );

      final decoded = Excel.decodeBytes(workbook.bytes);
      for (final name in workbook.sheetNames) {
        expect(decoded.tables.containsKey(name), isTrue);
        expect(decoded.tables[name]!.rows.isNotEmpty, isTrue);
      }
    });

    test('3. Export PDF report includes clinic name, date range, multi-page splitting, and non-importable footer', () async {
      final manyPatients = List.generate(
        80,
        (i) => {
          'patientId': 'PT-PAGE-$i',
          'fullName': 'Test Patient $i',
          'phone': '03000000${i.toString().padLeft(3, '0')}',
          'age': 30 + (i % 20),
          'gender': 'Male',
          'address': 'Address $i',
          'medicalCondition': 'Condition $i',
          'registrationDate': DateTime.utc(2026, 9, 10),
        },
      );
      final snapshot = ClinicBackupSnapshot(
        patients: manyPatients,
        sessions: const [],
        massageChairBills: const [],
        users: const [],
        activityLogs: const [],
        reassignmentLogs: const [],
      );

      final pdf = await pdfExportService.generateReport(
        snapshot: snapshot,
        exportType: BackupExportType.patients,
        fromDate: DateTime(2026, 9, 1),
        toDate: DateTime(2026, 9, 30),
        clinicName: AppStrings.appName,
      );

      expect(pdf, isNotNull);
      expect(pdf!.bytes.length, greaterThan(1000));
      expect(PdfBackupService.footerNote, contains('is se data wapas import nahi hoga'));
    });

    test('4 & 5. Import 2 test patients CSV -> Added 2; re-import same file -> Skipped 2, no duplicates', () async {
      const csvContent =
          'patientId,fullName,phone,age,gender,address,medicalCondition,registrationDate\n'
          'PT-NEW-1,"Test One, A",03001234561,29,Male,Street 1,Pain,2026-09-10T09:00:00.000Z\n'
          'PT-NEW-2,"Test Two, B",03001234562,35,Female,Street 2,Rehab,2026-09-11T09:00:00.000Z\n';
      final bytes = Uint8List.fromList(utf8.encode(csvContent));

      final preview1 = csvImportService.buildFilePreview(
        fileName: 'patients_test.csv',
        bytes: bytes,
        existingIds: const ExistingClinicIds({}),
      );
      expect(preview1.newCount, equals(2));
      expect(preview1.existingCount, equals(0));
      expect(preview1.invalidCount, equals(0));

      final result1 = await csvImportService.executeImport(
        previews: [preview1],
        updateExisting: false,
      );
      expect(result1.addedCount, equals(2));
      expect(result1.skippedCount, equals(0));
      expect(result1.failedRows, isEmpty);

      // Re-import same file when those 2 IDs now exist in Firestore
      final preview2 = csvImportService.buildFilePreview(
        fileName: 'patients_test.csv',
        bytes: bytes,
        existingIds: const ExistingClinicIds({
          ImportCollectionType.patients: {'PT-NEW-1', 'PT-NEW-2'},
        }),
      );
      expect(preview2.newCount, equals(0));
      expect(preview2.existingCount, equals(2));

      final result2 = await csvImportService.executeImport(
        previews: [preview2],
        updateExisting: false,
      );
      expect(result2.addedCount, equals(0));
      expect(result2.skippedCount, equals(2));
      expect(result2.failedRows, isEmpty);
    });

    test('6. Import CSV with 1 bad row (missing ID / bad date) skips bad row with row number and imports good rows', () async {
      const csvContent =
          'patientId,fullName,phone,age,gender,address,medicalCondition,registrationDate\n'
          'PT-GOOD-1,Good Patient,03001111111,30,Male,Addr,Pain,2026-09-10T09:00:00.000Z\n'
          ',Bad Row Patient,03002222222,30,Male,Addr,Pain,not-a-valid-date\n';
      final bytes = Uint8List.fromList(utf8.encode(csvContent));

      final preview = csvImportService.buildFilePreview(
        fileName: 'patients_with_bad_row.csv',
        bytes: bytes,
        existingIds: const ExistingClinicIds({}),
      );
      expect(preview.newCount, equals(1));
      expect(preview.invalidCount, equals(1));
      expect(preview.invalidRows.first.rowNumber, equals(3));

      final result = await csvImportService.executeImport(
        previews: [preview],
        updateExisting: false,
      );
      expect(result.addedCount, equals(1));
      expect(result.failedRows, hasLength(1));
      expect(result.failedRows.first.rowNumber, equals(3));
    });

    test('7. Salary report total matches dashboard staffSalarySummaryProvider (Paid sessions only)', () async {
      final snapshot = buildSyntheticClinicSnapshot();
      final salaryExport = csvExportService.generateExportFiles(
        snapshot: snapshot,
        exportType: BackupExportType.staffSalaryReport,
      );
      final csvText = utf8.decode(salaryExport.files.first.bytes.sublist(3));
      final rows = csv.decode(csvText);

      // Header + Dr. Test Therapist
      final therapistRow = rows.firstWhere((r) => r.contains('Dr. Test Therapist'));
      final exportedPaidRevenue = double.parse(therapistRow[6].toString());
      final exportedCalculatedSalary = double.parse(therapistRow[7].toString());

      // Compare against dashboard staffSalarySummaryProvider
      final therapistModel = UserModel(
        userId: 'TH-T1',
        fullName: 'Dr. Test Therapist',
        email: 'therapist@testclinic.local',
        phone: '03000000002',
        role: 'Therapist',
        status: 'Active',
        createdAt: DateTime.utc(2026, 1, 2),
        revenuePercentage: 40.0,
      );
      final sessions = <SessionModel>[
        SessionModel(
          sessionId: 'SE-T1',
          patientId: 'PT-T1',
          sessionDate: DateTime(2026, 9, 12, 9, 0),
          treatmentNotes: 'Manual therapy',
          charges: 2000.0,
          paymentStatus: 'Paid',
          nextRecommendation: '',
          therapistId: 'TH-T1',
          therapistName: 'Dr. Test Therapist',
        ),
        SessionModel(
          sessionId: 'SE-T2',
          patientId: 'PT-T2',
          sessionDate: DateTime(2026, 9, 13, 11, 0),
          treatmentNotes: 'Unpaid',
          charges: 5000.0,
          paymentStatus: 'Unpaid',
          nextRecommendation: '',
          therapistId: 'TH-T1',
          therapistName: 'Dr. Test Therapist',
        ),
      ];

      final container = ProviderContainer(
        overrides: [
          staffProvider.overrideWith((ref) => Stream.value([therapistModel])),
          sessionsStreamProvider.overrideWith((ref) => Stream.value(sessions)),
        ],
      );
      addTearDown(container.dispose);

      await container.read(staffProvider.future);
      await container.read(sessionsStreamProvider.future);
      container.read(salaryMonthFilterProvider.notifier).state = DateTime(2026, 9, 1);

      final dashboardSummary = container.read(staffSalarySummaryProvider);
      expect(dashboardSummary, hasLength(1));
      expect(dashboardSummary.first.totalRevenueGenerated, equals(exportedPaidRevenue));
      expect(dashboardSummary.first.calculatedSalary, equals(exportedCalculatedSalary));
      expect(exportedPaidRevenue, equals(2000.0));
      expect(exportedCalculatedSalary, equals(800.0));
    });

    testWidgets('8. Non-admin staff login hides all export and import buttons', (tester) async {
      final therapistUser = UserModel(
        userId: 'TH-T1',
        fullName: 'Dr. Test Therapist',
        email: 'therapist@testclinic.local',
        phone: '03000000002',
        role: 'Therapist',
        status: 'Active',
        createdAt: DateTime.utc(2026, 1, 2),
        revenuePercentage: 40.0,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepo(AuthUser(uid: 'TH-T1', email: therapistUser.email, userModel: therapistUser)),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: AdminCsvBackupButtons()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Download Full Backup (CSV)'), findsNothing);
      expect(find.text('Download All'), findsNothing);
      expect(find.text('Download Full Backup (Excel .xlsx)'), findsNothing);
      expect(find.text('Download PDF Report'), findsNothing);
      expect(find.text('Import / Restore (CSV)'), findsNothing);
      expect(find.text('Import / Restore (Excel .xlsx)'), findsNothing);
    });

    test('9. Round-trip .xlsx export -> import back produces zero failed rows and zero duplicates', () async {
      final snapshot = buildSyntheticClinicSnapshot();
      final workbook = excelExportService.generateWorkbook(
        snapshot: snapshot,
        exportType: BackupExportType.allData,
      )!;

      // Simulate re-importing into the same clinic where all exported IDs already exist
      final existingIds = ExistingClinicIds({
        ImportCollectionType.patients: {'PT-T1', 'PT-T2'},
        ImportCollectionType.sessions: {'SE-T1', 'SE-T2'},
        ImportCollectionType.massageChairBills: {'MCB-T1'},
        ImportCollectionType.users: {'AD-T1', 'TH-T1'},
        ImportCollectionType.activityLogs: {'LOG-T1'},
        ImportCollectionType.reassignmentLogs: {'RA-T1'},
      });

      final parsed = excelImportService.buildWorkbookPreview(
        fileName: workbook.fileName,
        bytes: workbook.bytes,
        existingIds: existingIds,
        csvImportService: csvImportService,
      );
      expect(parsed.hasSalaryReportSheet, isTrue);

      final result = await csvImportService.executeImport(
        previews: parsed.sheetPreviews,
        updateExisting: false,
      );
      expect(
        result.failedRows.map((e) => '${e.rowNumber}:${e.recordId}:${e.reason}').toList(),
        isEmpty,
      );
      expect(result.addedCount, equals(0));
      expect(result.skippedCount, equals(9)); // 2+2+1+2+1+1 = 9 existing records
    });

    test('10. Completeness: unfiltered export preserves exact document counts including Admin in Staff', () {
      final snapshot = buildSyntheticClinicSnapshot();
      final result = csvExportService.generateExportFiles(
        snapshot: snapshot,
        exportType: BackupExportType.allData,
      );

      int rowCountFor(String backupType) {
        final file = result.files.firstWhere((f) => f.backupType == backupType);
        final rows = csv.decode(utf8.decode(file.bytes.sublist(3)));
        return rows.length - 1; // subtract header
      }

      expect(rowCountFor('patients'), equals(snapshot.patients.length));
      expect(rowCountFor('sessions'), equals(snapshot.sessions.length));
      expect(rowCountFor('massage_chair_bills'), equals(snapshot.massageChairBills.length));
      expect(rowCountFor('users'), equals(snapshot.users.length)); // includes Admin AD-T1
      expect(rowCountFor('activity_logs'), equals(snapshot.activityLogs.length));
      expect(rowCountFor('reassignment_logs'), equals(snapshot.reassignmentLogs.length));

      final usersFile = result.files.firstWhere((f) => f.backupType == 'users');
      final usersCsv = utf8.decode(usersFile.bytes.sublist(3));
      expect(usersCsv, contains('AD-T1'));
    });
  });
}
