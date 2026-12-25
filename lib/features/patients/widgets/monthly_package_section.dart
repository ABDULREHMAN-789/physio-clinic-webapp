import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_sizes.dart';
import '../../../models/monthly_package_model.dart';
import '../../../models/package_payment_model.dart';
import '../../../models/patient_model.dart';
import '../../../models/session_model.dart';
import '../../../models/user_model.dart';
import '../../auth/providers/auth_provider.dart';
import '../../packages/domain/package_calculator.dart';
import '../../packages/domain/package_statement_builder.dart';
import '../../packages/providers/monthly_package_provider.dart';

class MonthlyPackageSection extends ConsumerStatefulWidget {
  final PatientModel patient;
  final List<SessionModel> sessions;

  const MonthlyPackageSection({
    super.key,
    required this.patient,
    this.sessions = const [],
  });

  @override
  ConsumerState<MonthlyPackageSection> createState() => _MonthlyPackageSectionState();
}

class _MonthlyPackageSectionState extends ConsumerState<MonthlyPackageSection> {
  String? _ensuredForKey;

  void _maybeEnsureCurrentMonthPackage(List<MonthlyPackageModel> existingPackages) {
    if (!widget.patient.isMonthlyPackage) return;
    final authState = ref.read(authProvider);
    final isAdmin = authState.role == 'Admin';
    if (!isAdmin) return; // Therapist is view-only; never creates financial records.

    final monthKey = MonthlyPackageModel.buildMonthKey(DateTime.now());
    final guardKey = '${widget.patient.patientId}_$monthKey';
    if (_ensuredForKey == guardKey) return;

    final source = PackageCalculator.autoRenewalSourceForMonth(
      patient: widget.patient,
      existingPackages: existingPackages,
      monthKey: monthKey,
    );
    if (source == null) return; // Either already exists or autoRenewPackage is false.

    _ensuredForKey = guardKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(monthlyPackageOperationProvider.notifier).ensurePackageForMonth(
            patient: widget.patient,
            monthKey: monthKey,
            renewalSource: source,
            actor: authState.userModel,
          );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
  }

