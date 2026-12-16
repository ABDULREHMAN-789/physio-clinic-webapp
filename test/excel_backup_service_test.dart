import 'dart:convert';
import 'package:csv/csv.dart';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:physio_therapy_clinic/core/constants/app_strings.dart';
import 'package:physio_therapy_clinic/features/auth/data/auth_repository.dart';
import 'package:physio_therapy_clinic/features/backup/data/csv_backup_service.dart';
import 'package:physio_therapy_clinic/features/backup/data/excel_backup_service.dart';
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
        'address': 'Plot 12, Clifton, Karachi',
        'medicalCondition': 'Lower Back Pain',
        'notes': 'Line 1\nLine 2',
        'registrationDate': DateTime(2026, 9, 10, 9, 30),
        'customerType': 'therapy',
        'consultationFee': 1500.0,
        'consultationPaymentStatus': 'Paid',
        'customExtraField': 'extra-val',
      },
    ],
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
        'phone': '03210000000',
        'role': 'Admin',
        'specialization': '',
        'qualification': '',
        'status': 'Active',
        'createdAt': DateTime(2026, 1, 1),
        'revenuePercentage': 0.0,
      },
      {
        'userId': 'TH-DEL',
        'fullName': 'Former Therapist',
        'email': 'old@clinic.com',
        'phone': '03330000000',
        'role': 'Therapist',
        'specialization': 'Neuro',
        'qualification': 'DPT',
        'status': 'Deleted',
        'isDeleted': true,
        'createdAt': DateTime(2026, 1, 2),
        'revenuePercentage': 35.0,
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
  group('ExcelBackupService', () {
    final excelService = ExcelBackupService();
    final csvService = CsvBackupService();

    test('buildFileName formats clinicname_backup_YYYY-MM-DD.xlsx dynamically', () {
      expect(
        ExcelBackupService.buildFileName(
          clinicName: AppStrings.appName,
          exportDate: DateTime(2026, 12, 16),
        ),
        equals('saeed_physio_rehab_clinic_backup_2026-12-16.xlsx'),
      );
    });

    test('generates valid .xlsx workbook with all 7 sheets, bold headers, text IDs/phones, ISO-8601 dates, and Paid-only salary', () {
      final snapshot = _buildSampleSnapshot();
      final workbook = excelService.generateWorkbook(
        snapshot: snapshot,
        exportType: BackupExportType.allData,
        exportDate: DateTime(2026, 12, 16),
      );

      expect(workbook, isNotNull);
      expect(workbook!.fileName, equals('saeed_physio_rehab_clinic_backup_2026-12-16.xlsx'));
      expect(
        workbook.sheetNames,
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
      expect(decoded.sheets.containsKey('Sheet1'), isFalse);
      expect(decoded.sheets.keys.toList(), equals(workbook.sheetNames));

      // Verify Patients sheet
      final patientsSheet = decoded.sheets['Patients']!;
      final patientHeaders = patientsSheet.rows.first
          .map((cell) => (cell?.value as TextCellValue?)?.value.text)
          .toList();
      expect(patientHeaders.first, equals('patientId'));
      expect(patientHeaders.contains('customExtraField'), isTrue);
      expect(patientsSheet.rows.first.first?.cellStyle?.isBold, isTrue);

      // ID and phone preserved as TextCellValue (leading zero intact)
      final idCell = patientsSheet.rows[1][0]!.value;
      expect(idCell, isA<TextCellValue>());
      expect((idCell as TextCellValue).value.text, equals('PT-101'));

      final phoneIdx = patientHeaders.indexOf('phone');
      final phoneCell = patientsSheet.rows[1][phoneIdx]!.value;
      expect(phoneCell, isA<TextCellValue>());
      expect((phoneCell as TextCellValue).value.text, equals('03001234567'));

      // Date preserved as ISO-8601 text with Z timezone
      final regIdx = patientHeaders.indexOf('registrationDate');
      final regCell = patientsSheet.rows[1][regIdx]!.value;
      expect(regCell, isA<TextCellValue>());
      final regText = (regCell as TextCellValue).value.text!;
      expect(regText.endsWith('Z'), isTrue);
      expect(DateTime.parse(regText), equals(DateTime(2026, 9, 10, 9, 30).toUtc()));

      // Staff sheet is UNFILTERED (includes Admin + Deleted staff)
      final staffSheet = decoded.sheets['Staff']!;
      final staffIds = staffSheet.rows
          .skip(1)
          .map((r) => (r.first!.value as TextCellValue).value.text)
          .toSet();
      expect(staffIds, equals({'TH-1', 'AD-1', 'TH-DEL'}));

      // ActivityLogs nested map JSON-encoded
      final logsSheet = decoded.sheets['ActivityLogs']!;
      final logHeaders = logsSheet.rows.first
          .map((c) => (c?.value as TextCellValue).value.text)
          .toList();
      final metaIdx = logHeaders.indexOf('metadata');
      final metaJson = (logsSheet.rows[1][metaIdx]!.value as TextCellValue).value.text!;
      expect(jsonDecode(metaJson), equals({'sessionId': 'SE-101', 'count': 1}));

      // SalaryReport sheet counts ONLY Paid sessions (2000 * 40% = 800, ignores Unpaid 5000)
      final salarySheet = decoded.sheets['SalaryReport']!;
      expect(salarySheet.rows.length, equals(2)); // Header + 1 active Therapist
      expect((salarySheet.rows[1][0]!.value as TextCellValue).value.text, equals('TH-1'));
      expect((salarySheet.rows[1][5]!.value as IntCellValue).value, equals(2));
      num readNum(CellValue? cell) => cell is IntCellValue
          ? cell.value
          : (cell as DoubleCellValue).value;
      expect(readNum(salarySheet.rows[1][6]!.value), equals(2000));
      expect(readNum(salarySheet.rows[1][7]!.value), equals(800));

      // Verify IDs match CSV export exactly
      final csvResult = csvService.generateExportFiles(
        snapshot: snapshot,
        exportType: BackupExportType.patients,
      );
      final csvRows = const CsvDecoder().convert(utf8.decode(csvResult.files.first.bytes.sublist(3)));
      expect((idCell).value.text, equals(csvRows[1][0]));
    });

    test('returns null when date range has no matching data', () {
      final snapshot = _buildSampleSnapshot();
      final workbook = excelService.generateWorkbook(
        snapshot: snapshot,
        exportType: BackupExportType.allData,
        fromDate: DateTime(2030, 1, 1),
        toDate: DateTime(2030, 1, 31),
      );

      expect(workbook, isNull);
    });
  });

  group('AdminCsvBackupButtons Excel button visibility', () {
    testWidgets('Admin sees Download Full Backup (Excel .xlsx) and non-admin does not', (tester) async {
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
      expect(find.text('Download Full Backup (Excel .xlsx)'), findsOneWidget);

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
      expect(find.text('Download Full Backup (Excel .xlsx)'), findsNothing);
    });
  });
}
