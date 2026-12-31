import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'attendance_repository.dart';

class EmployeeAttendanceScreen extends StatefulWidget {
  const EmployeeAttendanceScreen({super.key, required this.orgId});

  final String orgId;

  @override
  State<EmployeeAttendanceScreen> createState() =>
      _EmployeeAttendanceScreenState();
}

class _EmployeeAttendanceScreenState extends State<EmployeeAttendanceScreen> {
  late Future<_EmployeeAttendanceLink> _linkFuture;
  bool _busy = false;

  String get _todayKey => AttendanceRepository.dateKeyFor(DateTime.now());

  AttendanceRepository get _repository =>
      AttendanceRepository(FirebaseFirestore.instance);

  @override
  void initState() {
    super.initState();
    _linkFuture = _loadEmployeeLink();
  }

  Future<_EmployeeAttendanceLink> _loadEmployeeLink() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('انتهت جلسة الدخول. سجّل الدخول مرة أخرى.');
    }

    final membership = await FirebaseFirestore.instance
        .collection('organizations')
        .doc(widget.orgId)
        .collection('members')
        .doc(user.uid)
        .get();

    final data = membership.data();
    final employeeId = data?['employeeId'];
    if (!membership.exists ||
        data?['status'] != 'active' ||
        employeeId is! String ||
        employeeId.isEmpty) {
      throw StateError(
        'هذا الحساب غير مرتبط بسجل موظف نشط. تواصل مع مدير المؤسسة.',
      );
    }

    return _EmployeeAttendanceLink(
      employeeId: employeeId,
      employeeName: data?['displayName'] as String? ??
          user.displayName ??
          'الموظف',
      uid: user.uid,
    );
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _checkIn(_EmployeeAttendanceLink link) async {
    setState(() => _busy = true);
    try {
      await _repository.checkIn(
        orgId: widget.orgId,
        employeeId: link.employeeId,
        employeeName: link.employeeName,
        dateKey: _todayKey,
        recordedBy: link.uid,
        employeeUid: link.uid,
      );
      _message('تم تسجيل حضورك لهذا اليوم.');
    } on StateError catch (error) {
      _message(error.message.toString());
    } on FirebaseException catch (error) {
      _message(error.code == 'permission-denied'
          ? 'تعذر التسجيل. تحقق من عضويتك النشطة وسجل الموظف المرتبط.'
          : 'تعذر تسجيل الحضور. حاول مرة أخرى.');
    } catch (_) {
      _message('حدث خطأ أثناء تسجيل الحضور.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkOut(_EmployeeAttendanceLink link) async {
    setState(() => _busy = true);
    try {
      await _repository.checkOut(
        orgId: widget.orgId,
        employeeId: link.employeeId,
        dateKey: _todayKey,
      );
      _message('تم تسجيل انصرافك.');
    } on FirebaseException catch (error) {
      _message(error.code == 'permission-denied'
          ? 'لا تملك صلاحية تعديل هذا السجل.'
          : 'تعذر تسجيل الانصراف. حاول مرة أخرى.');
    } catch (_) {
      _message('حدث خطأ أثناء تسجيل الانصراف.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _timeLabel(dynamic value, BuildContext context) {
    if (value is! Timestamp) return '—';
    return TimeOfDay.fromDateTime(value.toDate()).format(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: FutureBuilder<_EmployeeAttendanceLink>(
        future: _linkFuture,
        builder: (context, linkSnapshot) {
          if (linkSnapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (linkSnapshot.hasError || !linkSnapshot.hasData) {
            return _AttendanceLinkError(
              message: linkSnapshot.error is StateError
                  ? (linkSnapshot.error as StateError).message.toString()
                  : 'تعذر تحميل ارتباط حسابك بسجل الموظف.',
              onRetry: () => setState(() => _linkFuture = _loadEmployeeLink()),
            );
          }

          final link = linkSnapshot.data!;
          final recordId = '${_todayKey}_${link.employeeId}';
          final recordStream = FirebaseFirestore.instance
              .collection('organizations')
              .doc(widget.orgId)
              .collection('attendance')
              .doc(recordId)
              .snapshots();

          return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: recordStream,
            builder: (context, recordSnapshot) {
              if (recordSnapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (recordSnapshot.hasError) {
                return _AttendanceLinkError(
                  message:
                      'تعذر تحميل سجل دوامك. تحقق من قواعد Firestore والاتصال.',
                  onRetry: () => setState(
                    () => _linkFuture = _loadEmployeeLink(),
                  ),
                );
              }

              final exists = recordSnapshot.data?.exists == true;
              final data = exists ? recordSnapshot.data!.data() : null;
              final checkedOut = data?['checkOutAt'] != null;
              final checkIn = _timeLabel(data?['checkInAt'], context);
              final checkOut = _timeLabel(data?['checkOutAt'], context);

              return LayoutBuilder(
                builder: (context, constraints) {
                  final horizontal =
                      constraints.maxWidth < 500 ? 16.0 : 28.0;
                  final availableWidth =
                      (constraints.maxWidth - (horizontal * 2))
                          .clamp(0.0, double.infinity)
                          .toDouble();
                  final width =
                      availableWidth > 820 ? 820.0 : availableWidth;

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
                            const Text(
                              'دوامي اليوم',
                              style: TextStyle(
                                color: AppTheme.ink,
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              'مرحبًا ${link.employeeName} • $_todayKey',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppTheme.muted,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 22),
                            Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                border: Border.all(color: AppTheme.line),
                                borderRadius: BorderRadius.circular(17),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        width: 44,
                                        height: 44,
                                        decoration: BoxDecoration(
                                          color: AppTheme.softBlue,
                                          borderRadius:
                                              BorderRadius.circular(13),
                                        ),
                                        child: const Icon(
                                          Icons.access_time_rounded,
                                          color: AppTheme.primary,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            const Text(
                                              'حالة الدوام',
                                              style: TextStyle(
                                                color: AppTheme.muted,
                                                fontSize: 11,
                                              ),
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              !exists
                                                  ? 'لم تسجل الحضور بعد'
                                                  : checkedOut
                                                      ? 'اكتمل دوام اليوم'
                                                      : 'تم تسجيل الحضور',
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: AppTheme.ink,
                                                fontSize: 15,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 20),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: _TimeValue(
                                          title: 'وقت الحضور',
                                          value: exists ? checkIn : '—',
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: _TimeValue(
                                          title: 'وقت الانصراف',
                                          value: exists ? checkOut : '—',
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 22),
                                  if (!exists)
                                    FilledButton.icon(
                                      onPressed:
                                          _busy ? null : () => _checkIn(link),
                                      icon: _busy
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : const Icon(Icons.login_rounded),
                                      label: Text(
                                        _busy
                                            ? 'جارٍ تسجيل الحضور...'
                                            : 'تسجيل حضوري',
                                      ),
                                    )
                                  else if (!checkedOut)
                                    FilledButton.icon(
                                      onPressed:
                                          _busy ? null : () => _checkOut(link),
                                      icon: _busy
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : const Icon(Icons.logout_rounded),
                                      label: Text(
                                        _busy
                                            ? 'جارٍ تسجيل الانصراف...'
                                            : 'تسجيل الانصراف',
                                      ),
                                    )
                                  else
                                    const Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.check_circle_outline_rounded,
                                          color: Color(0xFF66836F),
                                          size: 19,
                                        ),
                                        SizedBox(width: 8),
                                        Text(
                                          'تم تسجيل الحضور والانصراف',
                                          style: TextStyle(
                                            color: AppTheme.muted,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'يُحفظ سجل اليوم مرة واحدة، ولا يمكن تسجيل حضور مكرر للموظف نفسه.',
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
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

class _EmployeeAttendanceLink {
  const _EmployeeAttendanceLink({
    required this.employeeId,
    required this.employeeName,
    required this.uid,
  });

  final String employeeId;
  final String employeeName;
  final String uid;
}

class _TimeValue extends StatelessWidget {
  const _TimeValue({required this.title, required this.value});

  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppTheme.canvas,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(color: AppTheme.muted, fontSize: 10),
          ),
          const SizedBox(height: 5),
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
        ],
      ),
    );
  }
}

class _AttendanceLinkError extends StatelessWidget {
  const _AttendanceLinkError({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.info_outline_rounded,
                color: AppTheme.muted, size: 42),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppTheme.muted,
                fontSize: 12,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
  }
}
