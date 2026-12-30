import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../employees/employee_repository.dart';
import 'attendance_repository.dart';

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key, required this.orgId});

  final String orgId;

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  bool _busy = false;

  String get _todayKey => AttendanceRepository.dateKeyFor(DateTime.now());

  AttendanceRepository get _repository =>
      AttendanceRepository(FirebaseFirestore.instance);

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _checkIn() async {
    setState(() => _busy = true);
    try {
      final employees = await FirebaseFirestore.instance
          .collection('organizations')
          .doc(widget.orgId)
          .collection('employees')
          .where('active', isEqualTo: true)
          .get();

      if (!mounted) return;
      if (employees.docs.isEmpty) {
        _showMessage('أضف موظفًا نشطًا أولاً من شاشة إدارة الموظفين.');
        return;
      }

      final selected = await showDialog<Map<String, String>>(
        context: context,
        builder: (_) => _AttendanceEmployeeDialog(employees: employees.docs),
      );
      if (selected == null || !mounted) return;

      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        _showMessage('انتهت جلسة الدخول. سجّل الدخول مرة أخرى.');
        return;
      }

      await _repository.checkIn(
        orgId: widget.orgId,
        employeeId: selected['id']!,
        employeeName: selected['name']!,
        dateKey: _todayKey,
        recordedBy: user.uid,
      );
      _showMessage('تم تسجيل الحضور.');
    } on StateError catch (e) {
      _showMessage(e.message.toString());
    } on FirebaseException catch (e) {
      _showMessage(e.code == 'permission-denied'
          ? 'ليس لديك صلاحية تسجيل الحضور. تحقق من قواعد Firestore.'
          : 'تعذر تسجيل الحضور. حاول مجدداً.');
    } catch (_) {
      _showMessage('حدث خطأ أثناء تسجيل الحضور.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkOut(String employeeId) async {
    setState(() => _busy = true);
    try {
      await _repository.checkOut(
        orgId: widget.orgId,
        employeeId: employeeId,
        dateKey: _todayKey,
      );
      _showMessage('تم تسجيل الانصراف.');
    } on FirebaseException catch (e) {
      _showMessage(e.code == 'permission-denied'
          ? 'ليس لديك صلاحية تسجيل الانصراف.'
          : 'تعذر تسجيل الانصراف.');
    } catch (_) {
      _showMessage('حدث خطأ أثناء تسجيل الانصراف.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _formatTime(dynamic value, BuildContext context) {
    if (value is! Timestamp) return '—';
    return TimeOfDay.fromDateTime(value.toDate()).format(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الحضور والانصراف')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _checkIn,
        icon: const Icon(Icons.login_rounded),
        label: const Text('تسجيل حضور'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _repository.watchDailyAttendance(widget.orgId, _todayKey),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'تعذر تحميل سجلات الحضور. تحقق من الاتصال وصلاحيات Firestore.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          final records = snapshot.data?.docs ?? [];
          records.sort((a, b) {
            final aName = a.data()['employeeName'] as String? ?? '';
            final bName = b.data()['employeeName'] as String? ?? '';
            return aName.compareTo(bName);
          });

          if (records.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'لا توجد سجلات حضور لهذا اليوم بعد.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            itemCount: records.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final data = records[index].data();
              final employeeId = data['employeeId'] as String? ?? '';
              final name = data['employeeName'] as String? ?? 'موظف';
              final checkIn = _formatTime(data['checkInAt'], context);
              final checkOutAt = data['checkOutAt'];
              final checkOut = _formatTime(checkOutAt, context);

              return Card(
                child: ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.access_time_rounded),
                  ),
                  title: Text(
                    name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text('الحضور: $checkIn  •  الانصراف: $checkOut'),
                  trailing: checkOutAt == null
                      ? IconButton(
                          tooltip: 'تسجيل الانصراف',
                          onPressed: _busy || employeeId.isEmpty
                              ? null
                              : () => _checkOut(employeeId),
                          icon: const Icon(Icons.logout_rounded),
                        )
                      : const Icon(Icons.check_circle, color: Colors.green),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _AttendanceEmployeeDialog extends StatefulWidget {
  const _AttendanceEmployeeDialog({required this.employees});

  final List<QueryDocumentSnapshot<Map<String, dynamic>>> employees;

  @override
  State<_AttendanceEmployeeDialog> createState() =>
      _AttendanceEmployeeDialogState();
}

class _AttendanceEmployeeDialogState extends State<_AttendanceEmployeeDialog> {
  String? _selectedId;

  @override
  void initState() {
    super.initState();
    if (widget.employees.isNotEmpty) {
      _selectedId = widget.employees.first.id;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('اختيار الموظف'),
      content: DropdownButtonFormField<String>(
        value: _selectedId,
        isExpanded: true,
        items: widget.employees.map((employee) {
          final name =
              employee.data()['fullName'] as String? ?? 'موظف بدون اسم';
          return DropdownMenuItem(
            value: employee.id,
            child: Text(name, overflow: TextOverflow.ellipsis),
          );
        }).toList(),
        onChanged: (value) => setState(() => _selectedId = value),
        decoration: const InputDecoration(labelText: 'الموظف'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: _selectedId == null
              ? null
              : () {
                  final employee = widget.employees
                      .firstWhere((item) => item.id == _selectedId);
                  Navigator.of(context).pop({
                    'id': employee.id,
                    'name': employee.data()['fullName'] as String? ??
                        'موظف بدون اسم',
                  });
                },
          child: const Text('تسجيل الحضور'),
        ),
      ],
    );
  }
}
