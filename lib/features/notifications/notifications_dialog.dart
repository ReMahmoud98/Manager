import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

class NotificationsDialog extends StatelessWidget {
  const NotificationsDialog({
    super.key,
    required this.orgId,
  });

  final String orgId;

  CollectionReference<Map<String, dynamic>> get _notifications =>
      FirebaseFirestore.instance
          .collection('organizations')
          .doc(orgId)
          .collection('notifications');

  Future<void> _markRead(
    BuildContext context,
    DocumentReference<Map<String, dynamic>> reference,
  ) async {
    try {
      await reference.update({
        'read': true,
        'readAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.code == 'permission-denied'
              ? 'لا تملك صلاحية تعديل هذا الإشعار.'
              : 'تعذر تحديث الإشعار. حاول مرة أخرى.'),
        ),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('حدث خطأ أثناء تحديث الإشعار.')),
      );
    }
  }

  Future<void> _markAllRead(
    BuildContext context,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> records,
  ) async {
    final unread = records
        .where((record) => record.data()['read'] != true)
        .toList();
    if (unread.isEmpty) return;

    try {
      final batch = FirebaseFirestore.instance.batch();
      for (final record in unread) {
        batch.update(record.reference, {
          'read': true,
          'readAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
    } on FirebaseException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.code == 'permission-denied'
              ? 'تعذر تحديث بعض الإشعارات بسبب الصلاحيات.'
              : 'تعذر تعليم الإشعارات كمقروءة. حاول مجددًا.'),
        ),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('حدث خطأ أثناء تحديث الإشعارات.'),
        ),
      );
    }
  }

  IconData _iconFor(String type) => switch (type) {
        'leave.request' => Icons.event_note_outlined,
        'leave.decision' => Icons.event_available_outlined,
        'payroll.created' => Icons.payments_outlined,
        'payroll.paid' => Icons.verified_outlined,
        _ => Icons.notifications_none_rounded,
      };

  String _dateLabel(dynamic value, BuildContext context) {
    if (value is! Timestamp) return 'الآن';
    final date = value.toDate();
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final year = date.year.toString();
    final time = TimeOfDay.fromDateTime(date).format(context);
    return '$day/$month/$year • $time';
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return const AlertDialog(
        title: Text('الإشعارات'),
        content: Text('انتهت جلسة الدخول. سجّل الدخول مرة أخرى.'),
      );
    }

    final screenSize = MediaQuery.sizeOf(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final dialogWidth =
        (screenSize.width - 48).clamp(0.0, 560.0).toDouble();
    final availableHeight = (screenSize.height - viewInsets.vertical - 176)
        .clamp(120.0, 560.0)
        .toDouble();
    final dialogHeight =
        (screenSize.height * 0.62).clamp(120.0, availableHeight).toDouble();

    return AlertDialog(
      title: const Text('الإشعارات'),
      content: SizedBox(
        width: dialogWidth,
        height: dialogHeight,
        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _notifications
              .where('uid', isEqualTo: user.uid)
              .orderBy('createdAt', descending: true)
              .limit(50)
              .snapshots(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'تعذر تحميل الإشعارات. تحقق من الاتصال وصلاحيات Firestore.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppTheme.muted,
                        fontSize: 11,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: () => setState(() {}),
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
              );
            }

            final records = snapshot.data?.docs.toList() ?? [];

            if (records.isEmpty) {
              return const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.notifications_none_rounded,
                      color: AppTheme.muted,
                      size: 42,
                    ),
                    SizedBox(height: 10),
                    Text(
                      'لا توجد إشعارات حتى الآن.',
                      style: TextStyle(
                        color: AppTheme.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              );
            }

            final unread = records
                .where((record) => record.data()['read'] != true)
                .length;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$unread غير مقروء • آخر ${records.length} إشعار',
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 10,
                        ),
                      ),
                    ),
                    if (unread > 0)
                      TextButton.icon(
                        onPressed: () => _markAllRead(context, records),
                        icon: const Icon(Icons.done_all_rounded, size: 15),
                        label: const Text('تعليم الكل'),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ListView.separated(
                    itemCount: records.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, color: AppTheme.line),
                    itemBuilder: (context, index) {
                      final record = records[index];
                      final data = record.data();
                      final isRead = data['read'] == true;
                      final type = data['type'] as String? ?? '';
                      return ListTile(
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 4),
                        leading: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: isRead
                                ? AppTheme.canvas
                                : AppTheme.softBlue,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(
                            _iconFor(type),
                            color: AppTheme.primary,
                            size: 19,
                          ),
                        ),
                        title: Text(
                          data['title'] as String? ?? 'إشعار',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.ink,
                            fontSize: 11,
                            fontWeight:
                                isRead ? FontWeight.w500 : FontWeight.w800,
                          ),
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                data['body'] as String? ?? '',
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppTheme.muted,
                                  fontSize: 10,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                _dateLabel(data['createdAt'], context),
                                style: const TextStyle(
                                  color: AppTheme.muted,
                                  fontSize: 9,
                                ),
                              ),
                            ],
                          ),
                        ),
                        trailing: isRead
                            ? const Icon(
                                Icons.done_all_rounded,
                                size: 16,
                                color: AppTheme.muted,
                              )
                            : IconButton(
                                tooltip: 'تعليم كمقروء',
                                onPressed: () =>
                                    _markRead(context, record.reference),
                                icon: const Icon(
                                  Icons.mark_email_read_outlined,
                                  size: 18,
                                ),
                              ),
                        onTap: isRead
                            ? null
                            : () => _markRead(context, record.reference),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إغلاق'),
        ),
      ],
    );
  }
}
