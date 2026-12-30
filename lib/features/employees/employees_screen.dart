import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'employee_repository.dart';

class EmployeesScreen extends StatefulWidget {
  const EmployeesScreen({super.key, required this.orgId, required this.role});

  final String orgId;
  final String role;

  @override
  State<EmployeesScreen> createState() => _EmployeesScreenState();
}

class _EmployeesScreenState extends State<EmployeesScreen> {
  bool _busy = false;

  bool get _canManage =>
      ['owner', 'admin', 'manager'].contains(widget.role);
  bool get _canDelete => ['owner', 'admin'].contains(widget.role);

  EmployeeRepository get _repository =>
      EmployeeRepository(FirebaseFirestore.instance);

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إدارة الموظفين')),
      floatingActionButton: _canManage
          ? FloatingActionButton.extended(
              onPressed: _busy ? null : _addEmployee,
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('إضافة موظف'),
            )
          : null,
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _repository.watchEmployees(widget.orgId),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return const _EmployeesMessage(
              icon: Icons.cloud_off_rounded,
              message:
                  'تعذر تحميل الموظفين. تحقق من اتصال الإنترنت وصلاحيات Firestore.',
            );
          }
          final employees = snapshot.data?.docs ?? [];
          if (employees.isEmpty) {
            return const _EmployeesMessage(
              icon: Icons.groups_2_outlined,
              message: 'لا يوجد موظفون بعد.',
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            itemCount: employees.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final employee = employees[index];
              final data = employee.data();
              final name = data['fullName'] as String? ?? 'موظف بدون اسم';
              final jobTitle = data['jobTitle'] as String? ?? 'غير محدد';
              final phone = data['phone'] as String? ?? '';
              final active = data['active'] == true;

              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor:
                        Theme.of(context).colorScheme.primaryContainer,
                    child: const Icon(Icons.badge_outlined),
                  ),
                  title: Text(
                    name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text([
                    jobTitle,
                    if (phone.isNotEmpty) phone,
                    active ? 'نشط' : 'متوقف',
                  ].join(' • ')),
                  trailing: _canManage
                      ? PopupMenuButton<String>(
                          enabled: !_busy,
                          onSelected: (action) {
                            switch (action) {
                              case 'edit':
                                _editEmployee(employee.id, data);
                                break;
                              case 'toggle':
                                _toggleEmployee(employee.id, active);
                                break;
                              case 'delete':
                                _deleteEmployee(employee.id, name);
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
                            if (_canDelete)
                              const PopupMenuItem(
                                value: 'delete',
                                child: Text('حذف الموظف'),
                              ),
                          ],
                        )
                      : Icon(
                          active ? Icons.check_circle : Icons.pause_circle,
                          color: active ? Colors.green : Colors.grey,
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

class _EmployeesMessage extends StatelessWidget {
  const _EmployeesMessage({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 14),
            Text(message, textAlign: TextAlign.center),
          ],
        ),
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
      title: Text(isEditing ? 'تعديل الموظف' : 'إضافة موظف'),
      content: Form(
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
