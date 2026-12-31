import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';
import 'expense_repository.dart';

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key, required this.orgId, required this.role});

  final String orgId;
  final String role;

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  final _searchController = TextEditingController();
  String _categoryFilter = 'all';
  bool _busy = false;

  bool get _canManage =>
      ['owner', 'admin', 'manager'].contains(widget.role);
  bool get _canEditDelete => ['owner', 'admin'].contains(widget.role);

  ExpenseRepository get _repository =>
      ExpenseRepository(FirebaseFirestore.instance);

  static const categories = [
    'مواد',
    'نقل ومواصلات',
    'تشغيل',
    'خدمات',
    'صيانة',
    'أخرى',
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _addExpense() async {
    final draft = await showDialog<_ExpenseDraft>(
      context: context,
      builder: (_) => const _ExpenseDialog(),
    );
    if (draft == null || !mounted) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _message('انتهت جلسة الدخول. سجّل الدخول مرة أخرى.');
      return;
    }

    setState(() => _busy = true);
    try {
      await _repository.createExpense(
        orgId: widget.orgId,
        title: draft.title,
        category: draft.category,
        amount: draft.amount,
        expenseDate: draft.date,
        note: draft.note,
        createdBy: user.uid,
      );
      _message('تم تسجيل المصروف.');
    } on FirebaseException catch (error) {
      _message(error.code == 'permission-denied'
          ? 'ليست لديك صلاحية تسجيل المصروفات.'
          : 'تعذر حفظ المصروف. تحقق من الاتصال وحاول مجدداً.');
    } catch (_) {
      _message('حدث خطأ أثناء حفظ المصروف.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editExpense(
    String expenseId,
    Map<String, dynamic> data,
  ) async {
    final rawDate = data['expenseDate'];
    final initialDate =
        rawDate is Timestamp ? rawDate.toDate() : DateTime.now();
    final draft = await showDialog<_ExpenseDraft>(
      context: context,
      builder: (_) => _ExpenseDialog(
        initial: _ExpenseDraft(
          title: data['title'] as String? ?? '',
          category: data['category'] as String? ?? categories.last,
          amount: (data['amount'] as num?)?.toDouble() ?? 0,
          date: initialDate,
          note: data['note'] as String? ?? '',
        ),
      ),
    );
    if (draft == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await _repository.updateExpense(
        orgId: widget.orgId,
        expenseId: expenseId,
        title: draft.title,
        category: draft.category,
        amount: draft.amount,
        expenseDate: draft.date,
        note: draft.note,
      );
      _message('تم تحديث المصروف.');
    } on FirebaseException catch (error) {
      _message(error.code == 'permission-denied'
          ? 'تعديل المصروف متاح للمالك ومسؤول المؤسسة فقط.'
          : 'تعذر تحديث المصروف.');
    } catch (_) {
      _message('حدث خطأ أثناء تحديث المصروف.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteExpense(String expenseId, String title) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف المصروف'),
        content: Text(
          'هل تريد حذف المصروف ' + title + '؟ لا يمكن التراجع عن هذا الإجراء.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await _repository.deleteExpense(
        orgId: widget.orgId,
        expenseId: expenseId,
      );
      _message('تم حذف المصروف.');
    } on FirebaseException catch (error) {
      _message(error.code == 'permission-denied'
          ? 'الحذف متاح للمالك ومسؤول المؤسسة فقط.'
          : 'تعذر حذف المصروف.');
    } catch (_) {
      _message('حدث خطأ أثناء حذف المصروف.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _normalizeSearchText(String value) {
    const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
    const persianDigits = '۰۱۲۳۴۵۶۷۸۹';

    return value
        .toLowerCase()
        .replaceAllMapped(RegExp(r'[٠-٩۰-۹]'), (match) {
          final digit = match.group(0)!;
          final arabicIndex = arabicDigits.indexOf(digit);
          final index = arabicIndex >= 0
              ? arabicIndex
              : persianDigits.indexOf(digit);
          return index.toString();
        })
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
        .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  bool _matches(Map<String, dynamic> data) {
    final category = data['category'] as String? ?? 'أخرى';
    if (_categoryFilter != 'all' && category != _categoryFilter) return false;
    final query = _normalizeSearchText(_searchController.text);
    if (query.isEmpty) return true;
    final haystack = [
      data['title'],
      data['category'],
      data['note'],
    ].whereType<String>().join(' ');
    final normalizedHaystack = _normalizeSearchText(haystack);
    return normalizedHaystack.contains(query);
  }

  String _dateLabel(dynamic value) {
    if (value is! Timestamp) return '—';
    final date = value.toDate();
    return date.day.toString().padLeft(2, '0') +
        '/' +
        date.month.toString().padLeft(2, '0') +
        '/' +
        date.year.toString();
  }

  @override
  Widget build(BuildContext context) {
    if (!_canManage) {
      return const Scaffold(
        body: Center(
          child: Text('لا تملك صلاحية عرض المصروفات.'),
        ),
      );
    }

    return Scaffold(
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _repository.watchExpenses(widget.orgId),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _ExpensesEmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'تعذر تحميل المصروفات',
              description:
                  'تحقق من الاتصال وقواعد Firestore ثم حاول مرة أخرى.',
              action: TextButton.icon(
                onPressed: () => setState(() {}),
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('إعادة المحاولة'),
              ),
            );
          }

          final allExpenses = snapshot.data?.docs ?? [];
          final expenses = allExpenses
              .where((item) => _matches(item.data()))
              .toList()
            ..sort((a, b) {
              final aDate = a.data()['expenseDate'];
              final bDate = b.data()['expenseDate'];
              final aMillis =
                  aDate is Timestamp ? aDate.millisecondsSinceEpoch : 0;
              final bMillis =
                  bDate is Timestamp ? bDate.millisecondsSinceEpoch : 0;
              return bMillis.compareTo(aMillis);
            });
          final total = allExpenses.fold<double>(
            0,
            (sum, item) =>
                sum + ((item.data()['amount'] as num?)?.toDouble() ?? 0),
          );

          return LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 520;
              final horizontal = narrow ? 16.0 : 28.0;
              final availableWidth =
                  (constraints.maxWidth - horizontal * 2)
                  .clamp(0.0, double.infinity)
                  .toDouble();
              final maxWidth =
                  availableWidth > 1120 ? 1120.0 : availableWidth;

              return SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: horizontal,
                  vertical: 24,
                ),
                child: Center(
                  child: SizedBox(
                    width: maxWidth,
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
                                    'المصروفات',
                                    style: TextStyle(
                                      color: AppTheme.ink,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  SizedBox(height: 5),
                                  Text(
                                    'تسجيل ومتابعة تكاليف المؤسسة',
                                    style: TextStyle(
                                      color: AppTheme.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            FilledButton.icon(
                              onPressed: _busy ? null : _addExpense,
                              icon: const Icon(Icons.add_rounded, size: 18),
                              label: Text(narrow ? 'إضافة' : 'مصروف جديد'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        _ExpenseTotalCard(
                          total: total,
                          count: allExpenses.length,
                        ),
                        const SizedBox(height: 18),
                        LayoutBuilder(
                          builder: (context, inner) {
                            if (inner.maxWidth < 520) {
                              return Column(
                                children: [
                                  _searchField(),
                                  const SizedBox(height: 10),
                                  _categoryField(),
                                ],
                              );
                            }
                            return Row(
                              children: [
                                Expanded(child: _searchField()),
                                const SizedBox(width: 12),
                                SizedBox(width: 180, child: _categoryField()),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        if (expenses.isEmpty)
                          _ExpensesEmptyState(
                            icon: allExpenses.isEmpty
                                ? Icons.receipt_long_outlined
                                : Icons.search_off_rounded,
                            title: allExpenses.isEmpty
                                ? 'لا توجد مصروفات مسجلة'
                                : 'لا توجد نتائج مطابقة',
                            description: allExpenses.isEmpty
                                ? 'أضف أول مصروف لتبدأ متابعة التكاليف.'
                                : 'جرّب تغيير البحث أو التصنيف.',
                          )
                        else
                          ...expenses.map((expense) {
                            final data = expense.data();
                            final amount =
                                (data['amount'] as num?)?.toDouble() ?? 0;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _ExpenseCard(
                                title: data['title'] as String? ?? 'مصروف',
                                category:
                                    data['category'] as String? ?? 'أخرى',
                                amount: amount,
                                date: _dateLabel(data['expenseDate']),
                                note: data['note'] as String? ?? '',
                                canEditDelete: _canEditDelete,
                                busy: _busy,
                                onEdit: () =>
                                    _editExpense(expense.id, data),
                                onDelete: () => _deleteExpense(
                                  expense.id,
                                  data['title'] as String? ?? 'المصروف',
                                ),
                              ),
                            );
                          }),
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

  Widget _searchField() => TextField(
        controller: _searchController,
        textInputAction: TextInputAction.search,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          hintText: 'ابحث باسم المصروف أو التفاصيل',
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: _searchController.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'مسح البحث',
                  onPressed: () => setState(_searchController.clear),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
          isDense: true,
        ),
      );

  Widget _categoryField() => DropdownButtonFormField<String>(
        value: _categoryFilter,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'التصنيف', isDense: true),
        items: const [
          DropdownMenuItem(value: 'all', child: Text('كل التصنيفات')),
          DropdownMenuItem(value: 'مواد', child: Text('مواد')),
          DropdownMenuItem(value: 'نقل ومواصلات', child: Text('نقل ومواصلات')),
          DropdownMenuItem(value: 'تشغيل', child: Text('تشغيل')),
          DropdownMenuItem(value: 'خدمات', child: Text('خدمات')),
          DropdownMenuItem(value: 'صيانة', child: Text('صيانة')),
          DropdownMenuItem(value: 'أخرى', child: Text('أخرى')),
        ],
        onChanged: (value) =>
            setState(() => _categoryFilter = value ?? 'all'),
      );
}

class _ExpenseTotalCard extends StatelessWidget {
  const _ExpenseTotalCard({required this.total, required this.count});

  final double total;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.softBlue,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFDCE4EB)),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.8),
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(
              Icons.account_balance_wallet_outlined,
              color: AppTheme.primary,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'إجمالي المصروفات المسجلة',
                  style: TextStyle(color: AppTheme.muted, fontSize: 11),
                ),
                const SizedBox(height: 5),
                Text(
                  total.toStringAsFixed(2) + ' ₪',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 23,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  count.toString() + ' سجل',
                  style: const TextStyle(color: AppTheme.muted, fontSize: 10),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpenseCard extends StatelessWidget {
  const _ExpenseCard({
    required this.title,
    required this.category,
    required this.amount,
    required this.date,
    required this.note,
    required this.canEditDelete,
    required this.busy,
    required this.onEdit,
    required this.onDelete,
  });

  final String title;
  final String category;
  final double amount;
  final String date;
  final String note;
  final bool canEditDelete;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: AppTheme.softAmber,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.receipt_long_outlined,
                color: AppTheme.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.ink,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    category + '  •  ' + date,
                    style: const TextStyle(
                      color: AppTheme.muted,
                      fontSize: 10,
                    ),
                  ),
                  if (note.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      note,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 11,
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                amount.toStringAsFixed(2) + ' ₪',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: const TextStyle(
                  color: AppTheme.ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (canEditDelete)
              PopupMenuButton<String>(
                enabled: !busy,
                tooltip: 'إجراءات المصروف',
                onSelected: (action) {
                  if (action == 'edit') onEdit();
                  if (action == 'delete') onDelete();
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'edit', child: Text('تعديل')),
                  PopupMenuItem(value: 'delete', child: Text('حذف')),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _ExpensesEmptyState extends StatelessWidget {
  const _ExpensesEmptyState({
    required this.icon,
    required this.title,
    required this.description,
    this.action,
  });

  final IconData icon;
  final String title;
  final String description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 38),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppTheme.line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Icon(icon, size: 42, color: AppTheme.muted),
          const SizedBox(height: 14),
          Text(
            title,
            style: const TextStyle(
              color: AppTheme.ink,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            description,
            style: const TextStyle(
              color: AppTheme.muted,
              fontSize: 12,
              height: 1.5,
            ),
            textAlign: TextAlign.center,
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

class _ExpenseDraft {
  const _ExpenseDraft({
    required this.title,
    required this.category,
    required this.amount,
    required this.date,
    required this.note,
  });

  final String title;
  final String category;
  final double amount;
  final DateTime date;
  final String note;
}

class _ExpenseDialog extends StatefulWidget {
  const _ExpenseDialog({this.initial});

  final _ExpenseDraft? initial;

  @override
  State<_ExpenseDialog> createState() => _ExpenseDialogState();
}

class _ExpenseDialogState extends State<_ExpenseDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _amount;
  late final TextEditingController _note;
  late String _category;
  late DateTime _date;

  static const categories = [
    'مواد',
    'نقل ومواصلات',
    'تشغيل',
    'خدمات',
    'صيانة',
    'أخرى',
  ];

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.initial?.title ?? '');
    _amount = TextEditingController(
      text: widget.initial == null
          ? ''
          : widget.initial!.amount.toStringAsFixed(2),
    );
    _note = TextEditingController(text: widget.initial?.note ?? '');
    _category = widget.initial?.category ?? categories.first;
    _date = widget.initial?.date ?? DateTime.now();
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  String _dateLabel(DateTime date) =>
      date.day.toString().padLeft(2, '0') +
      '/' +
      date.month.toString().padLeft(2, '0') +
      '/' +
      date.year.toString();

  Future<void> _pickDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (selected != null && mounted) setState(() => _date = selected);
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

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final amount = double.tryParse(_normalizeAmount(_amount.text));
    if (amount == null || !amount.isFinite || amount <= 0) return;
    Navigator.of(context).pop(
      _ExpenseDraft(
        title: _title.text.trim(),
        category: _category,
        amount: amount,
        date: _date,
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
    final editing = widget.initial != null;
    return AlertDialog(
      title: Text(editing ? 'تعديل المصروف' : 'تسجيل مصروف جديد'),
      content: SizedBox(
        width: (screenSize.width * 0.88)
            .clamp(0.0, 440.0)
            .toDouble(),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxContentHeight),
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _title,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'اسم المصروف',
                    prefixIcon: Icon(Icons.receipt_long_outlined),
                  ),
                  validator: (value) =>
                      value == null || value.trim().length < 2
                          ? 'أدخل اسم المصروف.'
                          : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _amount,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩۰-۹.,٫٬]')),
                  ],
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'المبلغ بالشيكل',
                    prefixIcon: Icon(Icons.payments_outlined),
                    suffixText: '₪',
                  ),
                  validator: (value) {
                    final amount = double.tryParse(
                      _normalizeAmount(value ?? ''),
                    );
                    return amount == null || !amount.isFinite || amount <= 0
                        ? 'أدخل مبلغًا صحيحًا أكبر من صفر.'
                        : null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _category,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'التصنيف'),
                  items: categories
                      .map(
                        (category) => DropdownMenuItem(
                          value: category,
                          child: Text(category),
                        ),
                      )
                      .toList(),
                  onChanged: (value) =>
                      setState(() => _category = value ?? categories.first),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.calendar_today_outlined, size: 17),
                    label: Text('التاريخ: ' + _dateLabel(_date)),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _note,
                  textCapitalization: TextCapitalization.sentences,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'ملاحظات (اختياري)',
                    alignLabelWithHint: true,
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
          child: Text(editing ? 'حفظ التعديلات' : 'تسجيل المصروف'),
        ),
      ],
    );
  }
}
