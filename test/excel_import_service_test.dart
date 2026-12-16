import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:physio_therapy_clinic/features/auth/data/auth_repository.dart';
import 'package:physio_therapy_clinic/features/backup/data/csv_backup_service.dart';
import 'package:physio_therapy_clinic/features/backup/data/csv_import_service.dart';
import 'package:physio_therapy_clinic/features/backup/data/excel_backup_service.dart';
import 'package:physio_therapy_clinic/features/backup/data/excel_import_service.dart';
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
  group('ExcelImportService', () {
    final excelExportService = ExcelBackupService();
    final excelImportService = ExcelImportService();
    final csvImportService = CsvImportService();

    test('round-trips Prompt 2 exported .xlsx workbook with zero failed rows and ignores SalaryReport for import', () async {
      final snapshot = ClinicBackupSnapshot(
        patients: [
          {
            'patientId': 'PT-101',
            'fullName': 'Ahmed Khan',
            'phone': '03001234567',
            'age': 34,
            'gender': 'Male',
            'address': 'Clifton, Karachi',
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
            'nextRecommendation': 'Core exercises',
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
            'isDeleted': false,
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
            'metadata': {'sessionId': 'SE-101', 'count': 1},
          },
        ],
        reassignmentLogs: [
          {
            'reassignmentId': 'RA-101',
            'patientId': 'PT-101',
            'patientName': 'Ahmed Khan',
            'originalTherapistId': 'TH-1',
            'originalTherapistName': 'Dr. Sara',
            'temporaryTherapistId': 'TH-1',
            'temporaryTherapistName': 'Dr. Sara',
            'assignedById': 'AD-1',
            'assignedByName': 'Clinic Admin',
            'assignmentDate': DateTime(2026, 9, 13, 9, 0),
          },
        ],
      );

      final workbook = excelExportService.generateWorkbook(
        snapshot: snapshot,
        exportType: BackupExportType.allData,
      )!;

      final workbookPreview = excelImportService.buildWorkbookPreview(
        fileName: workbook.fileName,
        bytes: workbook.bytes,
        existingIds: const ExistingClinicIds({}),
        csvImportService: csvImportService,
      );

      expect(workbookPreview.hasSalaryReportSheet, isTrue);
      expect(
        workbookPreview.sheetPreviews.map((p) => p.selectedCollection).toList(),
        equals([
          ImportCollectionType.patients,
          ImportCollectionType.users,
          ImportCollectionType.sessions,
          ImportCollectionType.massageChairBills,
          ImportCollectionType.activityLogs,
          ImportCollectionType.reassignmentLogs,
        ]),
      );

      for (final sheetPreview in workbookPreview.sheetPreviews) {
        expect(sheetPreview.invalidCount, equals(0), reason: '${sheetPreview.fileName} had invalid rows');
        expect(sheetPreview.newCount, greaterThan(0));
      }

      // Check restored types on Patients & ActivityLogs
      final patientData = workbookPreview.sheetPreviews.first.newRows.first.data;
      expect(patientData['patientId'], equals('PT-101'));
      expect(patientData['phone'], equals('03001234567'));
      expect(patientData['age'], equals(34));
      expect(patientData['registrationDate'], isA<Timestamp>());
      expect(patientData['isFeeWaiver'], equals(false));
      expect(patientData.containsKey('notes'), isFalse);

      final logsPreview = workbookPreview.sheetPreviews
          .firstWhere((p) => p.selectedCollection == ImportCollectionType.activityLogs);
      expect(
        logsPreview.newRows.first.data['metadata'],
        equals({'sessionId': 'SE-101', 'count': 1}),
      );

      final result = await csvImportService.executeImport(
        previews: workbookPreview.sheetPreviews,
        updateExisting: false,
      );

      expect(result.failedCount, equals(0));
      expect(result.skippedCount, equals(0));
      expect(result.addedCount, equals(7)); // 1 patient + 2 users + 1 session + 1 bill + 1 log + 1 reassignment
    });

    test('skips existing IDs by default, flags invalid edited rows, and updates only when confirmed', () async {
      final excel = Excel.createExcel();
      excel.rename(excel.getDefaultSheet() ?? 'Sheet1', 'Patients');
      final sheet = excel['Patients'];
      sheet.appendRow([
        TextCellValue('patientId'),
        TextCellValue('fullName'),
        TextCellValue('registrationDate'),
      ]);
      sheet.appendRow([
        TextCellValue('PT-NEW'),
        TextCellValue('New Patient'),
        TextCellValue('2026-09-10T09:00:00.000Z'),
      ]);
      sheet.appendRow([
        TextCellValue('PT-EXIST'),
        TextCellValue('Existing Patient'),
        TextCellValue('2026-09-10T09:00:00.000Z'),
      ]);
      sheet.appendRow([
        TextCellValue('PT-BAD'),
        TextCellValue('Bad Date Patient'),
        TextCellValue('not-a-valid-date'),
      ]);

      final bytes = excel.encode()!;
      final preview = excelImportService.buildWorkbookPreview(
        fileName: 'edited.xlsx',
        bytes: Uint8List.fromList(bytes),
        existingIds: const ExistingClinicIds({
          ImportCollectionType.patients: {'PT-EXIST'},
        }),
        csvImportService: csvImportService,
      );

      expect(preview.sheetPreviews.length, equals(1));
      final p = preview.sheetPreviews.first;
      expect(p.newCount, equals(1));
      expect(p.existingCount, equals(1));
      expect(p.invalidCount, equals(1));
      expect(p.invalidRows.first.rowNumber, equals(4));

      final skipResult = await csvImportService.executeImport(
        previews: preview.sheetPreviews,
        updateExisting: false,
      );
      expect(skipResult.addedCount, equals(1));
      expect(skipResult.updatedCount, equals(0));
      expect(skipResult.skippedCount, equals(1));
      expect(skipResult.failedCount, equals(1));

      final updateResult = await csvImportService.executeImport(
        previews: preview.sheetPreviews,
        updateExisting: true,
      );
      expect(updateResult.addedCount, equals(1));
      expect(updateResult.updatedCount, equals(1));
      expect(updateResult.skippedCount, equals(0));
      expect(updateResult.failedCount, equals(1));
    });

    test('imports externally-created openpyxl/Excel .xlsx with /xl/ rels, missing border tags, empty cells, header-only sheets, and SalaryReport', () async {
      // Build a raw .xlsx archive mimicking openpyxl (leading /xl/ relationship targets,
      // minimal styles without <diagonal/>, 2 Patients rows with empty cells,
      // header-only Sessions/Staff sheets, and a SalaryReport sheet).
      final archive = Archive();
      void addXml(String path, String xml) {
        final bytes = utf8.encode(xml);
        archive.addFile(ArchiveFile(path, bytes.length, bytes));
      }

      addXml('[Content_Types].xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
  <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/worksheets/sheet3.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
</Types>''');

      addXml('_rels/.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>''');

      addXml('xl/workbook.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
    <sheet name="Patients" sheetId="1" r:id="rId1"/>
    <sheet name="Sessions" sheetId="2" r:id="rId2"/>
    <sheet name="SalaryReport" sheetId="3" r:id="rId3"/>
  </sheets>
</workbook>''');

      // Leading /xl/ targets as produced by openpyxl
      addXml('xl/_rels/workbook.xml.rels', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="/xl/worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="/xl/worksheets/sheet2.xml"/>
  <Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="/xl/worksheets/sheet3.xml"/>
  <Relationship Id="rId4" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="/xl/styles.xml"/>
</Relationships>''');

      // Minimal styles.xml without <diagonal/> inside <border>
      addXml('xl/styles.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts>
  <fills count="1"><fill><patternFill patternType="none"/></fill></fills>
  <borders count="1"><border><left/><right/><top/><bottom/></border></borders>
  <cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellXfs>
</styleSheet>''');

      // Patients: header + 2 rows with some empty cells
      addXml('xl/worksheets/sheet1.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
    <row r="1">
      <c r="A1" t="inlineStr"><is><t>patientId</t></is></c>
      <c r="B1" t="inlineStr"><is><t>fullName</t></is></c>
      <c r="C1" t="inlineStr"><is><t>phone</t></is></c>
      <c r="D1" t="inlineStr"><is><t>notes</t></is></c>
      <c r="E1" t="inlineStr"><is><t>registrationDate</t></is></c>
    </row>
    <row r="2">
      <c r="A2" t="inlineStr"><is><t>PT-EXT-1</t></is></c>
      <c r="B2" t="inlineStr"><is><t>External Patient 1</t></is></c>
      <c r="E2" t="inlineStr"><is><t>2026-09-15T10:00:00.000Z</t></is></c>
    </row>
    <row r="3">
      <c r="A3" t="inlineStr"><is><t>PT-EXT-2</t></is></c>
      <c r="B3" t="inlineStr"><is><t>External Patient 2</t></is></c>
      <c r="C3" t="inlineStr"><is><t>03001112233</t></is></c>
      <c r="E3" t="inlineStr"><is><t>2026-09-16T11:30:00.000Z</t></is></c>
    </row>
  </sheetData>
</worksheet>''');

      // Sessions: header-only
      addXml('xl/worksheets/sheet2.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
    <row r="1">
      <c r="A1" t="inlineStr"><is><t>sessionId</t></is></c>
      <c r="B1" t="inlineStr"><is><t>patientId</t></is></c>
    </row>
  </sheetData>
</worksheet>''');

      // SalaryReport: header + 1 row (read-only, must not be imported)
      addXml('xl/worksheets/sheet3.xml', '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
    <row r="1">
      <c r="A1" t="inlineStr"><is><t>userId</t></is></c>
      <c r="B1" t="inlineStr"><is><t>calculatedSalary</t></is></c>
    </row>
    <row r="2">
      <c r="A2" t="inlineStr"><is><t>TH-1</t></is></c>
      <c r="B2" t="n"><v>9999</v></c>
    </row>
  </sheetData>
</worksheet>''');

      final rawBytes = Uint8List.fromList(ZipEncoder().encode(archive));
      final preview = excelImportService.buildWorkbookPreview(
        fileName: 'external_client_edit.xlsx',
        bytes: rawBytes,
        existingIds: const ExistingClinicIds({}),
        csvImportService: csvImportService,
      );

      expect(preview.hasSalaryReportSheet, isTrue);
      expect(preview.sheetPreviews.length, equals(2)); // Patients + Sessions

      final patientsPreview = preview.sheetPreviews.firstWhere(
        (s) => s.selectedCollection == ImportCollectionType.patients,
      );
      expect(patientsPreview.newCount, equals(2));
      expect(patientsPreview.existingCount, equals(0));
      expect(patientsPreview.invalidCount, equals(0));

      // Empty cells omitted from restored data
      final firstRowData = patientsPreview.newRows.first.data;
      expect(firstRowData['patientId'], equals('PT-EXT-1'));
      expect(firstRowData.containsKey('phone'), isFalse);
      expect(firstRowData.containsKey('notes'), isFalse);

      final sessionsPreview = preview.sheetPreviews.firstWhere(
        (s) => s.selectedCollection == ImportCollectionType.sessions,
      );
      expect(sessionsPreview.totalRows, equals(0));
      expect(sessionsPreview.invalidCount, equals(0));
    });
  });

  group('AdminCsvBackupButtons Excel Import visibility', () {
    testWidgets('Admin sees Import / Restore (Excel .xlsx) and Therapist does not', (tester) async {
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
      expect(find.text('Import / Restore (Excel .xlsx)'), findsOneWidget);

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
      expect(find.text('Import / Restore (Excel .xlsx)'), findsNothing);
    });
  });
}
