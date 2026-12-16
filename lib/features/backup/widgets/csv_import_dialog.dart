import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_sizes.dart';
import '../../../core/constants/app_strings.dart';
import '../data/csv_import_service.dart';
import '../providers/csv_import_provider.dart';

/// Admin-only CSV / Excel (.xlsx) Import & Restore dialog with preview,
/// validation, orphan detection, double-confirmation for updates, and result summary.
class CsvImportDialog extends ConsumerStatefulWidget {
  final ImportFileMode initialMode;

  const CsvImportDialog({
    super.key,
    this.initialMode = ImportFileMode.csv,
  });

  @override
  ConsumerState<CsvImportDialog> createState() => _CsvImportDialogState();
}

class _CsvImportDialogState extends ConsumerState<CsvImportDialog> {
  Future<void> _pickFiles() async {
    final mode = ref.read(csvImportControllerProvider).mode;
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: mode.allowedExtensions,
    );

    if (files.isEmpty) return;

    if (mode == ImportFileMode.xlsx) {
      final file = files.first;
      final bytes = await file.readAsBytes();
      if (bytes.isNotEmpty) {
        await ref.read(csvImportControllerProvider.notifier).loadExcelFile(
              fileName: file.name,
              bytes: bytes,
            );
      }
      return;
    }

    final picked = <PickedCsvFile>[];
    for (final file in files) {
      final bytes = await file.readAsBytes();
      if (bytes.isNotEmpty) {
        picked.add(
          PickedCsvFile(
            fileName: file.name,
            bytes: bytes,
          ),
        );
      }
    }

