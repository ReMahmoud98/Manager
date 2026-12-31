import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'leave_repository.dart';

class LeavesScreen extends StatefulWidget {
  const LeavesScreen({super.key, required this.orgId, required this.role});

  final String orgId;
  final String role;

  @override
  State<LeavesScreen> createState() => _LeavesScreenState();
}

class _LeavesScreenState extends State<LeavesScreen> {
  bool _busy = false;

  bool get _canReview =>
      ['owner', 'admin', 'manager'].contains(widget.role);

  LeaveRepository get _repository =>
      LeaveRepository(FirebaseFirestore.instance);

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _submitRequest() async {
    final draft = await showDialog<_LeaveDraft>(
      context: context,
      builder: (_) => const _LeaveRequestDialog(),
    );
    if (draft == null || !mounted) return;

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _message('انتهت جلسة الدخول. سجّل الدخول مرة أخرى.');
      return;
    }

    setState(() => _busy = true);
    try {
      final displayName = user.displayName?.trim();
      await _repository.submitRequest(
        orgId: widget.orgId,
        uid: user.uid,
        employeeName: displayName != null && displayName.isNotEmpty
            ? displayName
            : user.email ?? 'موظف',
        startDate: draft.startDate,
        endDate: draft.endDate,
        reason: draft.reason,
      );
      _message('تم إرسال طلب الإجازة للمراجعة.');
    } on FirebaseException catch (error) {
      _message(error.code == 'permission-denied'
          ? 'تعذر إرسال الطلب بسبب الصلاحيات. تحقق من نشر قواعد Firestore.'
          : 'تعذر إرسال الطلب. تحقق من الاتصال وحاول مرة أخرى.');
    } catch (_) {
      _message('حدث خطأ أثناء إرسال الطلب.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review(String requestId, String status) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final approved = status == 'approved';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(approved ? 'اعتماد الإجازة' : 'رفض طلب الإجازة'),
        content: Text(approved
            ? 'هل تريد اعتماد طلب الإجازة؟'
            : 'هل تريد رفض طلب الإجازة؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(approved ? 'اعتماد' : 'رفض الطلب'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await _repository.reviewRequest(
        orgId: widget.orgId,
        requestId: requestId,
        reviewerUid: user.uid,
        status: status,
      );
      _message(approved ? 'تم اعتماد الإجازة.' : 'تم رفض الطلب.');
    } on FirebaseException catch (error) {
      _message(error.code == 'permission-denied'
          ? 'ليست لديك صلاحية مراجعة هذا الطلب.'
          : 'تعذر تحديث حالة الطلب.');
    } catch (_) {
      _message('حدث خطأ أثناء مراجعة الطلب.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
    final user = FirebaseAuth.instance.currentUser;
    return Scaffold(
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _repository.watchRequests(
          orgId: widget.orgId,
          canReview: _canReview,
          uid: user?.uid ?? '',
        ),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _LeaveEmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'تعذر تحميل طلبات الإجازات',
              description:
                  'تحقق من الاتصال وقواعد صلاحيات Firestore ثم حاول مرة أخرى.',
              action: TextButton.icon(
                onPressed: () => setState(() {}),
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('إعادة المحاولة'),
              ),
            );
          }

          final requests = [...(snapshot.data?.docs ?? [])];
          requests.sort((a, b) {
            final aDate = a.data()['createdAt'];
            final bDate = b.data()['createdAt'];
            final aMillis =
                aDate is Timestamp ? aDate.millisecondsSinceEpoch : 0;
            final bMillis =
                bDate is Timestamp ? bDate.millisecondsSinceEpoch : 0;
            return bMillis.compareTo(aMillis);
          });

          final pending = requests
              .where((item) => item.data()['status'] == 'pending')
              .length;
          final approved = requests
              .where((item) => item.data()['status'] == 'approved')
              .length;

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
              final contentWidth = maxWidth;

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
                                    'طلبات الإجازات',
                                    style: TextStyle(
                                      color: AppTheme.ink,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  SizedBox(height: 5),
                                  Text(
                                    'إرسال الطلبات ومتابعة قرارات المراجعة',
                                    style: TextStyle(
                                      color: AppTheme.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            FilledButton.icon(
                              onPressed: _busy ? null : _submitRequest,
                              icon: const Icon(Icons.add_rounded, size: 18),
                              label: Text(narrow ? 'طلب' : 'طلب إجازة'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            _LeaveSummaryCard(
                              width: contentWidth < 520
                                  ? contentWidth
                                  : (contentWidth - 24) / 3,
                              title: 'إجمالي الطلبات',
                              value: requests.length.toString(),
                              icon: Icons.folder_open_outlined,
                              tint: AppTheme.softBlue,
                            ),
                            _LeaveSummaryCard(
                              width: contentWidth < 520
                                  ? contentWidth
                                  : (contentWidth - 24) / 3,
                              title: 'قيد المراجعة',
                              value: pending.toString(),
                              icon: Icons.hourglass_empty_rounded,
                              tint: AppTheme.softAmber,
                            ),
                            _LeaveSummaryCard(
                              width: contentWidth < 520
                                  ? contentWidth
                                  : (contentWidth - 24) / 3,
                              title: 'معتمدة',
                              value: approved.toString(),
                              icon: Icons.check_circle_outline_rounded,
                              tint: AppTheme.softGreen,
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        const Text(
                          'سجل الطلبات',
                          style: TextStyle(
                            color: AppTheme.ink,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (requests.isEmpty)
                          _LeaveEmptyState(
                            icon: Icons.event_note_outlined,
                            title: _canReview
                                ? 'لا توجد طلبات إجازة'
                                : 'لم ترسل أي طلب بعد',
                            description: _canReview
                                ? 'ستظهر طلبات أعضاء المؤسسة هنا عند إرسالها.'
                                : 'أرسل طلب إجازة وسيظهر هنا لمتابعة حالته.',
                          )
                        else
                          ...requests.map((request) {
                            final data = request.data();
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _LeaveRequestCard(
                                employeeName:
                                    data['employeeName'] as String? ?? 'موظف',
                                startDate: _dateLabel(data['startDate']),
                                endDate: _dateLabel(data['endDate']),
                                reason: data['reason'] as String? ?? '',
                                status:
                                    data['status'] as String? ?? 'pending',
                                canReview: _canReview,
                                busy: _busy,
                                onApprove: () =>
                                    _review(request.id, 'approved'),
                                onReject: () =>
                                    _review(request.id, 'rejected'),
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

class _LeaveSummaryCard extends StatelessWidget {
  const _LeaveSummaryCard({
    required this.width,
    required this.title,
    required this.value,
    required this.icon,
    required this.tint,
  });

  final double width;
  final String title;
  final String value;
  final IconData icon;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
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

class _LeaveRequestCard extends StatelessWidget {
  const _LeaveRequestCard({
    required this.employeeName,
    required this.startDate,
    required this.endDate,
    required this.reason,
    required this.status,
    required this.canReview,
    required this.busy,
    required this.onApprove,
    required this.onReject,
  });

  final String employeeName;
  final String startDate;
  final String endDate;
  final String reason;
  final String status;
  final bool canReview;
  final bool busy;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final approved = status == 'approved';
    final rejected = status == 'rejected';
    final label = approved
        ? 'معتمد'
        : rejected
            ? 'مرفوض'
            : 'قيد المراجعة';
    final foreground = approved
        ? const Color(0xFF58745F)
        : rejected
            ? const Color(0xFF936969)
            : const Color(0xFF867552);
    final background = approved
        ? AppTheme.softGreen
        : rejected
            ? AppTheme.softRose
            : AppTheme.softAmber;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    employeeName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: background,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: foreground,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 18,
              runSpacing: 6,
              children: [
                _LeaveDetail(
                  icon: Icons.calendar_today_outlined,
                  label: 'من ' + startDate,
                ),
                _LeaveDetail(
                  icon: Icons.event_outlined,
                  label: 'إلى ' + endDate,
                ),
              ],
            ),
            if (reason.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                reason,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppTheme.muted,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
            ],
            if (canReview && status == 'pending') ...[
              const SizedBox(height: 14),
              const Divider(color: AppTheme.line),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: busy ? null : onReject,
                    child: const Text('رفض'),
                  ),
                  FilledButton(
                    onPressed: busy ? null : onApprove,
                    child: const Text('اعتماد الإجازة'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LeaveDetail extends StatelessWidget {
  const _LeaveDetail({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: AppTheme.muted, size: 15),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(color: AppTheme.muted, fontSize: 11),
        ),
      ],
    );
  }
}

class _LeaveEmptyState extends StatelessWidget {
  const _LeaveEmptyState({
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
          Icon(icon, color: AppTheme.muted, size: 42),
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

class _LeaveDraft {
  const _LeaveDraft({
    required this.startDate,
    required this.endDate,
    required this.reason,
  });

  final DateTime startDate;
  final DateTime endDate;
  final String reason;
}

class _LeaveRequestDialog extends StatefulWidget {
  const _LeaveRequestDialog();

  @override
  State<_LeaveRequestDialog> createState() => _LeaveRequestDialogState();
}

class _LeaveRequestDialogState extends State<_LeaveRequestDialog> {
  final _formKey = GlobalKey<FormState>();
  final _reason = TextEditingController();
  DateTime _startDate = DateTime(
    DateTime.now().year,
    DateTime.now().month,
    DateTime.now().day,
  );
  DateTime _endDate = DateTime(
    DateTime.now().year,
    DateTime.now().month,
    DateTime.now().day + 1,
  );

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  String _formatDate(DateTime date) =>
      date.day.toString().padLeft(2, '0') +
      '/' +
      date.month.toString().padLeft(2, '0') +
      '/' +
      date.year.toString();

  Future<void> _pickDate({required bool start}) async {
    final today = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: start
          ? _startDate
          : (_endDate.isBefore(_startDate) ? _startDate : _endDate),
      firstDate: start
          ? DateTime(today.year, today.month, today.day)
          : _startDate,
      lastDate: today.add(const Duration(days: 730)),
      helpText: start ? 'بداية الإجازة' : 'نهاية الإجازة',
    );
    if (selected == null || !mounted) return;
    setState(() {
      if (start) {
        _startDate = selected;
        if (_endDate.isBefore(_startDate)) _endDate = _startDate;
      } else {
        _endDate = selected;
      }
    });
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    if (_endDate.isBefore(_startDate)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تاريخ نهاية الإجازة يجب ألا يسبق تاريخ بدايتها.')),
      );
      return;
    }
    Navigator.of(context).pop(
      _LeaveDraft(
        startDate: _startDate,
        endDate: _endDate,
        reason: _reason.text.trim(),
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
      title: const Text('طلب إجازة جديد'),
      content: SizedBox(
        width: (screenSize.width * 0.88)
            .clamp(0.0, 420.0)
            .toDouble(),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxContentHeight),
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _pickDate(start: true),
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text('من: ' + _formatDate(_startDate)),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => _pickDate(start: false),
                  icon: const Icon(Icons.event_outlined),
                  label: Text('إلى: ' + _formatDate(_endDate)),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _reason,
                  textCapitalization: TextCapitalization.sentences,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'سبب الإجازة',
                    alignLabelWithHint: true,
                  ),
                  validator: (value) =>
                      value == null || value.trim().length < 3
                          ? 'اكتب سببًا مختصرًا للطلب.'
                          : null,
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
          child: const Text('إرسال الطلب'),
        ),
      ],
    );
  }
}
