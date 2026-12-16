import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/csv_import_service.dart';
import '../data/excel_import_service.dart';

enum ImportFileMode {
  csv('CSV', ['csv']),
  xlsx('Excel (.xlsx)', ['xlsx']);

  final String label;
  final List<String> allowedExtensions;
  const ImportFileMode(this.label, this.allowedExtensions);
}

final csvImportServiceProvider = Provider<CsvImportService>((ref) {
  return CsvImportService();
});

final excelImportServiceProvider = Provider<ExcelImportService>((ref) {
  return ExcelImportService();
});

class PickedCsvFile {
  final String fileName;
  final Uint8List bytes;
  final ImportCollectionType? overrideCollection;

  const PickedCsvFile({
    required this.fileName,
    required this.bytes,
    this.overrideCollection,
  });

  PickedCsvFile copyWith({ImportCollectionType? overrideCollection}) {
    return PickedCsvFile(
      fileName: fileName,
      bytes: bytes,
      overrideCollection: overrideCollection ?? this.overrideCollection,
    );
  }
}

class CsvImportState {
  final bool isLoadingPreview;
  final bool isImporting;
  final ImportFileMode mode;
  final List<PickedCsvFile> pickedFiles;
  final String? excelFileName;
  final Uint8List? excelBytes;
  final Map<String, ImportCollectionType> excelOverrides;
  final bool hasSalaryReportSheet;
  final ExistingClinicIds? existingIds;
  final List<CsvFilePreview> previews;
  final bool updateExisting;
  final CsvImportResult? result;
  final String? error;

  const CsvImportState({
    this.isLoadingPreview = false,
    this.isImporting = false,
    this.mode = ImportFileMode.csv,
    this.pickedFiles = const [],
    this.excelFileName,
    this.excelBytes,
    this.excelOverrides = const {},
    this.hasSalaryReportSheet = false,
    this.existingIds,
    this.previews = const [],
    this.updateExisting = false,
    this.result,
    this.error,
  });