    if (picked.isNotEmpty) {
      await ref.read(csvImportControllerProvider.notifier).loadFiles(picked);
    }
  }

  Future<void> _handleConfirmImport(CsvImportState state) async {
    final totalExisting = state.previews.fold<int>(
      0,
      (sum, p) => sum + p.existingCount,
    );

    if (state.updateExisting && totalExisting > 0) {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSizes.radiusMedium),
          ),
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: AppColors.warning, size: 24),
              AppSizes.w8,
              Text(
                'Confirm Update Existing Records',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          content: Text(
            'You selected "Update existing records". This will overwrite matching fields on $totalExisting existing Firestore record(s) with the same ID.\n\nNo records will be deleted. Are you sure you want to proceed?',
            style: const TextStyle(fontSize: 13, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.warning,
                foregroundColor: Colors.white,
              ),
              child: const Text('Yes, Update & Import'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    await ref.read(csvImportControllerProvider.notifier).confirmImport();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(csvImportControllerProvider);
    final notifier = ref.read(csvImportControllerProvider.notifier);

    final hasPreviews = state.previews.isNotEmpty;
    final hasStaffImport = state.previews.any(
      (p) => p.selectedCollection == ImportCollectionType.users,
    );
    final totalWritable = state.previews.fold<int>(
      0,
      (sum, p) =>
          sum + p.newCount + (state.updateExisting ? p.existingCount : 0),
    );
    final totalExisting = state.previews.fold<int>(
      0,
      (sum, p) => sum + p.existingCount,
    );

    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSizes.radiusLarge),
      ),
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      title: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(AppSizes.p8),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.restore_page_rounded,
                  color: AppColors.primary,
                  size: 22,
                ),
              ),
              AppSizes.w12,
              Text(
                state.mode == ImportFileMode.xlsx
                    ? 'Import / Restore Clinic Backup (Excel .xlsx)'
                    : 'Import / Restore Clinic Backup (CSV)',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 20),
            onPressed: state.isImporting
                ? null
                : () {
                    notifier.reset();
                    Navigator.of(context).pop();
                  },
            splashRadius: 18,
          ),
        ],
      ),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                state.mode == ImportFileMode.xlsx
                    ? 'Upload an exported .xlsx backup workbook. Nothing is written to Firestore until you review each sheet preview and click "Confirm Import". Existing data is never deleted.'
                    : 'Upload one or more exported CSV backup files. Nothing is written to Firestore until you review the preview and click "Confirm Import". Existing data is never deleted.',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
              AppSizes.h16,

              if (state.result == null) ...[
                Row(
                  children: [
                    ElevatedButton.icon(
                      onPressed: state.isLoadingPreview || state.isImporting
                          ? null
                          : _pickFiles,
                      icon: const Icon(Icons.upload_file_rounded, size: 18),
                      label: Text(
                        state.mode == ImportFileMode.xlsx
                            ? (hasPreviews
                                ? 'Choose Different Excel (.xlsx)'
                                : 'Select Excel (.xlsx) File')
                            : (hasPreviews
                                ? 'Choose Different CSV File(s)'
                                : 'Select CSV File(s)'),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: state.mode == ImportFileMode.xlsx
                            ? AppColors.success
                            : AppColors.primary,
                        foregroundColor: Colors.white,
                      ),
                    ),
                    if (hasPreviews) ...[
                      AppSizes.w12,
                      Text(
                        state.mode == ImportFileMode.xlsx
                            ? '${state.excelFileName ?? 'Workbook'} (${state.previews.length} sheet(s))'
                            : '${state.previews.length} file(s) loaded',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ],

              if (state.isLoadingPreview) ...[
                AppSizes.h24,
                const Center(
                  child: Column(
                    children: [
                      CircularProgressIndicator(color: AppColors.primary),
                      AppSizes.h12,
                      Text(
                        'Validating CSV rows against current clinic records...',
                        style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],

              if (state.error != null) ...[
                AppSizes.h16,
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSizes.p12),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                    border: Border.all(
                      color: AppColors.error.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    state.error!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],

              // Preview Section
              if (state.result == null &&
                  !state.isLoadingPreview &&
                  hasPreviews) ...[
                AppSizes.h16,
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSizes.p12),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.35),
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.local_hospital_rounded, size: 18, color: AppColors.primaryDark),
                      AppSizes.w8,
                      Expanded(
                        child: Text(
                          'Target Clinic: ${AppStrings.appName} — verify this matches your backup before confirming.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.primaryDark,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                AppSizes.h12,
                if (state.previews.length > 1) ...[
                  Container(
                    padding: const EdgeInsets.all(AppSizes.p12),
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.sort_rounded, size: 16, color: AppColors.primaryDark),
                        AppSizes.w8,
                        Expanded(
                          child: Text(
                            'Restore order: Patients & Staff first -> Sessions -> Massage chair bills -> Activity & Reassignment logs.',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.primaryDark,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  AppSizes.h12,
                ],

                if (state.hasSalaryReportSheet) ...[
                  Container(
                    padding: const EdgeInsets.all(AppSizes.p12),
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.calculate_outlined, size: 16, color: AppColors.primaryDark),
                        AppSizes.w8,
                        Expanded(
                          child: Text(
                            'SalaryReport sheet is read-only for reference — salary numbers are not imported and are always recalculated from Paid sessions.',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.primaryDark,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  AppSizes.h12,
                ],

                if (hasStaffImport) ...[
                  Container(
                    padding: const EdgeInsets.all(AppSizes.p12),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                      border: Border.all(
                        color: AppColors.warning.withValues(alpha: 0.5),
                      ),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline_rounded, size: 18, color: AppColors.warning),
                        AppSizes.w8,
                        Expanded(
                          child: Text(
                            CsvImportService.staffPasswordNote,
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  AppSizes.h12,
                ],

                ...state.previews.map(
                  (preview) => _buildFilePreviewCard(preview, notifier, state.isImporting),
                ),

                if (totalExisting > 0) ...[
                  AppSizes.h12,
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSizes.p12,
                      vertical: AppSizes.p8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: CheckboxListTile(
                      value: state.updateExisting,
                      onChanged: state.isImporting
                          ? null
                          : (val) => notifier.setUpdateExisting(val ?? false),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text(
                        'Update existing records (overwrite matching IDs)',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        state.updateExisting
                            ? 'A second confirmation will appear before updating $totalExisting existing record(s).'
                            : 'By default, existing IDs ($totalExisting) are skipped safely.',
                        style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                      ),
                    ),
                  ),
                ],
              ],

              // Import Result Section
              if (state.result != null) ...[
                AppSizes.h16,
                _buildResultView(state.result!),
              ],
            ],
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
      actions: [
        if (state.result != null)
          ElevatedButton(
            onPressed: () {
              notifier.reset();
              Navigator.of(context).pop();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Done'),
          )
        else ...[
          TextButton(
            onPressed: state.isImporting
                ? null
                : () {
                    notifier.reset();
                    Navigator.of(context).pop();
                  },
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ),
          if (hasPreviews)
            ElevatedButton.icon(
              onPressed: state.isImporting || state.isLoadingPreview || totalWritable == 0
                  ? null
                  : () => _handleConfirmImport(state),
              icon: state.isImporting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.check_circle_outline_rounded, size: 18),
              label: Text(
                state.isImporting
                    ? 'Importing...'
                    : 'Confirm Import ($totalWritable)',
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.success,
                foregroundColor: Colors.white,
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildFilePreviewCard(
    CsvFilePreview preview,
    CsvImportController notifier,
    bool isImporting,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSizes.p12),
      padding: const EdgeInsets.all(AppSizes.p16),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppSizes.radiusMedium),
        border: Border.all(
          color: preview.isSalaryReportRejected ? AppColors.error : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.description_outlined, size: 18, color: AppColors.primary),
              AppSizes.w8,
              Expanded(
                child: Text(
                  preview.fileName,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: AppColors.textPrimary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (!preview.isSalaryReportRejected) ...[
                AppSizes.w12,
                SizedBox(
                  width: 210,
                  child: DropdownButtonFormField<ImportCollectionType>(
                    initialValue: preview.selectedCollection,
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: 'Collection',
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    ),
                    items: ImportCollectionType.values.map((t) {
                      return DropdownMenuItem(
                        value: t,
                        child: Text(t.label, style: const TextStyle(fontSize: 12)),
                      );
                    }).toList(),
                    onChanged: isImporting
                        ? null
                        : (val) {
                            if (val != null) {
                              notifier.changeCollectionForFile(preview.fileName, val);
                            }
                          },
                  ),
                ),
              ],
            ],
          ),
          AppSizes.h12,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _statChip('Total: ${preview.totalRows}', AppColors.textSecondary),
              _statChip('New: ${preview.newCount}', AppColors.success),
              _statChip('Existing: ${preview.existingCount}', AppColors.warning),
              _statChip('Invalid: ${preview.invalidCount}', AppColors.error),
            ],
          ),
          if (preview.invalidRows.isNotEmpty) ...[
            AppSizes.h12,
            const Text(
              'Invalid / Flagged Rows (will be skipped):',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: AppColors.error,
              ),
            ),
            AppSizes.h4,
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 130),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: preview.invalidRows.length,
                itemBuilder: (context, idx) {
                  final issue = preview.invalidRows[idx];
                  final idPrefix =
                      issue.recordId.isNotEmpty ? ' (${issue.recordId})' : '';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      'Row ${issue.rowNumber}$idPrefix: ${issue.reason}',
                      style: const TextStyle(fontSize: 11, color: AppColors.error),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildResultView(CsvImportResult result) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSizes.p16),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppSizes.radiusMedium),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.task_alt_rounded, color: AppColors.success, size: 22),
              AppSizes.w8,
              Text(
                'Import Complete',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          AppSizes.h12,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _statChip('Added: ${result.addedCount}', AppColors.success),
              if (result.updatedCount > 0)
                _statChip('Updated: ${result.updatedCount}', AppColors.primary),
              _statChip(
                'Skipped (already existed): ${result.skippedCount}',
                AppColors.warning,
              ),
              _statChip('Failed: ${result.failedCount}', AppColors.error),
            ],
          ),
          if (result.importedCollections.isNotEmpty) ...[
            AppSizes.h12,
            Text(
              'Collections processed: ${result.importedCollections.join(', ')}',
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ],
          if (result.failedRows.isNotEmpty) ...[
            AppSizes.h12,
            const Text(
              'Failed Rows:',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: AppColors.error,
              ),
            ),
            AppSizes.h4,
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 160),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: result.failedRows.length,
                itemBuilder: (context, idx) {
                  final issue = result.failedRows[idx];
                  final idPrefix =
                      issue.recordId.isNotEmpty ? ' (${issue.recordId})' : '';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      'Row ${issue.rowNumber}$idPrefix: ${issue.reason}',
                      style: const TextStyle(fontSize: 11, color: AppColors.error),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _statChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    );
  }
}