  @override
  void didUpdateWidget(covariant MonthlyPackageSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.patient.patientId != widget.patient.patientId ||
        oldWidget.patient.billingType != widget.patient.billingType) {
      _ensuredForKey = null;
    }
  }

  Future<void> _showCreateManualPackageDialog(
    BuildContext context,
    String monthKey,
    UserModel adminUser,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final amountCtrl = TextEditingController(
      text: (widget.patient.monthlyPackageAmount ?? 0.0).toStringAsFixed(0),
    );
    final sessionsCtrl = TextEditingController(
      text: widget.patient.monthlySessionsIncluded.toString(),
    );
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Create Package ($monthKey)'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Package Amount (Rs.) *',
                  prefixText: 'Rs. ',
                ),
                validator: (val) => PatientModel.validateMonthlyPackageAmount(
                  val,
                  isMonthlyPackage: true,
                ),
              ),
              AppSizes.h12,
              TextFormField(
                controller: sessionsCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Sessions Included *',
                ),
                validator: (val) => PatientModel.validateMonthlySessionsIncluded(
                  val,
                  isMonthlyPackage: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(dialogContext, true);
              }
            },
            child: const Text('Create Package'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final ok = await ref.read(monthlyPackageOperationProvider.notifier).ensurePackageForMonth(
            patient: widget.patient,
            monthKey: monthKey,
            renewalSource: MonthlyPackageModel.renewalManual,
            actor: adminUser,
            overrideAmount: double.parse(amountCtrl.text.trim()),
            overrideSessions: int.parse(sessionsCtrl.text.trim()),
          );
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(ok ? 'Package created for $monthKey.' : 'Failed to create package.'),
            backgroundColor: ok ? AppColors.success : AppColors.error,
          ),
        );
      }
    }
    amountCtrl.dispose();
    sessionsCtrl.dispose();
  }

  String _formatRs(double amount) {
    return 'Rs. ${NumberFormat('#,##0').format(amount)}';
  }

  Color _statusColor(String status) {
    switch (status) {
      case MonthlyPackageModel.statusPaid:
        return AppColors.success;
      case MonthlyPackageModel.statusPartiallyPaid:
        return AppColors.warning;
      case MonthlyPackageModel.statusWaived:
      case MonthlyPackageModel.statusClosed:
        return Colors.purple;
      default:
        return AppColors.error;
    }
  }

  Future<void> _showEditTermsDialog(
    BuildContext context,
    MonthlyPackageModel pkg,
    UserModel adminUser,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final amountCtrl = TextEditingController(text: pkg.packageAmount.toStringAsFixed(0));
    final sessionsCtrl = TextEditingController(text: pkg.sessionsIncluded.toString());
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Edit Package (${pkg.monthKey})'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Package Amount (Rs.) *',
                  prefixText: 'Rs. ',
                ),
                validator: (val) => PatientModel.validateMonthlyPackageAmount(
                  val,
                  isMonthlyPackage: true,
                ),
              ),
              AppSizes.h12,
              TextFormField(
                controller: sessionsCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Sessions Included *',
                ),
                validator: (val) => PatientModel.validateMonthlySessionsIncluded(
                  val,
                  isMonthlyPackage: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(dialogContext, true);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final ok = await ref.read(monthlyPackageOperationProvider.notifier).updatePackageTerms(
            pkg: pkg,
            packageAmount: double.parse(amountCtrl.text.trim()),
            sessionsIncluded: int.parse(sessionsCtrl.text.trim()),
            adminUser: adminUser,
          );
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(ok ? 'Package terms updated.' : 'Failed to update package terms.'),
            backgroundColor: ok ? AppColors.success : AppColors.error,
          ),
        );
      }
    }
    amountCtrl.dispose();
    sessionsCtrl.dispose();
  }

  Future<void> _showAddPaymentDialog(
    BuildContext context,
    MonthlyPackageModel pkg,
    PackageFinancialSummary summary,
    UserModel adminUser,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final amountCtrl = TextEditingController(
      text: summary.remaining > 0 ? summary.remaining.toStringAsFixed(0) : '',
    );
    final noteCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    DateTime selectedDate = DateTime.now();
    String selectedMethod = PackagePaymentModel.paymentMethods.first;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Add Payment (${pkg.monthKey})'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Remaining due: ${_formatRs(summary.remaining)}',
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                  AppSizes.h12,
                  TextFormField(
                    controller: amountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Payment Amount *',
                      prefixText: 'Rs. ',
                    ),
                    validator: (val) {
                      final parsed = double.tryParse((val ?? '').trim());
                      if (parsed == null || parsed.isNaN || !parsed.isFinite || parsed <= 0) {
                        return 'Enter an amount greater than 0';
                      }
                      return null;
                    },
                  ),
                  AppSizes.h12,
                  InkWell(
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: dialogContext,
                        initialDate: selectedDate,
                        firstDate: DateTime(2020),
                        lastDate: DateTime.now().add(const Duration(days: 30)),
                      );
                      if (picked != null) {
                        setDialogState(() => selectedDate = picked);
                      }
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Payment Date *',
                        prefixIcon: Icon(Icons.calendar_today_rounded, size: 18),
                      ),
                      child: Text(DateFormat('dd MMM yyyy').format(selectedDate)),
                    ),
                  ),
                  AppSizes.h12,
                  DropdownButtonFormField<String>(
                    initialValue: selectedMethod,
                    decoration: const InputDecoration(
                      labelText: 'Payment Method *',
                    ),
                    items: PackagePaymentModel.paymentMethods
                        .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) setDialogState(() => selectedMethod = val);
                    },
                  ),
                  AppSizes.h12,
                  TextFormField(
                    controller: noteCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Note (Optional)',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(dialogContext, true);
                }
              },
              child: const Text('Record Payment'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true && mounted) {
      final amount = double.parse(amountCtrl.text.trim());
      final ok = await ref.read(monthlyPackageOperationProvider.notifier).addPayment(
            pkg: pkg,
            amount: amount,
            paymentDate: selectedDate,
            method: selectedMethod,
            note: noteCtrl.text.trim(),
            adminUser: adminUser,
          );
      if (mounted) {
        final overpay = amount > summary.remaining ? amount - summary.remaining : 0.0;
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              ok
                  ? (overpay > 0
                      ? 'Payment recorded. Advance of ${_formatRs(overpay)} will carry forward to next month.'
                      : 'Payment recorded.')
                  : 'Failed to record payment.',
            ),
            backgroundColor: ok ? AppColors.success : AppColors.error,
          ),
        );
      }
    }
    amountCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _showDiscountDialog(
    BuildContext context,
    MonthlyPackageModel pkg,
    UserModel adminUser,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final amountCtrl = TextEditingController(
      text: pkg.discountAmount > 0 ? pkg.discountAmount.toStringAsFixed(0) : '',
    );
    final reasonCtrl = TextEditingController(text: pkg.discountReason ?? '');
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Apply Discount (${pkg.monthKey})'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Discount Amount (max ${_formatRs(pkg.packageAmount)}) *',
                  prefixText: 'Rs. ',
                ),
                validator: (val) {
                  final parsed = double.tryParse((val ?? '').trim());
                  if (parsed == null || parsed.isNaN || !parsed.isFinite || parsed < 0) {
                    return 'Enter a valid amount (>= 0)';
                  }
                  if (parsed > pkg.packageAmount) {
                    return 'Discount cannot exceed package amount';
                  }
                  return null;
                },
              ),
              AppSizes.h12,
              TextFormField(
                controller: reasonCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Reason *',
                ),
                validator: (val) => (val == null || val.trim().isEmpty) ? 'Reason is required' : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(dialogContext, true);
              }
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final ok = await ref.read(monthlyPackageOperationProvider.notifier).applyDiscount(
            pkg: pkg,
            discountAmount: double.parse(amountCtrl.text.trim()),
            reason: reasonCtrl.text.trim(),
            adminUser: adminUser,
          );
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(ok ? 'Discount applied.' : 'Failed to apply discount.'),
            backgroundColor: ok ? AppColors.success : AppColors.error,
          ),
        );
      }
    }
    amountCtrl.dispose();
    reasonCtrl.dispose();
  }

  Future<void> _showWaiveDialog(
    BuildContext context,
    MonthlyPackageModel pkg,
    PackageFinancialSummary summary,
    UserModel adminUser,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final reasonCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Waive Remaining Balance'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Waiving ${_formatRs(summary.remaining)} will close this package (${pkg.monthKey}). This cannot be hard-deleted.',
                style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
              AppSizes.h12,
              TextFormField(
                controller: reasonCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Waive Reason *',
                ),
                validator: (val) => (val == null || val.trim().isEmpty) ? 'Reason is required' : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.purple),
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(dialogContext, true);
              }
            },
            child: const Text('Waive & Close'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final ok = await ref.read(monthlyPackageOperationProvider.notifier).waiveRemaining(
            pkg: pkg,
            reason: reasonCtrl.text.trim(),
            adminUser: adminUser,
          );
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(ok ? 'Remaining balance waived and package closed.' : 'Failed to waive balance.'),
            backgroundColor: ok ? AppColors.success : AppColors.error,
          ),
        );
      }
    }
    reasonCtrl.dispose();
  }

  Future<void> _showVoidPaymentDialog(
    BuildContext context,
    PackagePaymentModel payment,
    MonthlyPackageModel pkg,
    UserModel adminUser,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final reasonCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Void Payment'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Void payment of ${_formatRs(payment.amount)} (${payment.method})? The payment record will be kept for audit and remaining balance will be restored.',
                style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
              AppSizes.h12,
              TextFormField(
                controller: reasonCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Void Reason *',
                ),
                validator: (val) => (val == null || val.trim().isEmpty) ? 'Reason is required' : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(dialogContext, true);
              }
            },
            child: const Text('Void Payment'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final ok = await ref.read(monthlyPackageOperationProvider.notifier).voidPayment(
            payment: payment,
            pkg: pkg,
            reason: reasonCtrl.text.trim(),
            adminUser: adminUser,
          );
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(ok ? 'Payment voided.' : 'Failed to void payment.'),
            backgroundColor: ok ? AppColors.success : AppColors.error,
          ),
        );
      }
    }
    reasonCtrl.dispose();
  }

  Widget _buildRow(String label, String value, {Color? valueColor, bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: bold ? AppColors.textPrimary : AppColors.textSecondary,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              color: valueColor ?? AppColors.textPrimary,
              fontWeight: bold ? FontWeight.bold : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final isAdmin = authState.role == 'Admin';
    final adminUser = authState.userModel;
    final opState = ref.watch(monthlyPackageOperationProvider);

    final packagesAsync = ref.watch(patientPackagesStreamProvider(widget.patient.patientId));
    final paymentsAsync = ref.watch(patientPackagePaymentsStreamProvider(widget.patient.patientId));
    final currentMonthKey = MonthlyPackageModel.buildMonthKey(DateTime.now());

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSizes.p24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.teal.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                  ),
                  child: const Icon(Icons.calendar_month_rounded, color: Colors.teal, size: 20),
                ),
                AppSizes.w12,
                const Expanded(
                  child: Text(
                    'Monthly Package',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.textPrimary),
                  ),
                ),
                if (!isAdmin)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Text(
                      'View-only',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                    ),
                  ),
              ],
            ),
            AppSizes.h16,
            packagesAsync.when(
              loading: () => const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator())),
              error: (e, _) => Text('Error loading packages: $e', style: const TextStyle(color: AppColors.error, fontSize: 12)),
              data: (packages) {
                _maybeEnsureCurrentMonthPackage(packages);

                final payments = paymentsAsync.valueOrNull ?? const <PackagePaymentModel>[];
                final currentPkgList = packages.where((p) => p.monthKey == currentMonthKey).toList();
                final currentPkg = currentPkgList.isNotEmpty ? currentPkgList.first : null;
                final currentMonthSessionsUsed = PackageCalculator.countSessionsForMonth(
                  sessions: widget.sessions,
                  patientId: widget.patient.patientId,
                  monthKey: currentMonthKey,
                );

                final advanceBalance = PackageCalculator.computeUnallocatedAdvance(
                  packages: packages,
                  payments: payments,
                );

                if (currentPkg == null) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'No package for this month — Admin can create.',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.textSecondary),
                      ),
                      if (currentMonthSessionsUsed > 0) ...[
                        AppSizes.h4,
                        Text(
                          'Sessions this month: $currentMonthSessionsUsed/${widget.patient.monthlySessionsIncluded}',
                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                      ],
                      if (isAdmin && adminUser != null) ...[
                        AppSizes.h12,
                        ElevatedButton.icon(
                          onPressed: opState.isLoading
                              ? null
                              : () => _showCreateManualPackageDialog(context, currentMonthKey, adminUser),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: Text('Create $currentMonthKey Package'),
                        ),
                      ],
                    ],
                  );
                }

                final summary = PackageCalculator.summarizePackage(
                  package: currentPkg,
                  payments: payments,
                );
                final pkgPayments = payments.where((p) => p.packageId == currentPkg.packageId).toList();
                final statusColor = _statusColor(summary.status);
                final isOverIncluded = currentMonthSessionsUsed > currentPkg.sessionsIncluded;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Month: ${currentPkg.monthKey} ($currentMonthSessionsUsed/${currentPkg.sessionsIncluded} sessions)',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                          ),
                          child: Text(
                            summary.displayStatus,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: statusColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (isOverIncluded) ...[
                      AppSizes.h4,
                      const Text(
                        'Extra session — included in package',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.teal),
                      ),
                    ],
                    AppSizes.h12,
                    _buildRow('Package Amount', _formatRs(summary.packageAmount)),
                    if (summary.discountAmount > 0) ...[
                      _buildRow('Discount', '- ${_formatRs(summary.discountAmount)}', valueColor: Colors.teal),
                      if (currentPkg.discountReason != null && currentPkg.discountReason!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            'Reason: ${currentPkg.discountReason}',
                            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary, fontStyle: FontStyle.italic),
                          ),
                        ),
                    ],
                    _buildRow('Effective Amount', _formatRs(summary.effectiveAmount), bold: true),
                    if (summary.waivedAmount > 0) ...[
                      _buildRow('Waived', _formatRs(summary.waivedAmount), valueColor: Colors.purple),
                      if (currentPkg.waiveReason != null && currentPkg.waiveReason!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            'Waive reason: ${currentPkg.waiveReason}',
                            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary, fontStyle: FontStyle.italic),
                          ),
                        ),
                    ],
                    _buildRow('Paid Total', _formatRs(summary.paidTotal), valueColor: AppColors.success, bold: true),
                    _buildRow(
                      'Remaining',
                      _formatRs(summary.remaining),
                      valueColor: summary.remaining > 0 ? AppColors.error : AppColors.success,
                      bold: true,
                    ),
                    if (advanceBalance > 0) ...[
                      AppSizes.h8,
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.teal.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                          border: Border.all(color: Colors.teal.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.savings_outlined, size: 16, color: Colors.teal),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Advance balance: ${_formatRs(advanceBalance)} (carries forward to next month)',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.teal),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (isAdmin && adminUser != null) ...[
                      AppSizes.h16,
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ElevatedButton.icon(
                            onPressed: opState.isLoading
                                ? null
                                : () => _showAddPaymentDialog(context, currentPkg, summary, adminUser),
                            icon: const Icon(Icons.add_card_rounded, size: 16),
                            label: const Text('Add Payment'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.teal,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: opState.isLoading
                                ? null
                                : () => _showEditTermsDialog(context, currentPkg, adminUser),
                            icon: const Icon(Icons.edit_outlined, size: 16),
                            label: const Text('Edit Terms'),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: opState.isLoading
                                ? null
                                : () => _showDiscountDialog(context, currentPkg, adminUser),
                            icon: const Icon(Icons.percent_rounded, size: 16),
                            label: const Text('Discount'),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                          ),
                          if (summary.remaining > 0)
                            OutlinedButton.icon(
                              onPressed: opState.isLoading
                                  ? null
                                  : () => _showWaiveDialog(context, currentPkg, summary, adminUser),
                              icon: const Icon(Icons.money_off_rounded, size: 16, color: Colors.purple),
                              label: const Text('Waive', style: TextStyle(color: Colors.purple)),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              ),
                            ),
                        ],
                      ),
                    ],
                    AppSizes.h16,
                    const Divider(),
                    AppSizes.h8,
                    Text(
                      'Payment History (${pkgPayments.length})',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                    ),
                    AppSizes.h8,
                    if (paymentsAsync.hasError)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.error.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                          border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
                        ),
                        child: Text(
                          'Error loading payments: ${paymentsAsync.error}',
                          style: const TextStyle(fontSize: 11, color: AppColors.error),
                        ),
                      )
                    else if (pkgPayments.isEmpty)
                      const Text(
                        'No payments recorded for this month yet.',
                        style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      )
                    else
                      ...pkgPayments.map((payment) {
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: payment.isVoided
                                ? AppColors.error.withValues(alpha: 0.05)
                                : AppColors.background,
                            borderRadius: BorderRadius.circular(AppSizes.radiusSmall),
                            border: Border.all(
                              color: payment.isVoided
                                  ? AppColors.error.withValues(alpha: 0.3)
                                  : AppColors.border,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          _formatRs(payment.amount),
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold,
                                            color: payment.isVoided ? AppColors.error : AppColors.textPrimary,
                                            decoration: payment.isVoided ? TextDecoration.lineThrough : null,
                                          ),
                                        ),
                                        Text(
                                          '• ${payment.method}',
                                          style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                                        ),
                                        if (payment.isAdvanceCarryForward)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: Colors.teal.withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: const Text(
                                              'Carry-Forward',
                                              style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.teal),
                                            ),
                                          ),
                                        if (payment.isVoided)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: AppColors.error.withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: const Text(
                                              'VOIDED',
                                              style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: AppColors.error),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      DateFormat('dd MMM yyyy').format(payment.paymentDate),
                                      style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                                    ),
                                    if (payment.note != null && payment.note!.isNotEmpty)
                                      Text(
                                        payment.note!,
                                        style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                                      ),
                                    if (payment.isVoided && payment.voidReason != null && payment.voidReason!.isNotEmpty)
                                      Text(
                                        'Void reason: ${payment.voidReason}',
                                        style: const TextStyle(fontSize: 11, color: AppColors.error, fontStyle: FontStyle.italic),
                                      ),
                                  ],
                                ),
                              ),
                              if (isAdmin && adminUser != null && !payment.isVoided)
                                IconButton(
                                  tooltip: 'Void Payment',
                                  icon: const Icon(Icons.block_rounded, size: 18, color: AppColors.error),
                                  onPressed: opState.isLoading
                                      ? null
                                      : () => _showVoidPaymentDialog(context, payment, currentPkg, adminUser),
                                ),
                            ],
                          ),
                        );
                      }),
                    if (packages.isNotEmpty) ...[
                      AppSizes.h16,
                      const Divider(),
                      AppSizes.h8,
                      Builder(
                        builder: (context) {
                          final statement = PackageStatementBuilder.build(
                            patient: widget.patient,
                            packages: packages,
                            payments: payments,
                            sessions: widget.sessions,
                          );
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'Month-Wise Statement',
                                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () async {
                                      await Printing.layoutPdf(
                                        name: 'package_statement_${widget.patient.patientId}.pdf',
                                        onLayout: (_) => PackageStatementBuilder.generatePdfBytes(
                                          statement: statement,
                                        ),
                                      );
                                    },
                                    icon: const Icon(Icons.print_rounded, size: 15),
                                    label: const Text('Print Statement', style: TextStyle(fontSize: 11)),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    ),
                                  ),
                                ],
                              ),
                              AppSizes.h8,
                              ...statement.months.map((entry) => Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 3),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${entry.package.monthKey} • ${entry.sessionsUsed}/${entry.package.sessionsIncluded} sess • ${entry.summary.displayStatus}',
                                            style: const TextStyle(fontSize: 11, color: AppColors.textPrimary, fontWeight: FontWeight.w500),
                                          ),
                                        ),
                                        Text(
                                          'Paid ${_formatRs(entry.summary.paidTotal)} / Rem ${_formatRs(entry.summary.remaining)}',
                                          style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                                        ),
                                      ],
                                    ),
                                  )),
                            ],
                          );
                        },
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
