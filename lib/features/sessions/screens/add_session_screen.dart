import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_sizes.dart';
import '../../../core/utils/validators.dart';
import '../../../models/monthly_package_model.dart';
import '../../../models/package_payment_model.dart';
import '../../../models/patient_model.dart';
import '../../../models/session_model.dart';
import '../../auth/providers/auth_provider.dart';
import '../../packages/domain/package_calculator.dart';
import '../../packages/providers/monthly_package_provider.dart';
import '../../patients/providers/patients_provider.dart';
import '../providers/sessions_provider.dart';

class AddSessionScreen extends ConsumerStatefulWidget {
  final String? sessionId;
  final SessionModel? session;
  final String? initialPatientId;

  const AddSessionScreen({
    super.key,
    this.sessionId,
    this.session,
    this.initialPatientId,
  });

  @override
  ConsumerState<AddSessionScreen> createState() => _AddSessionScreenState();
}

class _AddSessionScreenState extends ConsumerState<AddSessionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _chargesController = TextEditingController();
  final _notesController = TextEditingController();
  final _recommendationController = TextEditingController();

  String? _selectedPatientId;
  DateTime _selectedDate = DateTime.now();
  String _paymentStatus = 'Unpaid';
  late bool _isEditMode;

  @override
  void initState() {
    super.initState();
    _isEditMode = widget.sessionId != null;
    _populateFields();
  }

  void _populateFields() {
    if (_isEditMode && widget.session != null) {
      final s = widget.session!;
      _chargesController.text = s.charges.toStringAsFixed(0);
      _notesController.text = s.treatmentNotes;
      _recommendationController.text = s.nextRecommendation;
      _selectedPatientId = s.patientId;
      _selectedDate = s.sessionDate;
      _paymentStatus = s.paymentStatus;
    } else if (widget.initialPatientId != null) {
      _selectedPatientId = widget.initialPatientId;
    }
  }

  @override
  void dispose() {
    _chargesController.dispose();
    _notesController.dispose();
    _recommendationController.dispose();
    super.dispose();
  }

  Future<void> _selectDate(BuildContext context) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2101),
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
    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _selectedDate.hour,
          _selectedDate.minute,
        );
      });
    }
  }

  Future<void> _selectTime(BuildContext context) async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_selectedDate),
    );
    if (picked != null) {
      setState(() {
        _selectedDate = DateTime(
          _selectedDate.year,
          _selectedDate.month,
          _selectedDate.day,
          picked.hour,
          picked.minute,
        );
      });
    }
  }

  void _saveForm() async {
    if (_selectedPatientId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a patient to record the session.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    if (_formKey.currentState!.validate()) {
      final messenger = ScaffoldMessenger.of(context);
      
      final sessionId = _isEditMode 
          ? widget.sessionId! 
          : 'SE-${const Uuid().v4().substring(0, 5).toUpperCase()}';

      final authState = ref.read(authProvider);
      final patientsList = ref.read(patientsStreamProvider).value ?? [];
      final selectedPatient = patientsList.firstWhere(
        (p) => p.patientId == _selectedPatientId,
        orElse: () => PatientModel(
          patientId: '',
          fullName: '',
          phone: '',
          age: 0,
          gender: '',
          address: '',
          medicalCondition: '',
          notes: '',
          registrationDate: DateTime.now(),
        ),
      );

      final isMonthly = selectedPatient.isMonthlyPackage;
      final sessionMonthKey = MonthlyPackageModel.buildMonthKey(_selectedDate);
      final linkedPackageId = isMonthly
          ? MonthlyPackageModel.buildPackageId(selectedPatient.patientId, sessionMonthKey)
          : widget.session?.packageId;
      final linkedMonthKey = isMonthly ? sessionMonthKey : widget.session?.monthKey;

      String therapistId = '';
      String therapistName = '';

      if (authState.role == 'Admin') {
        if (selectedPatient.isTemporarilyReassigned == true && selectedPatient.tempTherapistId != null) {
          therapistId = selectedPatient.tempTherapistId!;
          therapistName = selectedPatient.tempTherapistName ?? '';
        } else {
          therapistId = selectedPatient.assignedTherapistId ?? '';
          therapistName = selectedPatient.assignedTherapistName ?? '';
        }
        
        if (therapistId.isEmpty && authState.userModel != null) {
          therapistId = authState.userModel!.userId;
          therapistName = authState.userModel!.fullName;
        }
      } else {
        if (authState.userModel != null) {
          therapistId = authState.userModel!.userId;
          therapistName = authState.userModel!.fullName;
        }
      }

      final session = SessionModel(
        sessionId: sessionId,
        patientId: _selectedPatientId!,
        sessionDate: _selectedDate,
        treatmentNotes: _notesController.text.trim(),
        charges: isMonthly ? 0.0 : double.parse(_chargesController.text.trim()),
        paymentStatus: isMonthly ? 'Paid' : _paymentStatus,
        nextRecommendation: _recommendationController.text.trim(),
        therapistId: therapistId,
        therapistName: therapistName,
        packageId: linkedPackageId,
        monthKey: linkedMonthKey,
      );

      final notifier = ref.read(sessionOperationProvider.notifier);
      if (_isEditMode) {
        await notifier.updateSession(session);
      } else {
        await notifier.addSession(session);
      }

      final state = ref.read(sessionOperationProvider);
      if (state.error != null) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('Failed to save session log: ${state.error}'),
            backgroundColor: AppColors.error,
          ),
        );
      } else {
        messenger.showSnackBar(
          SnackBar(
            content: Text('Session log recorded successfully.'),
            backgroundColor: AppColors.success,
          ),
        );
        if (mounted) {
          // Go back to previous location or patients list
          if (widget.initialPatientId != null) {
            context.go('/patients/${widget.initialPatientId}');
          } else {
            context.go('/sessions');
          }
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final patientsAsync = ref.watch(patientsStreamProvider);
    final operationState = ref.watch(sessionOperationProvider);
    final dateFormatter = DateFormat('EEEE, dd MMMM yyyy');
    final timeFormatter = DateFormat('hh:mm a');
    final patientsList = patientsAsync.valueOrNull ?? const <PatientModel>[];
    final selectedPatient = (_selectedPatientId != null &&
            patientsList.any((p) => p.patientId == _selectedPatientId))
        ? patientsList.firstWhere((p) => p.patientId == _selectedPatientId)
        : null;
    final isMonthlyPatient = selectedPatient?.isMonthlyPackage ?? false;
    final sessionMonthKey = MonthlyPackageModel.buildMonthKey(_selectedDate);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(_isEditMode ? 'Edit Session Record' : 'Record Therapy Session'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (widget.initialPatientId != null) {
              context.go('/patients/${widget.initialPatientId}');
            } else {
              context.go('/sessions');
            }
          },
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSizes.p24),
          child: Center(
            child: SizedBox(
              width: 750,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSizes.p32),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.history_edu_rounded, color: AppColors.primary, size: 30),
                            AppSizes.w12,
                            Text(
                              _isEditMode ? 'Edit Clinical Session Entry' : 'Log New Therapy Session',
                              style: textTheme.headlineLarge?.copyWith(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        AppSizes.h12,
                        Text(
                          'Record treatment logs, financial charges, and next schedules here.',
                          style: textTheme.bodyMedium,
                        ),
                        AppSizes.h24,
                        const Divider(),
                        AppSizes.h24,

                        // Patient Selection Dropdown
                        const Text(
                          'Select Patient *',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                        ),
                        AppSizes.h8,
                        patientsAsync.when(
                          data: (patients) {
                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: AppSizes.p16),
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                border: Border.all(color: AppColors.border, width: 1.2),
                                borderRadius: BorderRadius.circular(AppSizes.radiusMedium),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: _selectedPatientId,
                                  isExpanded: true,
                                  hint: const Text('Choose a patient from register'),
                                  disabledHint: _isEditMode ? const Text('Patient details locked during edit') : null,
                                  icon: const Icon(Icons.arrow_drop_down, color: AppColors.textSecondary),
                                  onChanged: _isEditMode
                                      ? null // Cannot change patient in edit mode
                                      : (String? val) {
                                          setState(() {
                                            _selectedPatientId = val;
                                          });
                                        },
                                  items: patients.map((patient) {
                                    return DropdownMenuItem(
                                      value: patient.patientId,
                                      child: Text('${patient.fullName} (${patient.patientId}) - ${patient.medicalCondition}'),
                                    );
                                  }).toList(),
                                ),
                              ),
                            );
                          },
                          loading: () => const LinearProgressIndicator(color: AppColors.primary),
                          error: (e, s) => Text('Error loading patients list: $e', style: const TextStyle(color: AppColors.error)),
                        ),
                        AppSizes.h24,

                        // Date & Time Selectors
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Session Date *',
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                                  ),
                                  AppSizes.h8,
                                  OutlinedButton.icon(
                                    onPressed: () => _selectDate(context),
                                    icon: const Icon(Icons.calendar_month_outlined, size: 18),
                                    label: Text(dateFormatter.format(_selectedDate)),
                                    style: OutlinedButton.styleFrom(
                                      alignment: Alignment.centerLeft,
                                      padding: const EdgeInsets.symmetric(horizontal: AppSizes.p16, vertical: 16),
                                      minimumSize: const Size.fromHeight(50),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            AppSizes.w16,
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Session Time *',
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                                  ),
                                  AppSizes.h8,
                                  OutlinedButton.icon(
                                    onPressed: () => _selectTime(context),
                                    icon: const Icon(Icons.access_time_rounded, size: 18),
                                    label: Text(timeFormatter.format(_selectedDate)),
                                    style: OutlinedButton.styleFrom(
                                      alignment: Alignment.centerLeft,
                                      padding: const EdgeInsets.symmetric(horizontal: AppSizes.p16, vertical: 16),
                                      minimumSize: const Size.fromHeight(50),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        AppSizes.h24,

                        // Monthly Package Banner (for Monthly Package patients)
                        if (isMonthlyPatient && selectedPatient != null) ...[
                          _buildMonthlyPackageBanner(
                            selectedPatient: selectedPatient,
                            monthKey: sessionMonthKey,
                          ),
                          AppSizes.h24,
                        ],

                        // Charges and Payment Status Switch (Daily patients only)
                        if (!isMonthlyPatient) ...[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 2,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Charges (Rs.) *',
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                                  ),
                                  AppSizes.h8,
                                  TextFormField(
                                    controller: _chargesController,
                                    keyboardType: TextInputType.number,
                                    textInputAction: TextInputAction.next,
                                    readOnly: _paymentStatus == 'Fee Waiver',
                                    decoration: const InputDecoration(
                                      hintText: 'E.g., 2000',
                                      prefixIcon: Icon(Icons.payments_outlined, size: 20),
                                    ),
                                    validator: (val) => Validators.numeric(val, 'Charges'),
                                  ),
                                ],
                              ),
                            ),
                            AppSizes.w24,
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Payment Status',
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                                  ),
                                  AppSizes.h8,
                                  Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(AppSizes.radiusMedium),
                                      border: Border.all(color: AppColors.border, width: 1.2),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: InkWell(
                                            onTap: () => setState(() => _paymentStatus = 'Unpaid'),
                                            borderRadius: const BorderRadius.horizontal(left: Radius.circular(8)),
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(vertical: 14),
                                              decoration: BoxDecoration(
                                                color: _paymentStatus == 'Unpaid' ? AppColors.error.withValues(alpha: 0.1) : null,
                                                borderRadius: const BorderRadius.horizontal(left: Radius.circular(8)),
                                              ),
                                              child: Row(
                                                mainAxisAlignment: MainAxisAlignment.center,
                                                children: [
                                                  Icon(
                                                    _paymentStatus == 'Unpaid' ? Icons.radio_button_checked : Icons.radio_button_off,
                                                    color: _paymentStatus == 'Unpaid' ? AppColors.error : AppColors.textSecondary,
                                                    size: 16,
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Text(
                                                    'Unpaid',
                                                    style: TextStyle(
                                                      fontWeight: FontWeight.bold,
                                                      fontSize: 12,
                                                      color: _paymentStatus == 'Unpaid' ? AppColors.error : AppColors.textSecondary,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                        Container(width: 1.2, height: 48, color: AppColors.border),
                                        Expanded(
                                          child: InkWell(
                                            onTap: () => setState(() => _paymentStatus = 'Paid'),
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(vertical: 14),
                                              decoration: BoxDecoration(
                                                color: _paymentStatus == 'Paid' ? AppColors.success.withValues(alpha: 0.1) : null,
                                              ),
                                              child: Row(
                                                mainAxisAlignment: MainAxisAlignment.center,
                                                children: [
                                                  Icon(
                                                    _paymentStatus == 'Paid' ? Icons.radio_button_checked : Icons.radio_button_off,
                                                    color: _paymentStatus == 'Paid' ? AppColors.success : AppColors.textSecondary,
                                                    size: 16,
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Text(
                                                    'Paid',
                                                    style: TextStyle(
                                                      fontWeight: FontWeight.bold,
                                                      fontSize: 12,
                                                      color: _paymentStatus == 'Paid' ? AppColors.success : AppColors.textSecondary,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                        Container(width: 1.2, height: 48, color: AppColors.border),
                                        Expanded(
                                          child: InkWell(
                                            onTap: () => setState(() {
                                              _paymentStatus = 'Fee Waiver';
                                              _chargesController.text = '0';
                                            }),
                                            borderRadius: const BorderRadius.horizontal(right: Radius.circular(8)),
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(vertical: 14),
                                              decoration: BoxDecoration(
                                                color: _paymentStatus == 'Fee Waiver' ? Colors.purple.withValues(alpha: 0.1) : null,
                                                borderRadius: const BorderRadius.horizontal(right: Radius.circular(8)),
                                              ),
                                              child: Row(
                                                mainAxisAlignment: MainAxisAlignment.center,
                                                children: [
                                                  Icon(
                                                    _paymentStatus == 'Fee Waiver' ? Icons.radio_button_checked : Icons.radio_button_off,
                                                    color: _paymentStatus == 'Fee Waiver' ? Colors.purple : AppColors.textSecondary,
                                                    size: 16,
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Text(
                                                    'Fee Waiver',
                                                    style: TextStyle(
                                                      fontWeight: FontWeight.bold,
                                                      fontSize: 9,
                                                      color: _paymentStatus == 'Fee Waiver' ? Colors.purple : AppColors.textSecondary,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        AppSizes.h24,
                        ],

                        // Notes & Next Steps
                        const Text(
                          'Treatment Notes / Diagnosis Activities',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                        ),
                        AppSizes.h8,
                        TextFormField(
                          controller: _notesController,
                          maxLines: 4,
                          keyboardType: TextInputType.multiline,
                          decoration: const InputDecoration(
                            hintText: 'Record therapy routines administered, progress updates, pain score reports, exercises, etc...',
                          ),
                        ),
                        AppSizes.h24,

                        const Text(
                          'Next Session Recommendations / Advice',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                        ),
                        AppSizes.h8,
                        TextFormField(
                          controller: _recommendationController,
                          decoration: const InputDecoration(
                            hintText: 'E.g., Core exercises at home, Next session in 3 days',
                            prefixIcon: Icon(Icons.lightbulb_outline_rounded, size: 20),
                          ),
                        ),
                        AppSizes.h32,

                        // Action Buttons
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            OutlinedButton(
                              onPressed: () {
                                if (widget.initialPatientId != null) {
                                  context.go('/patients/${widget.initialPatientId}');
                                } else {
                                  context.go('/sessions');
                                }
                              },
                              child: const Text('Cancel'),
                            ),
                            AppSizes.w16,
                            ElevatedButton(
                              onPressed: operationState.isLoading ? null : _saveForm,
                              style: ElevatedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: AppSizes.p32, vertical: 18),
                              ),
                              child: operationState.isLoading
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                    )
                                  : Text(_isEditMode ? 'Update Session' : 'Save Session Log'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMonthlyPackageBanner({
    required PatientModel selectedPatient,
    required String monthKey,
  }) {
    final packagesAsync = ref.watch(patientPackagesStreamProvider(selectedPatient.patientId));
    final paymentsAsync = ref.watch(patientPackagePaymentsStreamProvider(selectedPatient.patientId));
    final patientSessionsAsync = ref.watch(patientSessionsStreamProvider(selectedPatient.patientId));

    final packages = packagesAsync.valueOrNull ?? const <MonthlyPackageModel>[];
    final payments = paymentsAsync.valueOrNull ?? const <PackagePaymentModel>[];
    final sessions = patientSessionsAsync.valueOrNull ?? const <SessionModel>[];

    final matchingPackages = packages.where((p) => p.monthKey == monthKey).toList();
    final activePkg = matchingPackages.isNotEmpty ? matchingPackages.first : null;
    final included = activePkg?.sessionsIncluded ?? selectedPatient.monthlySessionsIncluded;
    final usedCount = PackageCalculator.countSessionsForMonth(
      sessions: sessions,
      patientId: selectedPatient.patientId,
      monthKey: monthKey,
    );
    final isExtra = PackageCalculator.isNextSessionExtra(
      usedCount: _isEditMode ? (usedCount > 0 ? usedCount - 1 : 0) : usedCount,
      includedCount: included,
    );
    final nextCountLabel = _isEditMode ? '$usedCount/$included' : '${usedCount + 1}/$included';

    final summary = activePkg != null
        ? PackageCalculator.summarizePackage(package: activePkg, payments: payments)
        : null;
    final statusLabel = summary?.displayStatus ?? 'No package yet';
    final remainingLabel = summary != null
        ? 'Rs. ${NumberFormat('#,##0').format(summary.remaining)}'
        : 'Rs. ${NumberFormat('#,##0').format(selectedPatient.monthlyPackageAmount ?? 0.0)}';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSizes.p16),
      decoration: BoxDecoration(
        color: Colors.teal.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppSizes.radiusMedium),
        border: Border.all(color: Colors.teal.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.calendar_month_rounded, color: Colors.teal, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Monthly Package • $monthKey',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Colors.teal,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                  border: Border.all(color: Colors.teal.withValues(alpha: 0.35)),
                ),
                child: Text(
                  statusLabel,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Colors.teal,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              Text(
                'Sessions: $usedCount/$included (this will be $nextCountLabel)',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
              ),
              Text(
                'Remaining: $remainingLabel',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
              ),
              const Text(
                'Per-session fee: Rs. 0 (covered by package)',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
          if (isExtra) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.teal.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.info_outline_rounded, size: 14, color: Colors.teal),
                  const SizedBox(width: 6),
                  Text(
                    'Extra session — included in package ($nextCountLabel)',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.teal),
                  ),
                ],
              ),
            ),
          ],
          if (activePkg == null && !selectedPatient.autoRenewPackage) ...[
            const SizedBox(height: 8),
            const Text(
              'No package for this month — Admin can create.',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.warning),
            ),
          ],
        ],
      ),
    );
  }
}
