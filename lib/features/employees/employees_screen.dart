import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';
import 'employee_invitation_repository.dart';
import 'employee_repository.dart';

class EmployeesScreen extends StatefulWidget {
  const EmployeesScreen({super.key, required this.orgId, required this.role});

  final String orgId;
  final String role;

  @override
  State<EmployeesScreen> createState() => _EmployeesScreenState();
}

class _EmployeesScreenState extends State<EmployeesScreen> {
  final _searchController = TextEditingController();
  String _statusFilter = 'all';
  bool _busy = false;

  bool get _canManage =>
      ['owner', 'admin', 'manager'].contains(widget.role);
  bool get _canDelete => ['owner', 'admin'].contains(widget.role);

  EmployeeRepository get _repository =>
      EmployeeRepository(FirebaseFirestore.instance);

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _addEmployee() async {
    final draft = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const _EmployeeFormDialog(),
    );
    if (draft == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await _repository.createEmployee(
        orgId: widget.orgId,
        fullName: draft['fullName']!,
        phone: draft['phone']!,
        jobTitle: draft['jobTitle']!,
      );
      _showMessage('تمت إضافة الموظف بنجاح.');
    } on FirebaseException catch (e) {
      _showMessage(e.code == 'permission-denied'
          ? 'ليس لديك صلاحية إضافة موظفين. تحقق من دورك وقواعد Firestore.'
          : 'تعذر حفظ الموظف. تحقق من الاتصال وحاول مجدداً.');
    } catch (_) {
      _showMessage('حدث خطأ غير متوقع أثناء إضافة الموظف.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _inviteEmployee() async {
    final draft = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const _EmployeeInviteDialog(),
    );
    if (draft == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final inviteCode = await EmployeeInvitationRepository(
        FirebaseFunctions.instanceFor(region: 'us-central1'),
      ).createInvite(
        orgId: widget.orgId,
        email: draft['email']!,
        fullName: draft['fullName']!,
        phone: draft['phone']!,
        jobTitle: draft['jobTitle']!,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('تم إنشاء رمز الدعوة'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'أرسل هذا الرمز للموظف عبر قناة خاصة. يجب أن ينشئ حسابًا '
                  'بالبريد نفسه ويتحقق من بريده قبل قبول الدعوة.',
                  style: TextStyle(fontSize: 12, height: 1.6),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.canvas,
                    border: Border.all(color: AppTheme.line),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: SelectableText(
                      inviteCode,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppTheme.ink,
                        fontSize: 11,
                        height: 1.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'صلاحية الرمز 7 أيام، ويُستخدم مرة واحدة فقط.',
                  style: TextStyle(color: AppTheme.muted, fontSize: 11),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('إغلاق'),
            ),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: inviteCode));
                if (!dialogContext.mounted) return;
                Navigator.of(dialogContext).pop();
                _showMessage('تم نسخ رمز الدعوة.');
              },
              icon: const Icon(Icons.copy_rounded, size: 17),
              label: const Text('نسخ الرمز'),
            ),
          ],
        ),
      );
    } on FirebaseFunctionsException catch (error) {
      final message = switch (error.code) {
        'permission-denied' => 'ليس لديك صلاحية إرسال الدعوات.',
        'already-exists' => 'توجد عضوية أو دعوة سارية لهذا البريد.',
        'invalid-argument' => 'تحقق من الاسم والبريد والمسمى الوظيفي.',
        'unauthenticated' => 'انتهت جلسة الدخول. سجّل الدخول مجددًا.',
        'failed-precondition' => error.message ?? 'تعذر إنشاء الدعوة بهذه البيانات.',
        _ => 'تعذر إنشاء الدعوة. تحقق من الاتصال وإعدادات خادم Firebase.',
      };
      _showMessage(message);
    } catch (_) {
      _showMessage('تعذر إنشاء الدعوة. تأكد من نشر خدمات Firebase Functions.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revokeEmployeeInvite() async {
    final email = await showDialog<String>(
      context: context,
      builder: (_) => const _RevokeEmployeeInviteDialog(),
    );
    if (email == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await EmployeeInvitationRepository(
        FirebaseFunctions.instanceFor(region: 'us-central1'),
      ).revokeInvite(
        orgId: widget.orgId,
        email: email,
      );
      _showMessage('تم إلغاء الدعوة وإبطال رمزها.');
    } on FirebaseFunctionsException catch (error) {
      final message = switch (error.code) {
        'not-found' => 'لا توجد دعوة لهذا البريد الإلكتروني.',
        'failed-precondition' => 'الدعوة لم تعد معلّقة أو سبق إلغاؤها.',
        'permission-denied' => 'لا تملك صلاحية إلغاء هذه الدعوة.',
        'invalid-argument' => 'تحقق من عنوان البريد الإلكتروني.',
        _ => 'تعذر إلغاء الدعوة. تحقق من نشر خدمات Firebase.',
      };
      _showMessage(message);
    } catch (_) {
      _showMessage('تعذر إلغاء الدعوة. تحقق من الاتصال وحاول مجددًا.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editEmployee(
    String employeeId,
    Map<String, dynamic> data,
  ) async {
    final draft = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _EmployeeFormDialog(
        initial: {
          'fullName': data['fullName'] as String? ?? '',
          'phone': data['phone'] as String? ?? '',
          'jobTitle': data['jobTitle'] as String? ?? '',
        },
      ),
    );
    if (draft == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await _repository.updateEmployee(
        orgId: widget.orgId,
        employeeId: employeeId,
        fullName: draft['fullName']!,
        phone: draft['phone']!,
        jobTitle: draft['jobTitle']!,
      );
      _showMessage('تم تحديث بيانات الموظف.');
    } on FirebaseException catch (e) {
      _showMessage(e.code == 'permission-denied'
          ? 'ليس لديك صلاحية تعديل هذا الموظف.'
          : 'تعذر تحديث الموظف. حاول مجدداً.');
    } catch (_) {
      _showMessage('حدث خطأ أثناء تحديث الموظف.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleEmployee(String employeeId, bool active) async {
    setState(() => _busy = true);
    try {
      await _repository.setEmployeeActive(
        orgId: widget.orgId,
        employeeId: employeeId,
        active: !active,
      );
      _showMessage(active ? 'تم إيقاف الموظف.' : 'تم تفعيل الموظف.');
    } on FirebaseException catch (e) {
      _showMessage(e.code == 'permission-denied'
          ? 'ليس لديك صلاحية تغيير حالة الموظف.'
          : 'تعذر تغيير حالة الموظف.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteEmployee(String employeeId, String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف الموظف'),
        content: Text('هل تريد حذف سجل «$name»؟ لا يمكن التراجع عن هذا الإجراء.'),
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
      await _repository.deleteEmployee(
        orgId: widget.orgId,
        employeeId: employeeId,
      );
      _showMessage('تم حذف سجل الموظف.');
    } on FirebaseException catch (e) {
      _showMessage(e.code == 'permission-denied'
          ? 'الحذف متاح للمالك ومسؤول المؤسسة فقط.'
          : 'تعذر حذف الموظف.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _matches(Map<String, dynamic> data) {
    final active = data['active'] == true;
    if (_statusFilter == 'active' && !active) return false;
    if (_statusFilter == 'inactive' && active) return false;
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) return true;
    final haystack = [
      data['fullName'],
      data['phone'],
      data['jobTitle'],
    ].whereType<String>().join(' ').toLowerCase();
    return haystack.contains(query);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _repository.watchEmployees(widget.orgId),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return const _EmployeesEmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'تعذر تحميل قائمة الموظفين',
              description:
                  'تحقق من اتصال الإنترنت وصلاحيات Firestore ثم حاول مرة أخرى.',
            );
          }

          final allEmployees = snapshot.data?.docs ?? [];
          final employees =
              allEmployees.where((doc) => _matches(doc.data())).toList()
                ..sort((a, b) {
                  final aName = a.data()['fullName'] as String? ?? '';
                  final bName = b.data()['fullName'] as String? ?? '';
                  return aName.toLowerCase().compareTo(bName.toLowerCase());
                });
          final activeCount = allEmployees
              .where((doc) => doc.data()['active'] == true)
              .length;

          return LayoutBuilder(
            builder: (context, constraints) {
              final maxWidth = constraints.maxWidth > 1120
                  ? 1120.0
                  : constraints.maxWidth;
              return SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: constraints.maxWidth < 500 ? 16 : 28,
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
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'فريق العمل',
                                    style: TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      color: AppTheme.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    '${allEmployees.length} موظف • $activeCount نشط',
                                    style: const TextStyle(
                                      color: AppTheme.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_canManage)
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  FilledButton.icon(
                                    onPressed: _busy ? null : _addEmployee,
                                    icon: const Icon(Icons.add_rounded, size: 18),
                                    label: const Text('إضافة موظف'),
                                  ),
                                  const SizedBox(height: 6),
                                  OutlinedButton.icon(
                                    onPressed: _busy ? null : _inviteEmployee,
                                    icon: const Icon(
                                      Icons.mail_outline_rounded,
                                      size: 17,
                                    ),
                                    label: const Text('دعوة موظف'),
                                  ),
                                  const SizedBox(height: 6),
                                  OutlinedButton.icon(
                                    onPressed:
                                        _busy ? null : _revokeEmployeeInvite,
                                    icon: const Icon(
                                      Icons.mail_lock_outlined,
                                      size: 17,
                                    ),
                                    label: const Text('إلغاء دعوة'),
                                  ),
                                ],
                              ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _searchController,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  hintText: 'ابحث بالاسم أو الهاتف أو الوظيفة',
                                  prefixIcon: Icon(Icons.search_rounded),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            SizedBox(
                              width: constraints.maxWidth < 420 ? 112 : 148,
                              child: DropdownButtonFormField<String>(
                                value: _statusFilter,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'الحالة',
                                  isDense: true,
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'all',
                                    child: Text('الكل'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'active',
                                    child: Text('نشط'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'inactive',
                                    child: Text('متوقف'),
                                  ),
                                ],
                                onChanged: (value) => setState(
                                  () => _statusFilter = value ?? 'all',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        if (employees.isEmpty)
                          _EmployeesEmptyState(
                            icon: allEmployees.isEmpty
                                ? Icons.groups_outlined
                                : Icons.search_off_rounded,
                            title: allEmployees.isEmpty
                                ? 'لا يوجد موظفون بعد'
                                : 'لا توجد نتائج مطابقة',
                            description: allEmployees.isEmpty
                                ? 'ابدأ بإضافة أول موظف إلى فريق العمل.'
                                : 'جرّب تغيير كلمات البحث أو عامل التصفية.',
                          )
                        else
                          ...employees.map((employee) {
                            final data = employee.data();
                            final name =
                                data['fullName'] as String? ?? 'موظف بدون اسم';
                            final title =
                                data['jobTitle'] as String? ?? 'غير محدد';
                            final phone = data['phone'] as String? ?? '';
                            final email = data['email'] as String? ?? '';
                            final accountLinked = data['uid'] is String &&
                                (data['uid'] as String).isNotEmpty;
                            final active = data['active'] == true;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _EmployeeCard(
                                name: name,
                                jobTitle: title,
                                phone: phone,
                                email: email,
                                accountLinked: accountLinked,
                                active: active,
                                canManage: _canManage,
                                canDelete: _canDelete,
                                busy: _busy,
                                onEdit: () =>
                                    _editEmployee(employee.id, data),
                                onToggle: () =>
                                    _toggleEmployee(employee.id, active),
                                onDelete: () =>
                                    _deleteEmployee(employee.id, name),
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
}

class _EmployeeCard extends StatelessWidget {
  const _EmployeeCard({
    required this.name,
    required this.jobTitle,
    required this.phone,
    required this.email,
    required this.accountLinked,
    required this.active,
    required this.canManage,
    required this.canDelete,
    required this.busy,
    required this.onEdit,
    required this.onToggle,
    required this.onDelete,
  });

  final String name;
  final String jobTitle;
  final String phone;
  final String email;
  final bool accountLinked;
  final bool active;
  final bool canManage;
  final bool canDelete;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppTheme.softBlue,
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(
                Icons.person_outline_rounded,
                color: AppTheme.primary,
              ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      color: AppTheme.ink,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    [
                      jobTitle,
                      if (phone.isNotEmpty) phone,
                    ].join('  •  '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.muted,
                      fontSize: 11,
                    ),
                  ),
                  if (email.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          accountLinked
                              ? Icons.link_rounded
                              : Icons.link_off_rounded,
                          size: 12,
                          color: accountLinked
                              ? const Color(0xFF66836F)
                              : AppTheme.muted,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          accountLinked ? 'حساب مرتبط' : 'سجل بدون حساب',
                          style: TextStyle(
                            color: accountLinked
                                ? const Color(0xFF66836F)
                                : AppTheme.muted,
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: active ? AppTheme.softGreen : AppTheme.canvas,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                active ? 'نشط' : 'متوقف',
                style: TextStyle(
                  color: active
                      ? const Color(0xFF52745D)
                      : AppTheme.muted,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (canManage)
              PopupMenuButton<String>(
                enabled: !busy,
                tooltip: 'إجراءات الموظف',
                onSelected: (action) {
                  switch (action) {
                    case 'edit':
                      onEdit();
                      break;
                    case 'toggle':
                      onToggle();
                      break;
                    case 'delete':
                      onDelete();
                      break;
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'edit',
                    child: Text('تعديل البيانات'),
                  ),
                  PopupMenuItem(
                    value: 'toggle',
                    child: Text(active ? 'إيقاف الموظف' : 'تفعيل الموظف'),
                  ),
                  if (canDelete)
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text('حذف الموظف'),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _EmployeesEmptyState extends StatelessWidget {
  const _EmployeesEmptyState({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 42),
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
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppTheme.muted,
              fontSize: 12,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmployeeFormDialog extends StatefulWidget {
  const _EmployeeFormDialog({this.initial});

  final Map<String, String>? initial;

  @override
  State<_EmployeeFormDialog> createState() => _EmployeeFormDialogState();
}

class _EmployeeFormDialogState extends State<_EmployeeFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _jobTitle;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initial?['fullName'] ?? '');
    _phone = TextEditingController(text: widget.initial?['phone'] ?? '');
    _jobTitle = TextEditingController(text: widget.initial?['jobTitle'] ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _jobTitle.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop({
      'fullName': _name.text.trim(),
      'phone': _phone.text.trim(),
      'jobTitle': _jobTitle.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.initial != null;
    return AlertDialog(
      title: Text(isEditing ? 'تعديل بيانات الموظف' : 'إضافة موظف جديد'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'الاسم الكامل'),
                  validator: (value) =>
                      value == null || value.trim().length < 2
                          ? 'أدخل اسم الموظف.'
                          : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'رقم الهاتف'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _jobTitle,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(labelText: 'المسمى الوظيفي'),
                  validator: (value) =>
                      value == null || value.trim().isEmpty
                          ? 'أدخل المسمى الوظيفي.'
                          : null,
                  onFieldSubmitted: (_) => _submit(),
                ),
              ],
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
          child: Text(isEditing ? 'حفظ التعديلات' : 'حفظ الموظف'),
        ),
      ],
    );
  }
}

class _RevokeEmployeeInviteDialog extends StatefulWidget {
  const _RevokeEmployeeInviteDialog();

  @override
  State<_RevokeEmployeeInviteDialog> createState() =>
      _RevokeEmployeeInviteDialogState();
}

class _RevokeEmployeeInviteDialogState
    extends State<_RevokeEmployeeInviteDialog> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(_email.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('إلغاء دعوة موظف'),
      content: SizedBox(
        width: 400,
        child: Form(
          key: _formKey,
          child: TextFormField(
            controller: _email,
            autofocus: true,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              labelText: 'البريد الإلكتروني الذي استلم الدعوة',
            ),
            validator: (value) {
              final email = value?.trim() ?? '';
              return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                      .hasMatch(email)
                  ? null
                  : 'أدخل بريدًا إلكترونيًا صحيحًا.';
            },
            onFieldSubmitted: (_) => _submit(),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('رجوع'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('إبطال الرمز'),
        ),
      ],
    );
  }
}

class _EmployeeInviteDialog extends StatefulWidget {
  const _EmployeeInviteDialog();

  @override
  State<_EmployeeInviteDialog> createState() => _EmployeeInviteDialogState();
}

class _EmployeeInviteDialogState extends State<_EmployeeInviteDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _jobTitle = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _jobTitle.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop({
      'fullName': _name.text.trim(),
      'email': _email.text.trim(),
      'phone': _phone.text.trim(),
      'jobTitle': _jobTitle.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('دعوة موظف للانضمام'),
      content: SizedBox(
        width: 440,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'اسم الموظف'),
                  validator: (value) =>
                      value == null || value.trim().length < 2
                          ? 'أدخل اسمًا صحيحًا.'
                          : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'البريد الإلكتروني',
                  ),
                  validator: (value) {
                    final email = value?.trim() ?? '';
                    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                            .hasMatch(email)
                        ? null
                        : 'أدخل بريدًا إلكترونيًا صحيحًا.';
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف (اختياري)',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _jobTitle,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'المسمى الوظيفي',
                  ),
                  validator: (value) =>
                      value == null || value.trim().length < 2
                          ? 'أدخل المسمى الوظيفي.'
                          : null,
                  onFieldSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 12),
                const Text(
                  'سيُنشأ حساب الموظف عند قبول الرمز من حساب موثّق بالبريد نفسه.',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontSize: 11,
                    height: 1.5,
                  ),
                ),
              ],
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
          child: const Text('إنشاء الدعوة'),
        ),
      ],
    );
  }
}

)
                            .hasMatch(email)
                        ? null
                        : 'أدخل بريدًا إلكترونيًا صحيحًا.';
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف (اختياري)',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _jobTitle,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'المسمى الوظيفي',
                  ),
                  validator: (value) =>
                      value == null || value.trim().length < 2
                          ? 'أدخل المسمى الوظيفي.'
                          : null,
                  onFieldSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 12),
                const Text(
                  'سيُنشأ حساب الموظف عند قبول الرمز من حساب موثّق بالبريد نفسه.',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontSize: 11,
                    height: 1.5,
                  ),
                ),
              ],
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
          child: const Text('إنشاء الدعوة'),
        ),
      ],
    );
  }
}

)
                      .hasMatch(email)
                  ? null
                  : 'أدخل بريدًا إلكترونيًا صحيحًا.';
            },
            onFieldSubmitted: (_) => _submit(),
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
          child: const Text('إبطال الرمز'),
        ),
      ],
    );
  }
}

