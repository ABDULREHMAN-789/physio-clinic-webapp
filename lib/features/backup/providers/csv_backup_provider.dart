import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/activity_log_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/utils/web_file_download.dart';
import '../../auth/providers/auth_provider.dart';
import '../../staff/providers/staff_provider.dart';
import '../data/csv_backup_service.dart';
import '../data/excel_backup_service.dart';
import '../data/pdf_backup_service.dart';

enum BackupExportFormat {
  csv('CSV'),
  xlsx('Excel (.xlsx)'),
  pdf('PDF Report');

  final String label;
  const BackupExportFormat(this.label);
}

final csvBackupServiceProvider = Provider<CsvBackupService>((ref) {
  return CsvBackupService();
});

final excelBackupServiceProvider = Provider<ExcelBackupService>((ref) {
  return ExcelBackupService();
});

final pdfBackupServiceProvider = Provider<PdfBackupService>((ref) {
  return PdfBackupService();
});

class CsvBackupState {
  final bool isExporting;

  const CsvBackupState({this.isExporting = false});

  CsvBackupState copyWith({bool? isExporting}) {
    return CsvBackupState(isExporting: isExporting ?? this.isExporting);
  }
}

class CsvExportOutcome {
  final bool isAuthorized;
  final bool isEmpty;
  final int fileCount;
  final List<String> fileNames;
  final String? error;

  const CsvExportOutcome({
    required this.isAuthorized,
    required this.isEmpty,
    required this.fileCount,
    required this.fileNames,
    this.error,
  });
}

class CsvBackupController extends StateNotifier<CsvBackupState> {
  final Ref _ref;

  CsvBackupController(this._ref) : super(const CsvBackupState());

  Future<CsvExportOutcome> exportBackup({
    required BackupExportType exportType,
    BackupExportFormat format = BackupExportFormat.csv,
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    final authState = _ref.read(authProvider);
    final isAdmin = authState.isAuthenticated &&
        authState.role.trim().toLowerCase() == 'admin';

    if (!isAdmin) {
      return const CsvExportOutcome(
        isAuthorized: false,
        isEmpty: false,
        fileCount: 0,
        fileNames: [],
        error: 'Only administrators can export clinic backup data.',
      );
    }

    if (state.isExporting) {
      return const CsvExportOutcome(
        isAuthorized: true,
        isEmpty: false,
        fileCount: 0,
        fileNames: [],
        error: 'An export is already in progress.',
      );
    }

    state = state.copyWith(isExporting: true);
    try {
      final service = _ref.read(csvBackupServiceProvider);
      final firestoreService = _ref.read(firestoreServiceProvider);
      final activityLogService = _ref.read(activityLogServiceProvider);
      final fallbackStaff = _ref.read(staffProvider).valueOrNull ?? [];

      final snapshot = await service.fetchClinicSnapshot(
        firestoreService: firestoreService,
        activityLogService: activityLogService,
        fallbackStaff: fallbackStaff,
        exportType: exportType,
        currentUser: authState.userModel,
      );

      if (format == BackupExportFormat.xlsx) {
        final excelService = _ref.read(excelBackupServiceProvider);
        final workbook = excelService.generateWorkbook(
          snapshot: snapshot,
          exportType: exportType,
          fromDate: fromDate,
          toDate: toDate,
        );

        if (workbook == null) {
          return const CsvExportOutcome(
            isAuthorized: true,
            isEmpty: true,
            fileCount: 0,
            fileNames: [],
          );
        }

        await triggerBrowserFileDownload(
          bytes: workbook.bytes,
          fileName: workbook.fileName,
          mimeType: ExcelBackupService.xlsxMimeType,
        );

        return CsvExportOutcome(
          isAuthorized: true,
          isEmpty: false,
          fileCount: 1,
          fileNames: [workbook.fileName],
        );
      }

      if (format == BackupExportFormat.pdf) {
        final pdfService = _ref.read(pdfBackupServiceProvider);
        final pdfReport = await pdfService.generateReport(
          snapshot: snapshot,
          exportType: exportType,
          fromDate: fromDate,
          toDate: toDate,
        );

        if (pdfReport == null) {
          return const CsvExportOutcome(
            isAuthorized: true,
            isEmpty: true,
            fileCount: 0,
            fileNames: [],
          );
        }

        await triggerBrowserFileDownload(
          bytes: pdfReport.bytes,
          fileName: pdfReport.fileName,
          mimeType: PdfBackupService.pdfMimeType,
        );

        return CsvExportOutcome(
          isAuthorized: true,
          isEmpty: false,
          fileCount: 1,
          fileNames: [pdfReport.fileName],
        );
      }

      final result = service.generateExportFiles(
        snapshot: snapshot,
        exportType: exportType,
        fromDate: fromDate,
        toDate: toDate,
      );

      if (result.isEmpty) {
        return const CsvExportOutcome(
          isAuthorized: true,
          isEmpty: true,
          fileCount: 0,
          fileNames: [],
        );
      }

      final downloadedNames = <String>[];
      for (var i = 0; i < result.files.length; i++) {
        final file = result.files[i];
        await triggerBrowserFileDownload(
          bytes: file.bytes,
          fileName: file.fileName,
          mimeType: 'text/csv;charset=utf-8',
        );
        downloadedNames.add(file.fileName);

        // Stagger consecutive downloads so browsers don't coalesce or drop files.
        if (i < result.files.length - 1) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
      }

      return CsvExportOutcome(
        isAuthorized: true,
        isEmpty: false,
        fileCount: downloadedNames.length,
        fileNames: downloadedNames,
      );
    } on BackupFetchException catch (e) {
      return CsvExportOutcome(
        isAuthorized: true,
        isEmpty: false,
        fileCount: 0,
        fileNames: const [],
        error: e.toString(),
      );
    } catch (e) {
      return CsvExportOutcome(
        isAuthorized: true,
        isEmpty: false,
        fileCount: 0,
        fileNames: const [],
        error: 'Failed to export backup: $e',
      );
    } finally {
      state = state.copyWith(isExporting: false);
    }
  }
}

final csvBackupControllerProvider =
    StateNotifierProvider<CsvBackupController, CsvBackupState>((ref) {
  return CsvBackupController(ref);
});
