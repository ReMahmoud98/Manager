import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';

class PayrollScreen extends StatefulWidget {
  const PayrollScreen({
    super.key,
    required this.orgId,
    required this.role,
  });

  final String orgId;
  final String role;

  @override
  State<PayrollScreen> createState() => _PayrollScreenState();
}

class _PayrollScreenState extends State<PayrollScreen> {
  late String _selectedPeriod;
  bool _busy = false;

  bool get _canManage =>
      ['owner', 'admin', 'manager'].contains(widget.role);

  CollectionReference<Map<String, dynamic>> get _payroll =>
      FirebaseFirestore.instance
          .collection('organizations')
          .doc(widget.orgId)
          .collection('payroll');

  FirebaseFunctions get _functions =>
      FirebaseFunctions.instanceFor(region: 'us-central1');

  @override
  void initState() {
    super.initState();
    _selectedPeriod = _periodFor(DateTime.now());
  }

  String _periodFor(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}';

  List<String> get _periodOptions => List.generate(12, (index) {
        final now = DateTime.now();
        return _periodFor(DateTime(now.year, now.month - index, 1));
      });

  String _periodLabel(String period) {
    final parts = period.split('-');
    if (parts.length != 2) return period;
    return '${parts[1]}/${parts[0]}';
  }

  String _money(dynamic cents) {
    final amount = cents is num ? cents.toInt() / 100 : 0.0;
    return amount.toStringAsFixed(2) + ' ₪';
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _createRecord() async {
    QuerySnapshot<Map<String, dynamic>> employees;
    try {
      employees = await FirebaseFirestore.instance
          .collection('organizations')
          .doc(widget.orgId)
          .collection('employees')
          .get();
    } on FirebaseException catch (error) {
      _message(error.code == 'permission-denied'
          ? 'لا تملك صلاحية قراءة قائمة الموظفين.'
          : 'تعذر تحميل الموظفين. تحقق من الاتصال وحاول مجددًا.');
      return;
    } catch (_) {
      _message('حدث خطأ أثناء تحميل قائمة الموظفين.');
      return;
    }
    if (!mounted) return;

    final activeEmployees = employees.docs
        .where((employee) => employee.data()['active'] == true)
        .toList()
      ..sort((a, b) {
        final aName = a.data()['fullName'] as String? ?? '';
        final bName = b.data()['fullName'] as String? ?? '';
        return aName.compareTo(bName);
      });

    if (activeEmployees.isEmpty) {
      _message('أضف موظفًا نشطًا قبل تسجيل راتبه.');
      return;
    }

    final draft = await showDialog<_PayrollDraft>(
      context: context,
      builder: (_) => _PayrollDialog(
        employees: activeEmployees,
        period: _selectedPeriod,
      ),
    );
    if (draft == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await _functions.httpsCallable('createPayrollRecord').call({
        'orgId': widget.orgId,
        'employeeId': draft.employeeId,
        'period': _selectedPeriod,
        'basePayCents': draft.basePayCents,
        'bonusCents': draft.bonusCents,
        'deductionCents': draft.deductionCents,
        'note': draft.note,
      });
      _message('تم تسجيل الراتب للشهر المحدد.');
    } on FirebaseFunctionsException catch (error) {
      final message = switch (error.code) {
        'already-exists' => 'يوجد راتب مسجل لهذا الموظف في هذا الشهر.',
        'permission-denied' => 'ليست لديك صلاحية إنشاء سجلات الرواتب.',
        'not-found' => 'لم يعد سجل الموظف موجودًا.',
        'invalid-argument' => error.message ?? 'تحقق من مبالغ الراتب.',
        _ => 'تعذر حفظ الراتب. تحقق من نشر خدمات Firebase.',
      };
      _message(message);
    } catch (_) {
      _message('تعذر حفظ الراتب. تحقق من الاتصال بخدمات Firebase.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _markPaid(String payrollId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تأكيد صرف الراتب'),
        content: const Text(
          'سيتم تغيير حالة هذا السجل إلى مدفوع وتسجيل وقت العملية والحساب المنفذ. هل تريد المتابعة؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('تأكيد الصرف'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await _functions.httpsCallable('markPayrollPaid').call({
        'orgId': widget.orgId,
        'payrollId': payrollId,
      });
      _message('تم تحديث حالة الراتب إلى مدفوع.');
    } on FirebaseFunctionsException catch (error) {
      final message = switch (error.code) {
        'failed-precondition' => 'تمت معالجة هذا السجل مسبقًا.',
        'permission-denied' => 'ليست لديك صلاحية صرف الرواتب.',
        'not-found' => 'سجل الراتب غير موجود.',
        _ => 'تعذر تحديث حالة الراتب.',
      };
      _message(message);
    } catch (_) {
      _message('حدث خطأ أثناء تحديث حالة الراتب.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (!_canManage && user == null) {
      return const Scaffold(
        body: Center(child: Text('انتهت جلسة الدخول. سجّل الدخول مرة أخرى.')),
      );
    }

    final Stream<QuerySnapshot<Map<String, dynamic>>> stream = _canManage
        ? _payroll.snapshots()
        : _payroll.where('uid', isEqualTo: user!.uid).snapshots();

    return Scaffold(
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: stream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _PayrollMessage(
              title: 'تعذر تحميل سجلات الرواتب',
              description:
                  'تحقق من صلاحيات Firestore ونشر قواعد القراءة ثم حاول مرة أخرى.',
              action: TextButton.icon(
                onPressed: () => setState(() {}),
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('إعادة المحاولة'),
              ),
            );
          }

          final allRows = snapshot.data?.docs ?? [];
          final records = allRows
              .where((record) => record.data()['period'] == _selectedPeriod)
              .toList()
            ..sort((a, b) {
              final aName = a.data()['employeeName'] as String? ?? '';
              final bName = b.data()['employeeName'] as String? ?? '';
              return aName.compareTo(bName);
            });

          final totalNet = records.fold<int>(
            0,
            (sum, row) =>
                sum + ((row.data()['netCents'] as num?)?.toInt() ?? 0),
          );
          final paidCount = records
              .where((row) => row.data()['status'] == 'paid')
              .length;
          final pendingCount = records.length - paidCount;

          return LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 560;
              final horizontal = narrow ? 16.0 : 28.0;
              final availableWidth =
                  (constraints.maxWidth - horizontal * 2)
                  .clamp(0.0, double.infinity)
                  .toDouble();
              final width =
                  availableWidth > 1120 ? 1120.0 : availableWidth;

              return SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: horizontal,
                  vertical: 24,
                ),
                child: Center(
                  child: SizedBox(
                    width: width,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'الرواتب',
                                    style: TextStyle(
                                      color: AppTheme.ink,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  SizedBox(height: 5),
                                  Text(
                                    'سجلات الرواتب الشهرية وحالة الصرف',
                                    style: TextStyle(
                                      color: AppTheme.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_canManage)
                              FilledButton.icon(
                                onPressed: _busy ? null : _createRecord,
                                icon: const Icon(Icons.add_rounded, size: 18),
                                label: Text(narrow ? 'إضافة' : 'تسجيل راتب'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        DropdownButtonFormField<String>(
                          value: _selectedPeriod,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'الفترة الشهرية',
                            prefixIcon: Icon(Icons.calendar_month_outlined),
                          ),
                          items: _periodOptions
                              .map(
                                (period) => DropdownMenuItem(
                                  value: period,
                                  child: Text(_periodLabel(period)),
                                ),
                              )
                              .toList(),
                          onChanged: (value) {
                            if (value != null) {
                              setState(() => _selectedPeriod = value);
                            }
                          },
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            _PayrollSummary(
                              title: _canManage
                                  ? 'إجمالي صافي الرواتب'
                                  : 'صافي مستحقاتك',
                              value: _money(totalNet),
                              note: _periodLabel(_selectedPeriod),
                              tint: AppTheme.softBlue,
                            ),
                            if (_canManage)
                              _PayrollSummary(
                                title: 'سجلات معلّقة',
                                value: pendingCount.toString(),
                                note: 'تحتاج إلى معالجة',
                                tint: AppTheme.softAmber,
                              ),
                            _PayrollSummary(
                              title: _canManage ? 'سجلات مدفوعة' : 'عدد السجلات',
                              value: _canManage
                                  ? paidCount.toString()
                                  : records.length.toString(),
                              note: _canManage ? 'تم توثيق الصرف' : 'في هذه الفترة',
                              tint: AppTheme.softGreen,
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        if (records.isEmpty)
                          _PayrollMessage(
                            title: 'لا توجد رواتب لهذه الفترة',
                            description: _canManage
                                ? 'سجّل أول راتب للموظفين النشطين في الشهر المختار.'
                                : 'لا توجد سجلات راتب مرتبطة بحسابك في هذه الفترة.',
                          )
                        else
                          ...records.map((record) {
                            final data = record.data();
                            final status = data['status'] as String? ?? 'pending';
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _PayrollRecordCard(
                                employeeName:
                                    data['employeeName'] as String? ?? 'موظف',
                                period: _periodLabel(
                                  data['period'] as String? ?? _selectedPeriod,
                                ),
                                basePay: _money(data['basePayCents']),
                                bonus: _money(data['bonusCents']),
                                deductions: _money(data['deductionCents']),
                                net: _money(data['netCents']),
                                note: data['note'] as String? ?? '',
                                paid: status == 'paid',
                                canMarkPaid: _canManage && !_busy && status == 'pending',
                                onMarkPaid: () => _markPaid(record.id),
                              ),
                            );
                          }),
                        const SizedBox(height: 8),
                        const Text(
                          'هذا القسم يحفظ المبالغ التي يدخلها المدير يدويًا. لا يتم احتساب الراتب تلقائيًا من الحضور أو الإجازات، ولا يُعد توثيق الحالة إثباتًا لتحويل مالي خارج التطبيق.',
                          style: TextStyle(
                            color: AppTheme.muted,
                            fontSize: 11,
                            height: 1.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _PayrollSummary extends StatelessWidget {
  const _PayrollSummary({
    required this.title,
    required this.value,
    required this.note,
    required this.tint,
  });

  final String title;
  final String value;
  final String note;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 150, maxWidth: 270),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppTheme.line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 36,
            decoration: BoxDecoration(
              color: tint,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                        color: AppTheme.muted, fontSize: 10)),
                const SizedBox(height: 4),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  note,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                        color: AppTheme.muted, fontSize: 9)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PayrollRecordCard extends StatelessWidget {
  const _PayrollRecordCard({
    required this.employeeName,
    required this.period,
    required this.basePay,
    required this.bonus,
    required this.deductions,
    required this.net,
    required this.note,
    required this.paid,
    required this.canMarkPaid,
    required this.onMarkPaid,
  });

  final String employeeName;
  final String period;
  final String basePay;
  final String bonus;
  final String deductions;
  final String net;
  final String note;
  final bool paid;
  final bool canMarkPaid;
  final VoidCallback onMarkPaid;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppTheme.line),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      employeeName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(period,
                        style: const TextStyle(
                            color: AppTheme.muted, fontSize: 10)),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: paid ? AppTheme.softGreen : AppTheme.softAmber,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  paid ? 'مدفوع' : 'معلّق',
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 24, color: AppTheme.line),
          Wrap(
            spacing: 24,
            runSpacing: 10,
            children: [
              _PayrollValue(label: 'الأساسي', value: basePay),
              _PayrollValue(label: 'المكافآت', value: bonus),
              _PayrollValue(label: 'الخصومات', value: deductions),
              _PayrollValue(label: 'الصافي', value: net, strong: true),
            ],
          ),
          if (note.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              note,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppTheme.muted,
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ],
          if (canMarkPaid) ...[
            const SizedBox(height: 14),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: OutlinedButton.icon(
                onPressed: onMarkPaid,
                icon: const Icon(Icons.check_circle_outline_rounded, size: 17),
                label: const Text('تأكيد الصرف'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PayrollValue extends StatelessWidget {
  const _PayrollValue({
    required this.label,
    required this.value,
    this.strong = false,
  });

  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(color: AppTheme.muted, fontSize: 10)),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppTheme.ink,
            fontSize: strong ? 15 : 12,
            fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _PayrollMessage extends StatelessWidget {
  const _PayrollMessage({
    required this.title,
    required this.description,
    this.action,
  });

  final String title;
  final String description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 34),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppTheme.line),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Column(
        children: [
          const Icon(Icons.payments_outlined,
              color: AppTheme.muted, size: 42),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(
              color: AppTheme.ink,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            description,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppTheme.muted,
              fontSize: 11,
              height: 1.5,
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: 14),
            action!,
          ],
        ],
      ),
    );
  }
}

class _PayrollDraft {
  const _PayrollDraft({
    required this.employeeId,
    required this.basePayCents,
    required this.bonusCents,
    required this.deductionCents,
    required this.note,
  });

  final String employeeId;
  final int basePayCents;
  final int bonusCents;
  final int deductionCents;
  final String note;
}

class _PayrollDialog extends StatefulWidget {
  const _PayrollDialog({
    required this.employees,
    required this.period,
  });

  final List<QueryDocumentSnapshot<Map<String, dynamic>>> employees;
  final String period;

  @override
  State<_PayrollDialog> createState() => _PayrollDialogState();
}

class _PayrollDialogState extends State<_PayrollDialog> {
  final _formKey = GlobalKey<FormState>();
  final _base = TextEditingController();
  final _bonus = TextEditingController(text: '0');
  final _deduction = TextEditingController(text: '0');
  final _note = TextEditingController();
  late String? _employeeId;

  @override
  void initState() {
    super.initState();
    _employeeId =
        widget.employees.isEmpty ? null : widget.employees.first.id;
  }

  @override
  void dispose() {
    _base.dispose();
    _bonus.dispose();
    _deduction.dispose();
    _note.dispose();
    super.dispose();
  }

  String _normalizeAmount(String value) {
    const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
    const persianDigits = '۰۱۲۳۴۵۶۷۸۹';

    return value
        .replaceAllMapped(RegExp(r'[٠-٩۰-۹]'), (match) {
          final digit = match.group(0)!;
          final arabicIndex = arabicDigits.indexOf(digit);
          final index = arabicIndex >= 0
              ? arabicIndex
              : persianDigits.indexOf(digit);
          return index.toString();
        })
        .replaceAll('٫', '.')
        .replaceAll('٬', '')
        .replaceAll(',', '.')
        .trim();
  }

  int? _parseCents(String value) {
    final normalized = _normalizeAmount(value);
    final amount = double.tryParse(normalized);
    if (amount == null ||
        !amount.isFinite ||
        amount < 0 ||
        amount > 1000000000) {
      return null;
    }
    final scaled = amount * 100;
    final rounded = scaled.round();
    if ((scaled - rounded).abs() > 0.000001) return null;
    return rounded;
  }

  String? _validateAmount(String? value, {bool isRequired = false}) {
    if ((value == null || value.trim().isEmpty) && !isRequired) return null;
    final cents = _parseCents(value ?? '');
    if (cents == null || (isRequired && cents == 0)) {
      return isRequired
          ? 'أدخل مبلغًا أساسيًا أكبر من صفر.'
          : 'أدخل مبلغًا صحيحًا أو صفرًا.';
    }
    return null;
  }

  void _submit() {
    if (!_formKey.currentState!.validate() || _employeeId == null) return;
    final baseCents = _parseCents(_base.text);
    final bonusCents = _parseCents(_bonus.text.isEmpty ? '0' : _bonus.text);
    final deductionCents =
        _parseCents(_deduction.text.isEmpty ? '0' : _deduction.text);
    if (baseCents == null || bonusCents == null || deductionCents == null) {
      return;
    }
    if (deductionCents > baseCents + bonusCents) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('الخصومات لا يمكن أن تتجاوز الأساسي والمكافآت.'),
        ),
      );
      return;
    }

    Navigator.of(context).pop(
      _PayrollDraft(
        employeeId: _employeeId!,
        basePayCents: baseCents,
        bonusCents: bonusCents,
        deductionCents: deductionCents,
        note: _note.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxContentHeight = (screenSize.height - keyboardInset - 184)
        .clamp(120.0, 560.0)
        .toDouble();

    return AlertDialog(
      title: Text('تسجيل راتب • ${widget.period}'),
      content: SizedBox(
        width: (screenSize.width * 0.88).clamp(0.0, 440.0).toDouble(),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxContentHeight),
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: _employeeId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'الموظف'),
                  items: widget.employees.map((employee) {
                    final name =
                        employee.data()['fullName'] as String? ?? 'موظف';
                    return DropdownMenuItem(
                      value: employee.id,
                      child: Text(name, overflow: TextOverflow.ellipsis),
                    );
                  }).toList(),
                  onChanged: (value) =>
                      setState(() => _employeeId = value),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _base,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(r'[0-9٠-٩۰-۹.,٫٬]'),
                    ),
                  ],
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'الراتب الأساسي (₪)',
                    hintText: 'مثال: 1250.50',
                  ),
                  validator: (value) =>
                      _validateAmount(value, isRequired: true),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _bonus,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(r'[0-9٠-٩۰-۹.,٫٬]'),
                    ),
                  ],
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'المكافآت (₪)',
                  ),
                  validator: _validateAmount,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _deduction,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(r'[0-9٠-٩۰-۹.,٫٬]'),
                    ),
                  ],
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'الخصومات (₪)',
                  ),
                  validator: _validateAmount,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _note,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.done,
                  maxLines: 2,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'ملاحظة (اختياري)',
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'يُسجّل راتب واحد لكل موظف في الشهر. تأكد من مراجعة المبالغ قبل الحفظ.',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontSize: 10,
                    height: 1.5,
                  ),
                ),
              ],
              ),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('حفظ الراتب'),
        ),
      ],
    );
  }
}
