import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'employee_repository.dart';

class EmployeesScreen extends StatefulWidget {
  const EmployeesScreen({super.key, required this.orgId});

  final String orgId;

  @override
  State<EmployeesScreen> createState() => _EmployeesScreenState();
}

class _EmployeesScreenState extends State<EmployeesScreen> {
  bool _creating = false;

  Future<void> _addEmployee() async {
    final draft = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const _EmployeeFormDialog(),
    );
    if (draft == null || !mounted) return;

    setState(() => _creating = true);
    try {
      await EmployeeRepository(FirebaseFirestore.instance).createEmployee(
        orgId: widget.orgId,
        fullName: draft['fullName']!,
        phone: draft['phone']!,
        jobTitle: draft['jobTitle']!,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تمت إضافة الموظف بنجاح.')),
        );
      }
    } on FirebaseException catch (e) {
      if (mounted) {
        final message = e.code == 'permission-denied'
            ? 'ليس لديك صلاحية إضافة موظفين. تأكد من دورك وقواعد Firestore.'
            : 'تعذر حفظ الموظف. تحقق من الاتصال وحاول مجدداً.';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('حدث خطأ غير متوقع أثناء إضافة الموظف.')),
        );
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إدارة الموظفين')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _creating ? null : _addEmployee,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('إضافة موظف'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: EmployeeRepository(FirebaseFirestore.instance)
            .watchEmployees(widget.orgId),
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
              message: 'لا يوجد موظفون بعد. اضغط «إضافة موظف» للبدء.',
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            itemCount: employees.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final data = employees[index].data();
              final name = data['fullName'] as String? ?? 'موظف بدون اسم';
              final jobTitle = data['jobTitle'] as String? ?? 'غير محدد';
              final phone = data['phone'] as String? ?? '';
              final active = data['active'] == true;

              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                    child: const Icon(Icons.badge_outlined),
                  ),
                  title: Text(
                    name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text([
                    jobTitle,
                    if (phone.isNotEmpty) phone,
                  ].join(' • ')),
                  trailing: Icon(
                    active ? Icons.check_circle : Icons.pause_circle,
                    color: active ? Colors.green : Colors.grey,
                    semanticLabel: active ? 'نشط' : 'غير نشط',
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
  const _EmployeeFormDialog();

  @override
  State<_EmployeeFormDialog> createState() => _EmployeeFormDialogState();
}

class _EmployeeFormDialogState extends State<_EmployeeFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _jobTitle = TextEditingController();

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
    return AlertDialog(
      title: const Text('إضافة موظف'),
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
          child: const Text('حفظ الموظف'),
        ),
      ],
    );
  }
}
