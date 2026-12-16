import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_sizes.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/csv_backup_service.dart';
import '../providers/csv_backup_provider.dart';
import '../providers/csv_import_provider.dart';
import 'csv_import_dialog.dart';

/// Admin-only backup action buttons placed on the Dashboard header.
class AdminCsvBackupButtons extends ConsumerWidget {
  const AdminCsvBackupButtons({super.key});

  Future<void> _handleDownloadAll(BuildContext context, WidgetRef ref) async {
    final outcome = await ref.read(csvBackupControllerProvider.notifier).exportBackup(
          exportType: BackupExportType.allData,
        );
    if (!context.mounted) return;

    if (outcome.error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(outcome.error!),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    if (outcome.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(CsvBackupService.emptyRangeMessage),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Downloaded ${outcome.fileCount} CSV backup file(s): ${outcome.fileNames.join(', ')}',
        ),
        backgroundColor: AppColors.success,
        duration: const Duration(seconds: 5),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authProvider);
    final isAdmin = authState.isAuthenticated &&
        authState.role.trim().toLowerCase() == 'admin';
    if (!isAdmin) return const SizedBox.shrink();

    final backupState = ref.watch(csvBackupControllerProvider);

    return Wrap(
      spacing: AppSizes.p8,
      runSpacing: AppSizes.p8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ElevatedButton.icon(
          onPressed: backupState.isExporting
              ? null
              : () {
                  showDialog<void>(
                    context: context,
                    builder: (_) => const CsvExportDialog(
                      initialFormat: BackupExportFormat.csv,
                    ),
                  );
                },
          icon: const Icon(Icons.download_rounded, size: 18),
          label: const Text('Download Full Backup (CSV)'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: AppSizes.p16, vertical: 12),
          ),
        ),
        ElevatedButton.icon(
          onPressed: backupState.isExporting
              ? null
              : () {
                  showDialog<void>(
                    context: context,
                    builder: (_) => const CsvExportDialog(
                      initialFormat: BackupExportFormat.xlsx,
                    ),
                  );
                },
          icon: const Icon(Icons.grid_on_rounded, size: 18),
          label: const Text('Download Full Backup (Excel .xlsx)'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.success,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: AppSizes.p16, vertical: 12),
          ),
        ),
        ElevatedButton.icon(
          onPressed: backupState.isExporting
              ? null
              : () {
                  showDialog<void>(
                    context: context,
                    builder: (_) => const CsvExportDialog(
                      initialFormat: BackupExportFormat.pdf,
                    ),
                  );
                },
          icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
          label: const Text('Download PDF Report'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.accent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: AppSizes.p16, vertical: 12),
          ),
        ),
        ElevatedButton.icon(
          onPressed: backupState.isExporting
              ? null
              : () {
                  ref
                      .read(csvImportControllerProvider.notifier)
                      .reset(mode: ImportFileMode.csv);
                  showDialog<void>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => const CsvImportDialog(
                      initialMode: ImportFileMode.csv,
                    ),
                  );
                },
          icon: const Icon(Icons.upload_file_rounded, size: 18),
          label: const Text('Import / Restore (CSV)'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.secondary,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: AppSizes.p16, vertical: 12),
          ),
        ),
        ElevatedButton.icon(
          onPressed: backupState.isExporting
              ? null
              : () {
                  ref
                      .read(csvImportControllerProvider.notifier)
                      .reset(mode: ImportFileMode.xlsx);
                  showDialog<void>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => const CsvImportDialog(
                      initialMode: ImportFileMode.xlsx,
                    ),
                  );
                },
          icon: const Icon(Icons.table_view_rounded, size: 18),
          label: const Text('Import / Restore (Excel .xlsx)'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primaryDark,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: AppSizes.p16, vertical: 12),
          ),
        ),
        OutlinedButton.icon(
          onPressed: backupState.isExporting
              ? null
              : () => _handleDownloadAll(context, ref),
          icon: backupState.isExporting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.cloud_download_outlined, size: 18),
          label: Text(backupState.isExporting ? 'Exporting...' : 'Download All'),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.primaryDark,
            side: const BorderSide(color: AppColors.primary, width: 1.2),
            padding: const EdgeInsets.symmetric(horizontal: AppSizes.p16, vertical: 12),
            backgroundColor: Colors.white,
          ),
        ),
      ],
    );
  }
}

/// Dialog letting the Admin select what collection/report to export, format (CSV / Excel), and an optional date range.
class CsvExportDialog extends ConsumerStatefulWidget {
  final BackupExportFormat initialFormat;

  const CsvExportDialog({
    super.key,
    this.initialFormat = BackupExportFormat.csv,
  });

  @override
  ConsumerState<CsvExportDialog> createState() => _CsvExportDialogState();
}

class _CsvExportDialogState extends ConsumerState<CsvExportDialog> {
  late BackupExportFormat _selectedFormat;
  BackupExportType _selectedType = BackupExportType.allData;
  bool _useDateFilter = false; // Default = All data, no date filter
  DateTime? _fromDate;
  DateTime? _toDate;
  String? _statusMessage;
  bool _isErrorStatus = false;

