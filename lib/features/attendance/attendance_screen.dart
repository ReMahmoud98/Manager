import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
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
        employeeUid: selected['uid'],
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
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _repository.watchDailyAttendance(widget.orgId, _todayKey),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _AttendanceEmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'تعذر تحميل سجلات الحضور',
              description:
                  'تحقق من الاتصال وصلاحيات Firestore ثم حاول مرة أخرى.',
              action: TextButton.icon(
                onPressed: () => setState(() {}),
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('إعادة المحاولة'),
              ),
            );
          }

          final records = [...(snapshot.data?.docs ?? [])];
          records.sort((a, b) {
            final aName = a.data()['employeeName'] as String? ?? '';
            final bName = b.data()['employeeName'] as String? ?? '';
            return aName.compareTo(bName);
          });
          final checkedOut =
              records.where((record) => record.data()['checkOutAt'] != null).length;
          final pending = records.length - checkedOut;

          return LayoutBuilder(
            builder: (context, constraints) {
              final horizontalPadding =
                  constraints.maxWidth < 500 ? 16.0 : 28.0;
              final availableWidth =
                  (constraints.maxWidth - (horizontalPadding * 2))
                      .clamp(0.0, double.infinity)
                      .toDouble();
              final maxWidth =
                  availableWidth > 1120 ? 1120.0 : availableWidth;
              final contentWidth = maxWidth;
              return SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: horizontalPadding,
                  vertical: 24,
                ),
                child: Center(
                  child: SizedBox(
                    width: maxWidth,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          runSpacing: 12,
                          children: [
                            const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'متابعة الدوام',
                                  style: TextStyle(
                                    color: AppTheme.ink,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                SizedBox(height: 5),
                                Text(
                                  'سجلات الحضور والانصراف لهذا اليوم',
                                  style: TextStyle(
                                    color: AppTheme.muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                            FilledButton.icon(
                              onPressed: _busy ? null : _checkIn,
                              icon: const Icon(Icons.login_rounded, size: 18),
                              label: const Text('تسجيل حضور'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            _AttendanceSummaryCard(
                              title: 'إجمالي الحضور',
                              value: records.length.toString(),
                              icon: Icons.people_outline_rounded,
                              tint: AppTheme.softBlue,
                              width: (contentWidth - 24) / 3,
                            ),
                            _AttendanceSummaryCard(
                              title: 'انصرفوا',
                              value: checkedOut.toString(),
                              icon: Icons.task_alt_rounded,
                              tint: AppTheme.softGreen,
                              width: (contentWidth - 24) / 3,
                            ),
                            _AttendanceSummaryCard(
                              title: 'لم يسجلوا الانصراف',
                              value: pending.toString(),
                              icon: Icons.pending_actions_rounded,
                              tint: AppTheme.softAmber,
                              width: (contentWidth - 24) / 3,
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'سجل اليوم',
                                style: TextStyle(
                                  color: AppTheme.ink,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Text(
                              _todayKey,
                              style: const TextStyle(
                                color: AppTheme.muted,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (records.isEmpty)
                          const _AttendanceEmptyState(
                            icon: Icons.event_available_outlined,
                            title: 'لا توجد سجلات لهذا اليوم',
                            description:
                                'ستظهر سجلات الموظفين هنا بعد تسجيل الحضور.',
                          )
                        else
                          ...records.map((record) {
                            final data = record.data();
                            final employeeId =
                                data['employeeId'] as String? ?? '';
                            final name = data['employeeName'] as String? ??
                                'موظف بدون اسم';
                            final checkIn =
                                _formatTime(data['checkInAt'], context);
                            final checkOutAt = data['checkOutAt'];
                            final checkOut =
                                _formatTime(checkOutAt, context);
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _AttendanceRecordCard(
                                name: name,
                                checkIn: checkIn,
                                checkOut: checkOut,
                                complete: checkOutAt != null,
                                busy: _busy,
                                onCheckOut: employeeId.isEmpty
                                    ? null
                                    : () => _checkOut(employeeId),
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

class _AttendanceSummaryCard extends StatelessWidget {
  const _AttendanceSummaryCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.tint,
    required this.width,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color tint;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width < 170 ? double.infinity : width,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AppTheme.line),
          borderRadius: BorderRadius.circular(15),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: tint,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: AppTheme.primary, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.ink,
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.muted,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AttendanceRecordCard extends StatelessWidget {
  const _AttendanceRecordCard({
    required this.name,
    required this.checkIn,
    required this.checkOut,
    required this.complete,
    required this.busy,
    required this.onCheckOut,
  });

  final String name;
  final String checkIn;
  final String checkOut;
  final bool complete;
  final bool busy;
  final VoidCallback? onCheckOut;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: AppTheme.softBlue,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.access_time_rounded,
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
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.ink,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 16,
                    runSpacing: 4,
                    children: [
                      _TimeLabel(label: 'الحضور', value: checkIn),
                      _TimeLabel(label: 'الانصراف', value: checkOut),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (complete)
              const Icon(Icons.check_circle_outline_rounded,
                  color: Color(0xFF52745D))
            else
              OutlinedButton(
                onPressed: busy ? null : onCheckOut,
                child: const Text('انصراف'),
              ),
          ],
        ),
      ),
    );
  }
}

class _TimeLabel extends StatelessWidget {
  const _TimeLabel({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Text(
      '$label: $value',
      style: const TextStyle(color: AppTheme.muted, fontSize: 11),
    );
  }
}

class _AttendanceEmptyState extends StatelessWidget {
  const _AttendanceEmptyState({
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
              fontWeight: FontWeight.w700,
              fontSize: 15,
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
          if (action != null) ...[
            const SizedBox(height: 14),
            action!,
          ],
        ],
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
      content: SizedBox(
        width: MediaQuery.sizeOf(context).width * 0.88 > 360
            ? 360
            : MediaQuery.sizeOf(context).width * 0.88,
        child: DropdownButtonFormField<String>(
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
                  final employeeData = employee.data();
                  Navigator.of(context).pop({
                    'id': employee.id,
                    'name': employeeData['fullName'] as String? ??
                        'موظف بدون اسم',
                    if (employeeData['uid'] is String)
                      'uid': employeeData['uid'] as String,
                  });
                },
          child: const Text('تسجيل الحضور'),
        ),
      ],
    );
  }
}