  CsvImportState copyWith({
    bool? isLoadingPreview,
    bool? isImporting,
    ImportFileMode? mode,
    List<PickedCsvFile>? pickedFiles,
    String? excelFileName,
    Uint8List? excelBytes,
    Map<String, ImportCollectionType>? excelOverrides,
    bool? hasSalaryReportSheet,
    ExistingClinicIds? existingIds,
    List<CsvFilePreview>? previews,
    bool? updateExisting,
    CsvImportResult? result,
    bool clearResult = false,
    String? error,
    bool clearError = false,
  }) {
    return CsvImportState(
      isLoadingPreview: isLoadingPreview ?? this.isLoadingPreview,
      isImporting: isImporting ?? this.isImporting,
      mode: mode ?? this.mode,
      pickedFiles: pickedFiles ?? this.pickedFiles,
      excelFileName: excelFileName ?? this.excelFileName,
      excelBytes: excelBytes ?? this.excelBytes,
      excelOverrides: excelOverrides ?? this.excelOverrides,
      hasSalaryReportSheet: hasSalaryReportSheet ?? this.hasSalaryReportSheet,
      existingIds: existingIds ?? this.existingIds,
      previews: previews ?? this.previews,
      updateExisting: updateExisting ?? this.updateExisting,
      result: clearResult ? null : (result ?? this.result),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class CsvImportController extends StateNotifier<CsvImportState> {
  final Ref _ref;

  CsvImportController(this._ref) : super(const CsvImportState());

  bool get _isAdmin {
    final authState = _ref.read(authProvider);
    return authState.isAuthenticated &&
        authState.role.trim().toLowerCase() == 'admin';
  }

  void reset({ImportFileMode mode = ImportFileMode.csv}) {
    state = CsvImportState(mode: mode);
  }

  void setUpdateExisting(bool value) {
    state = state.copyWith(updateExisting: value);
  }

  Future<void> loadExcelFile({
    required String fileName,
    required Uint8List bytes,
  }) async {
    if (!_isAdmin) {
      state = state.copyWith(
        error: 'Only administrators can import clinic backup data.',
      );
      return;
    }

    state = state.copyWith(
      isLoadingPreview: true,
      mode: ImportFileMode.xlsx,
      excelFileName: fileName,
      excelBytes: bytes,
      excelOverrides: const {},
      hasSalaryReportSheet: false,
      clearResult: true,
      clearError: true,
    );

    try {
      final csvService = _ref.read(csvImportServiceProvider);
      final excelService = _ref.read(excelImportServiceProvider);
      final existingIds = await csvService.fetchExistingClinicIds();

      final workbookPreview = excelService.buildWorkbookPreview(
        fileName: fileName,
        bytes: bytes,
        existingIds: existingIds,
        csvImportService: csvService,
      );

      state = state.copyWith(
        isLoadingPreview: false,
        existingIds: existingIds,
        previews: workbookPreview.sheetPreviews,
        hasSalaryReportSheet: workbookPreview.hasSalaryReportSheet,
      );
    } catch (e) {
      state = state.copyWith(
        isLoadingPreview: false,
        error: 'Failed to read existing clinic records for preview: $e',
      );
    }
  }

  Future<void> loadFiles(List<PickedCsvFile> files) async {
    if (!_isAdmin) {
      state = state.copyWith(
        error: 'Only administrators can import clinic backup data.',
      );
      return;
    }
    if (files.isEmpty) return;

    state = state.copyWith(
      isLoadingPreview: true,
      pickedFiles: files,
      clearResult: true,
      clearError: true,
    );

    try {
      final service = _ref.read(csvImportServiceProvider);
      final existingIds = await service.fetchExistingClinicIds();
      final previews = _buildOrderedPreviews(
        service: service,
        files: files,
        existingIds: existingIds,
      );

      state = state.copyWith(
        isLoadingPreview: false,
        existingIds: existingIds,
        previews: previews,
      );
    } catch (e) {
      state = state.copyWith(
        isLoadingPreview: false,
        error: 'Failed to read existing clinic records for preview: $e',
      );
    }
  }

  void changeCollectionForFile(String fileName, ImportCollectionType newType) {
    final existingIds = state.existingIds;
    if (existingIds == null) return;

    if (state.mode == ImportFileMode.xlsx) {
      final excelBytes = state.excelBytes;
      final excelFileName = state.excelFileName;
      if (excelBytes == null || excelFileName == null) return;

      final updatedOverrides = Map<String, ImportCollectionType>.from(state.excelOverrides)
        ..[fileName] = newType;
      final csvService = _ref.read(csvImportServiceProvider);
      final excelService = _ref.read(excelImportServiceProvider);
      final workbookPreview = excelService.buildWorkbookPreview(
        fileName: excelFileName,
        bytes: excelBytes,
        existingIds: existingIds,
        csvImportService: csvService,
        collectionOverrides: updatedOverrides,
      );

      state = state.copyWith(
        excelOverrides: updatedOverrides,
        previews: workbookPreview.sheetPreviews,
        hasSalaryReportSheet: workbookPreview.hasSalaryReportSheet,
        clearError: true,
      );
      return;
    }

    final index = state.pickedFiles.indexWhere((f) => f.fileName == fileName);
    if (index == -1) return;

    final updatedFiles = List<PickedCsvFile>.from(state.pickedFiles);
    updatedFiles[index] = updatedFiles[index].copyWith(overrideCollection: newType);

    final service = _ref.read(csvImportServiceProvider);
    final previews = _buildOrderedPreviews(
      service: service,
      files: updatedFiles,
      existingIds: existingIds,
    );

    state = state.copyWith(
      pickedFiles: updatedFiles,
      previews: previews,
      clearError: true,
    );
  }

  Future<void> confirmImport() async {
    if (!_isAdmin) {
      state = state.copyWith(
        error: 'Only administrators can import clinic backup data.',
      );
      return;
    }
    if (state.isImporting || state.previews.isEmpty) return;

    state = state.copyWith(isImporting: true, clearError: true);
    try {
      final service = _ref.read(csvImportServiceProvider);
      final result = await service.executeImport(
        previews: state.previews,
        updateExisting: state.updateExisting,
      );
      state = state.copyWith(isImporting: false, result: result);
    } catch (e) {
      state = state.copyWith(
        isImporting: false,
        error: 'Import failed: $e',
      );
    }
  }

  static List<CsvFilePreview> _buildOrderedPreviews({
    required CsvImportService service,
    required List<PickedCsvFile> files,
    required ExistingClinicIds existingIds,
  }) {
    // Pass 1: gather patientIds & userIds from queued files so Sessions and
    // Massage chair bills in the same restore batch are not flagged as orphans.
    final queuedPatientIds = <String>{};
    final queuedUserIds = <String>{};

    for (final file in files) {
      ImportCollectionType? type = file.overrideCollection;
      if (type == null) {
        try {
          final decoded = CsvImportService.decodeCsvBytes(file.bytes);
          if (decoded.isNotEmpty) {
            type = CsvImportService.detectCollectionFromHeaders(decoded.first);
          }
        } catch (_) {}
      }
      if (type == ImportCollectionType.patients) {
        queuedPatientIds.addAll(
          CsvImportService.extractIdsFromCsv(
            bytes: file.bytes,
            collectionType: ImportCollectionType.patients,
          ),
        );
      } else if (type == ImportCollectionType.users) {
        queuedUserIds.addAll(
          CsvImportService.extractIdsFromCsv(
            bytes: file.bytes,
            collectionType: ImportCollectionType.users,
          ),
        );
      }
    }

    // Pass 2: validate each file and sort in dependency order.
    final previews = files.map((file) {
      return service.buildFilePreview(
        fileName: file.fileName,
        bytes: file.bytes,
        existingIds: existingIds,
        overrideCollection: file.overrideCollection,
        queuedPatientIds: queuedPatientIds,
        queuedUserIds: queuedUserIds,
      );
    }).toList();

    previews.sort((a, b) {
      final orderA = a.selectedCollection?.importOrder ?? 99;
      final orderB = b.selectedCollection?.importOrder ?? 99;
      return orderA.compareTo(orderB);
    });

    return previews;
  }
}

final csvImportControllerProvider =
    StateNotifierProvider<CsvImportController, CsvImportState>((ref) {
  return CsvImportController(ref);
});