  @override
  void initState() {
    super.initState();
    _selectedFormat = widget.initialFormat;
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final now = DateTime.now();
    final initial = isFrom
        ? (_fromDate ?? _toDate ?? now)
        : (_toDate ?? _fromDate ?? now);

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2018),
      lastDate: DateTime(now.year + 5, 12, 31),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: AppColors.primary,
              onPrimary: Colors.white,
              onSurface: AppColors.textPrimary,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null && mounted) {
      setState(() {
        _statusMessage = null;
        if (isFrom) {
          _fromDate = picked;
        } else {
          _toDate = picked;
        }
      });
    }
  }

  Future<void> _startExport() async {
    if (_useDateFilter) {
      if (_fromDate == null && _toDate == null) {
        setState(() {
          _statusMessage = 'Please select at least a From Date or To Date, or switch to "All Data (No Date Filter)".';
          _isErrorStatus = true;
        });
        return;
      }
      if (_fromDate != null && _toDate != null) {
        final normalizedFrom = DateTime(_fromDate!.year, _fromDate!.month, _fromDate!.day);
        final normalizedTo = DateTime(_toDate!.year, _toDate!.month, _toDate!.day);
        if (normalizedFrom.isAfter(normalizedTo)) {
          setState(() {
            _statusMessage = 'From Date cannot be later than To Date.';
            _isErrorStatus = true;
          });
          return;
        }
      }
    }

    setState(() {
      _statusMessage = null;
      _isErrorStatus = false;
    });

    final outcome = await ref.read(csvBackupControllerProvider.notifier).exportBackup(
          exportType: _selectedType,
          format: _selectedFormat,
          fromDate: _useDateFilter ? _fromDate : null,
          toDate: _useDateFilter ? _toDate : null,
        );

    if (!mounted) return;

    if (outcome.error != null) {
      setState(() {
        _statusMessage = outcome.error;
        _isErrorStatus = true;
      });
      return;
    }

    if (outcome.isEmpty) {
      setState(() {
        _statusMessage = CsvBackupService.emptyRangeMessage;
        _isErrorStatus = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(CsvBackupService.emptyRangeMessage),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Downloaded ${outcome.fileCount} ${_selectedFormat.label} backup file(s): ${outcome.fileNames.join(', ')}',
        ),
        backgroundColor: AppColors.success,
        duration: const Duration(seconds: 5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final backupState = ref.watch(csvBackupControllerProvider);
    final dateFmt = DateFormat('dd MMM yyyy');

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSizes.radiusLarge)),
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
                child: const Icon(Icons.backup_rounded, color: AppColors.primary, size: 22),
              ),
              AppSizes.w12,
              Text(
                _selectedFormat == BackupExportFormat.xlsx
                    ? 'Export Clinic Backup (Excel .xlsx)'
                    : _selectedFormat == BackupExportFormat.pdf
                        ? 'Export Full Data Backup Report (PDF)'
                        : 'Export Clinic Backup (CSV)',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
              ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 20),
            onPressed: backupState.isExporting ? null : () => Navigator.of(context).pop(),
            splashRadius: 18,
          ),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _selectedFormat == BackupExportFormat.xlsx
                    ? 'Download an Excel (.xlsx) workbook with one sheet per collection for this clinic. Read-only — no existing records are altered.'
                    : _selectedFormat == BackupExportFormat.pdf
                        ? 'Download a printable multi-page PDF backup report for clinic records. Read-only — use CSV or Excel (.xlsx) for restore.'
                        : 'Download Excel-ready UTF-8 CSV files for this clinic. Read-only — no existing records are altered.',
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.4),
              ),
              AppSizes.h20,

              // Format selector
              const Text(
                'Format',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
              ),
              AppSizes.h8,
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(AppSizes.radiusMedium),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: BackupExportFormat.values.map((fmt) {
                    final isSelected = _selectedFormat == fmt;
                    return Expanded(
                      child: InkWell(
                        onTap: backupState.isExporting
                            ? null
                            : () => setState(() {
                                  _selectedFormat = fmt;
                                  _statusMessage = null;
                                }),
                        borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                          decoration: BoxDecoration(
                            color: isSelected ? Colors.white : Colors.transparent,
                            borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                            boxShadow: isSelected
                                ? [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.05),
                                      blurRadius: 4,
                                      offset: const Offset(0, 1),
                                    ),
                                  ]
                                : null,
                          ),
                          child: Text(
                            fmt.label,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                              color: isSelected ? AppColors.primaryDark : AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
              AppSizes.h20,

              // 1. What to export
              const Text(
                '1. What to Export',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
              ),
              AppSizes.h8,
              DropdownButtonFormField<BackupExportType>(
                initialValue: _selectedType,
                isExpanded: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.table_chart_outlined, size: 20, color: AppColors.primary),
                ),
                items: BackupExportType.values.map((type) {
                  return DropdownMenuItem<BackupExportType>(
                    value: type,
                    child: Text(type.label),
                  );
                }).toList(),
                onChanged: backupState.isExporting
                    ? null
                    : (val) {
                        if (val != null) {
                          setState(() {
                            _selectedType = val;
                            _statusMessage = null;
                          });
                        }
                      },
              ),
              if (_selectedType == BackupExportType.allData) ...[
                AppSizes.h8,
                Container(
                  padding: const EdgeInsets.all(AppSizes.p12),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline_rounded, size: 16, color: AppColors.primaryDark),
                      AppSizes.w8,
                      Expanded(
                        child: Text(
                          'Exports separate CSV files for Patients, Sessions, Massage Chair Bills, Users, Activity Logs, Reassignment Logs, and Staff & Salary Report.',
                          style: TextStyle(fontSize: 11, color: AppColors.primaryDark, height: 1.35),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              AppSizes.h20,

              // 2. Date range
              const Text(
                '2. Date Range',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
              ),
              AppSizes.h8,
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(AppSizes.radiusMedium),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: backupState.isExporting
                            ? null
                            : () => setState(() {
                                  _useDateFilter = false;
                                  _statusMessage = null;
                                }),
                        borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                          decoration: BoxDecoration(
                            color: !_useDateFilter ? Colors.white : Colors.transparent,
                            borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                            boxShadow: !_useDateFilter
                                ? [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.05),
                                      blurRadius: 4,
                                      offset: const Offset(0, 1),
                                    ),
                                  ]
                                : null,
                          ),
                          child: Text(
                            'All Data (No Date Filter)',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: !_useDateFilter ? FontWeight.bold : FontWeight.w500,
                              color: !_useDateFilter ? AppColors.primaryDark : AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: InkWell(
                        onTap: backupState.isExporting
                            ? null
                            : () => setState(() {
                                  _useDateFilter = true;
                                  _statusMessage = null;
                                }),
                        borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                          decoration: BoxDecoration(
                            color: _useDateFilter ? Colors.white : Colors.transparent,
                            borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                            boxShadow: _useDateFilter
                                ? [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.05),
                                      blurRadius: 4,
                                      offset: const Offset(0, 1),
                                    ),
                                  ]
                                : null,
                          ),
                          child: Text(
                            'Custom Date Range',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: _useDateFilter ? FontWeight.bold : FontWeight.w500,
                              color: _useDateFilter ? AppColors.primaryDark : AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              if (_useDateFilter) ...[
                AppSizes.h12,
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: backupState.isExporting ? null : () => _pickDate(isFrom: true),
                        icon: const Icon(Icons.date_range_rounded, size: 16, color: AppColors.primary),
                        label: Text(
                          _fromDate != null ? 'From: ${dateFmt.format(_fromDate!)}' : 'From Date',
                          style: const TextStyle(fontSize: 12),
                          overflow: TextOverflow.ellipsis,
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                          alignment: Alignment.centerLeft,
                        ),
                      ),
                    ),
                    AppSizes.w12,
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: backupState.isExporting ? null : () => _pickDate(isFrom: false),
                        icon: const Icon(Icons.event_rounded, size: 16, color: AppColors.primary),
                        label: Text(
                          _toDate != null ? 'To: ${dateFmt.format(_toDate!)}' : 'To Date',
                          style: const TextStyle(fontSize: 12),
                          overflow: TextOverflow.ellipsis,
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                          alignment: Alignment.centerLeft,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_fromDate != null || _toDate != null) ...[
                  AppSizes.h8,
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: backupState.isExporting
                          ? null
                          : () => setState(() {
                                _fromDate = null;
                                _toDate = null;
                                _statusMessage = null;
                              }),
                      child: const Text('Clear dates', style: TextStyle(fontSize: 12)),
                    ),
                  ),
                ],
              ],

              if (_statusMessage != null) ...[
                AppSizes.h16,
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSizes.p12),
                  decoration: BoxDecoration(
                    color: (_isErrorStatus ? AppColors.error : AppColors.warning).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                    border: Border.all(
                      color: (_isErrorStatus ? AppColors.error : AppColors.warning).withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _isErrorStatus ? Icons.error_outline_rounded : Icons.warning_amber_rounded,
                        size: 18,
                        color: _isErrorStatus ? AppColors.error : AppColors.warning,
                      ),
                      AppSizes.w8,
                      Expanded(
                        child: Text(
                          _statusMessage!,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _isErrorStatus ? AppColors.error : AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
      actions: [
        TextButton(
          onPressed: backupState.isExporting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel', style: TextStyle(color: AppColors.textSecondary)),
        ),
        ElevatedButton.icon(
          onPressed: backupState.isExporting ? null : _startExport,
          icon: backupState.isExporting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                )
              : const Icon(Icons.download_rounded, size: 18),
          label: Text(
            backupState.isExporting
                ? 'Exporting...'
                : _selectedFormat == BackupExportFormat.xlsx
                    ? 'Download .xlsx'
                    : _selectedFormat == BackupExportFormat.pdf
                        ? 'Download PDF'
                        : 'Download CSV',
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
          ),
        ),
      ],
    );
  }
}
