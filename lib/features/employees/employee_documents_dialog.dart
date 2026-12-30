import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';

class EmployeeDocumentsDialog extends StatefulWidget {
  const EmployeeDocumentsDialog({
    super.key,
    required this.orgId,
    required this.employeeId,
    required this.employeeName,
    required this.canDelete,
  });

  final String orgId;
  final String employeeId;
  final String employeeName;
  final bool canDelete;

  @override
  State<EmployeeDocumentsDialog> createState() =>
      _EmployeeDocumentsDialogState();
}

class _EmployeeDocumentsDialogState extends State<EmployeeDocumentsDialog> {
  bool _busy = false;

  CollectionReference<Map<String, dynamic>> get _documents =>
      FirebaseFirestore.instance
          .collection('organizations')
          .doc(widget.orgId)
          .collection('employees')
          .doc(widget.employeeId)
          .collection('documents');

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(value)));
  }

  String _contentType(String name) {
    final extension = name.split('.').last.toLowerCase();
    return switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'pdf' => 'application/pdf',
      _ => '',
    };
  }

  Future<void> _pickAndUpload() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      _message(
        'رفع الملفات على Windows يحتاج إلى جسر الخادم، وسيُفعّل بعد اكتمال ربط Windows.',
      );
      return;
    }

    FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
        allowMultiple: false,
        withReadStream: true,
      );
    } catch (_) {
      _message('تعذر فتح نافذة اختيار الملفات على هذا الجهاز.');
      return;
    }
    if (result == null || result.files.isEmpty || !mounted) return;

    final file = result.files.single;
    const maxFileBytes = 10 * 1024 * 1024;
    if (file.size <= 0) {
      _message('الملف المختار فارغ أو تعذر تحديد حجمه.');
      return;
    }
    if (file.size > maxFileBytes) {
      _message('الحد الأقصى لحجم الملف هو 10 ميغابايت.');
      return;
    }

    Uint8List? bytes = file.bytes;
    if (bytes == null && file.readStream != null) {
      final builder = BytesBuilder(copy: false);
      try {
        await for (final chunk in file.readStream!) {
          builder.add(chunk);
          if (builder.length > maxFileBytes) {
            _message('الحد الأقصى لحجم الملف هو 10 ميغابايت.');
            return;
          }
        }
        bytes = builder.takeBytes();
      } catch (_) {
        _message('تعذر قراءة الملف المختار. اختره مرة أخرى.');
        return;
      }
    }
    if (bytes == null || bytes.isEmpty || bytes.length > maxFileBytes) {
      _message('تعذر قراءة الملف أو تجاوز الحد الأقصى المسموح.');
      return;
    }

    final contentType = _contentType(file.name);
    if (contentType.isEmpty) {
      _message('نوع الملف غير مدعوم. استخدم PDF أو صورة JPEG/PNG/WebP.');
      return;
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _message('انتهت جلسة الدخول. سجّل الدخول مرة أخرى.');
      return;
    }

    final safeName = file.name
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    final objectName =
        DateTime.now().microsecondsSinceEpoch.toString() + '_' + safeName;
    final storagePath =
        'organizations/${widget.orgId}/employees/${widget.employeeId}/$objectName';
    final storageRef = FirebaseStorage.instance.ref(storagePath);
    final documentRef = _documents.doc();

    setState(() => _busy = true);
    var uploaded = false;
    try {
      await storageRef.putData(
        bytes,
        SettableMetadata(
          contentType: contentType,
          customMetadata: {
            'orgId': widget.orgId,
            'employeeId': widget.employeeId,
            'uploadedBy': user.uid,
          },
        ),
      );
      uploaded = true;

      await documentRef.set({
        'fileName': file.name,
        'objectName': objectName,
        'storagePath': storagePath,
        'contentType': contentType,
        'sizeBytes': bytes.length,
        'uploadedBy': user.uid,
        'uploadedAt': FieldValue.serverTimestamp(),
      });
      _message('تم رفع المرفق وحفظ بياناته.');
    } on FirebaseException catch (error) {
      if (uploaded) {
        try {
          await storageRef.delete();
        } catch (_) {
          // The Storage object may remain if cleanup is also denied.
        }
      }
      _message(error.code == 'unauthorized'
          ? 'ليست لديك صلاحية رفع المرفقات.'
          : 'تعذر رفع الملف. تحقق من تفعيل Firebase Storage وقواعده.');
    } catch (_) {
      if (uploaded) {
        try {
          await storageRef.delete();
        } catch (_) {
          // Keep the original upload error as the user-facing result.
        }
      }
      _message('حدث خطأ أثناء حفظ المرفق.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyLink(Map<String, dynamic> data) async {
    final storagePath = data['storagePath'];
    if (storagePath is! String || storagePath.isEmpty) {
      _message('مسار الملف غير متاح.');
      return;
    }
    try {
      final url =
          await FirebaseStorage.instance.ref(storagePath).getDownloadURL();
      await Clipboard.setData(ClipboardData(text: url));
      _message('تم نسخ الرابط. يحتوي على رمز وصول؛ لا ترسله إلا لمن تسمح لهم المؤسسة برؤية الملف.');
    } on FirebaseException {
      _message('تعذر إنشاء رابط الملف. تحقق من صلاحية الوصول.');
    } catch (_) {
      _message('تعذر نسخ رابط الملف.');
    }
  }

  Future<void> _deleteDocument(
    QueryDocumentSnapshot<Map<String, dynamic>> document,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف المرفق'),
        content: Text(
          'هل تريد حذف الملف ${document.data()['fileName'] ?? ''}؟',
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
      final storagePath = document.data()['storagePath'];
      if (storagePath is String && storagePath.isNotEmpty) {
        await FirebaseStorage.instance.ref(storagePath).delete();
      }
      await document.reference.delete();
      _message('تم حذف المرفق.');
    } on FirebaseException catch (error) {
      _message(error.code == 'unauthorized'
          ? 'حذف المرفقات متاح للمالك ومسؤول المؤسسة فقط.'
          : 'تعذر حذف الملف. قد يكون غير موجود في Storage.');
    } catch (_) {
      _message('حدث خطأ أثناء حذف المرفق.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _sizeLabel(dynamic value) {
    final bytes = value is num ? value.toInt() : 0;
    if (bytes >= 1024 * 1024) {
      return (bytes / (1024 * 1024)).toStringAsFixed(1) + ' MB';
    }
    return (bytes / 1024).toStringAsFixed(0) + ' KB';
  }

  String _dateLabel(dynamic value) {
    if (value is! Timestamp) return 'تاريخ غير متاح';
    final date = value.toDate();
    return date.day.toString().padLeft(2, '0') +
        '/' +
        date.month.toString().padLeft(2, '0') +
        '/' +
        date.year.toString();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('مرفقات ${widget.employeeName}'),
      content: SizedBox(
        width: 560,
        height: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'ملفات الموظف',
                    style: TextStyle(
                      color: AppTheme.ink,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
                FilledButton.icon(
                  onPressed: _busy ? null : _pickAndUpload,
                  icon: _busy
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.upload_file_rounded, size: 17),
                  label: const Text('رفع ملف'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'PDF أو JPEG أو PNG أو WebP • حتى 10 MB لكل ملف',
              style: TextStyle(color: AppTheme.muted, fontSize: 10),
            ),
            const SizedBox(height: 5),
            const Text(
              'رابط الملف يمنح الوصول لمن يمتلكه؛ تعامل معه كمعلومة سرية.',
              style: TextStyle(color: AppTheme.muted, fontSize: 10),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream:
                    _documents.orderBy('uploadedAt', descending: true).snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return const Center(
                      child: Text(
                        'تعذر تحميل قائمة المرفقات. تحقق من قواعد Firestore وStorage.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.muted, fontSize: 11),
                      ),
                    );
                  }
                  final documents = snapshot.data?.docs ?? [];
                  if (documents.isEmpty) {
                    return const Center(
                      child: Text(
                        'لا توجد مرفقات لهذا الموظف حتى الآن.',
                        style: TextStyle(color: AppTheme.muted, fontSize: 11),
                      ),
                    );
                  }

                  return ListView.separated(
                    itemCount: documents.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, color: AppTheme.line),
                    itemBuilder: (context, index) {
                      final document = documents[index];
                      final data = document.data();
                      final isPdf =
                          data['contentType'] == 'application/pdf';
                      return ListTile(
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 2),
                        leading: Icon(
                          isPdf
                              ? Icons.picture_as_pdf_outlined
                              : Icons.image_outlined,
                          color: AppTheme.primary,
                          size: 22,
                        ),
                        title: Text(
                          data['fileName'] as String? ?? 'ملف',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppTheme.ink,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          '${_sizeLabel(data['sizeBytes'])} • ${_dateLabel(data['uploadedAt'])}',
                          style: const TextStyle(
                            color: AppTheme.muted,
                            fontSize: 9,
                          ),
                        ),
                        trailing: Wrap(
                          spacing: 0,
                          children: [
                            IconButton(
                              tooltip: 'نسخ رابط الملف',
                              onPressed:
                                  _busy ? null : () => _copyLink(data),
                              icon: const Icon(Icons.link_rounded, size: 18),
                            ),
                            if (widget.canDelete)
                              IconButton(
                                tooltip: 'حذف المرفق',
                                onPressed: _busy
                                    ? null
                                    : () => _deleteDocument(document),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('إغلاق'),
        ),
      ],
    );
  }
}