class _EmployeeInviteDialog extends StatefulWidget {
  const _EmployeeInviteDialog();

  @override
  State<_EmployeeInviteDialog> createState() => _EmployeeInviteDialogState();
}

class _EmployeeInviteDialogState extends State<_EmployeeInviteDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _jobTitle = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _jobTitle.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop({
      'fullName': _name.text.trim(),
      'email': _email.text.trim(),
      'phone': _phone.text.trim(),
      'jobTitle': _jobTitle.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('دعوة موظف للانضمام'),
      content: SizedBox(
        width: 440,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'اسم الموظف'),
                  validator: (value) =>
                      value == null || value.trim().length < 2
                          ? 'أدخل اسمًا صحيحًا.'
                          : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'البريد الإلكتروني',
                  ),
                  validator: (value) {
                    final email = value?.trim() ?? '';
                    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                            .hasMatch(email)
                        ? null
                        : 'أدخل بريدًا إلكترونيًا صحيحًا.';
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف (اختياري)',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _jobTitle,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'المسمى الوظيفي',
                  ),
                  validator: (value) =>
                      value == null || value.trim().length < 2
                          ? 'أدخل المسمى الوظيفي.'
                          : null,
                  onFieldSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 12),
                const Text(
                  'سيُنشأ حساب الموظف عند قبول الرمز من حساب موثّق بالبريد نفسه.',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontSize: 11,
                    height: 1.5,
                  ),
                ),
              ],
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
          child: const Text('إنشاء الدعوة'),
        ),
      ],
    );
  }
}

)
                            .hasMatch(email)
                        ? null
                        : 'أدخل بريدًا إلكترونيًا صحيحًا.';
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف (اختياري)',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _jobTitle,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'المسمى الوظيفي',
                  ),
                  validator: (value) =>
                      value == null || value.trim().length < 2
                          ? 'أدخل المسمى الوظيفي.'
                          : null,
                  onFieldSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 12),
                const Text(
                  'سيُنشأ حساب الموظف عند قبول الرمز من حساب موثّق بالبريد نفسه.',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontSize: 11,
                    height: 1.5,
                  ),
                ),
              ],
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
          child: const Text('إنشاء الدعوة'),
        ),
      ],
    );
  }
}

