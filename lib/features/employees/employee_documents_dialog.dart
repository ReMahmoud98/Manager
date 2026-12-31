import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:file_picker/file_picker.dart';
import 'package:cross_file/cross_file.dart';
import 'package:share_plus/share_plus.dart';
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
  static const int _maxFileBytes = 10 * 1024 * 1024;
  static const int _chunkSizeBytes = 640 * 1024;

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

  Future<void> _deleteFirestoreChunks(
    DocumentReference<Map<String, dynamic>> documentRef,
  ) async {
    final snapshot = await documentRef.collection('chunks').get();
    for (var offset = 0; offset < snapshot.docs.length; offset += 450) {
      final batch = FirebaseFirestore.instance.batch();
      for (final chunk in snapshot.docs.skip(offset).take(450)) {
        batch.delete(chunk.reference);
      }
      await batch.commit();
    }
  }

  Future<void> _saveFirestoreAttachment({
    required DocumentReference<Map<String, dynamic>> documentRef,
    required Uint8List bytes,
    required String fileName,
    required String objectName,
    required String contentType,
    required String uploadedBy,
  }) async {
    final chunks = documentRef.collection('chunks');
    final chunkCount = (bytes.length + _chunkSizeBytes - 1) ~/ _chunkSizeBytes;

    try {
      for (var index = 0; index < chunkCount; index++) {
        final start = index * _chunkSizeBytes;
        final end = (start + _chunkSizeBytes).clamp(0, bytes.length).toInt();
        final payload = base64Encode(bytes.sublist(start, end));
        await chunks.doc(index.toString().padLeft(4, '0')).set({
          'index': index,
          'payload': payload,
          'uploadedBy': uploadedBy,
        });
      }

      final storagePath =
          'firestore/organizations/${widget.orgId}/employees/${widget.employeeId}/$objectName';
      await documentRef.set({
        'fileName': fileName,
        'objectName': objectName,
        'storagePath': storagePath,
        'storageProvider': 'firestore',
        'contentType': contentType,
        'sizeBytes': bytes.length,
        'uploadedBy': uploadedBy,
        'uploadedAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      try {
        final metadata = await documentRef.get();
        if (!metadata.exists) {
          await _deleteFirestoreChunks(documentRef);
        }
      } catch (_) {
        // Preserve the original upload failure.
      }
      rethrow;
    }
  }

  Future<void> _pickAndUpload() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      _message(
        'رفع الملفات على Windows يحتاج إلى جسر API موحّد، وسيُفعّل بعد اكتمال ربط Windows.',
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
    if (file.size <= 0) {
      _message('الملف المختار فارغ أو تعذر تحديد حجمه.');
      return;
    }
    if (file.size > _maxFileBytes) {
      _message('الحد الأقصى لحجم الملف هو 10 ميغابايت.');
      return;
    }
    if (file.name.length > 200) {
      _message('اسم الملف طويل جدًا. اختر اسمًا أقصر من 200 حرف.');
      return;
    }

    Uint8List? bytes = file.bytes;
    if (bytes == null && file.readStream != null) {
      final builder = BytesBuilder(copy: false);
      try {
        await for (final chunk in file.readStream!) {
          builder.add(chunk);
          if (builder.length > _maxFileBytes) {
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
    if (bytes == null || bytes.isEmpty || bytes.length > _maxFileBytes) {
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
    final documentRef = _documents.doc();

    setState(() => _busy = true);
    try {
      await _saveFirestoreAttachment(
        documentRef: documentRef,
        bytes: bytes,
        fileName: file.name,
        objectName: objectName,
        contentType: contentType,
        uploadedBy: user.uid,
      );
      _message('تم حفظ المرفق ضمن قاعدة البيانات.');
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied' || error.code == 'unauthorized') {
        _message('ليست لديك صلاحية رفع المرفقات.');
      } else if (error.code == 'resource-exhausted') {
        _message('تم بلوغ أحد حدود الحصة المجانية لقاعدة البيانات.');
      } else {
        _message('تعذر حفظ الملف. تحقق من اتصال Firestore وقواعده.');
      }
    } catch (_) {
      _message('حدث خطأ أثناء حفظ المرفق.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareOrCopyDocument(
    QueryDocumentSnapshot<Map<String, dynamic>> document,
  ) async {
    final data = document.data();
    if (data['storageProvider'] != 'firestore') {
      await _copyLegacyStorageLink(data);
      return;
    }

    setState(() => _busy = true);
    try {
      final snapshot = await document.reference
          .collection('chunks')
          .orderBy('index')
          .get();
      if (snapshot.docs.isEmpty) {
        throw StateError('لا توجد أجزاء للملف.');
      }

      final builder = BytesBuilder(copy: false);
      for (var index = 0; index < snapshot.docs.length; index++) {
        final chunk = snapshot.docs[index].data();
        final payload = chunk['payload'];
        if (chunk['index'] != index || payload is! String) {
          throw StateError('بيانات الملف غير مكتملة.');
        }
        builder.add(base64Decode(payload));
      }

      final bytes = builder.takeBytes();
      final expectedSize = data['sizeBytes'];
      if (expectedSize is! int || bytes.length != expectedSize) {
        throw StateError('حجم الملف لا يطابق بياناته المحفوظة.');
      }

      final fileName = data['fileName'] as String? ?? 'employee-file';
      final contentType =
          data['contentType'] as String? ?? 'application/octet-stream';
      final renderBox = context.findRenderObject() as RenderBox?;
      final origin = renderBox == null
          ? null
          : renderBox.localToGlobal(Offset.zero) & renderBox.size;

      await Share.shareXFiles(
        [
          XFile.fromData(
            bytes,
            name: fileName,
            mimeType: contentType,
          ),
        ],
        subject: fileName,
        text: 'مرفق الموظف: $fileName',
        sharePositionOrigin: origin,
        fileNameOverrides: [fileName],
      );
      _message('تم فتح خيارات مشاركة الملف أو حفظه.');
    } on FirebaseException catch (error) {
      _message(error.code == 'permission-denied'
          ? 'ليست لديك صلاحية قراءة هذا الملف.'
          : 'تعذر تحميل الملف من قاعدة البيانات.');
    } catch (_) {
      _message('تعذر تجهيز الملف للمشاركة؛ قد تكون بياناته غير مكتملة.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyLegacyStorageLink(Map<String, dynamic> data) async {
    final storagePath = data['storagePath'];
    if (storagePath is! String || storagePath.isEmpty) {
      _message('مسار الملف غير متاح.');
      return;
    }
    try {
      final url =
          await FirebaseStorage.instance.ref(storagePath).getDownloadURL();
      await Clipboard.setData(ClipboardData(text: url));
      _message(
        'تم نسخ رابط الملف. يحتوي على رمز وصول؛ لا ترسله إلا لمن تسمح لهم المؤسسة برؤية الملف.',
      );
    } on FirebaseException {
      _message('تعذر إنشاء رابط الملف القديم. تحقق من صلاحية الوصول.');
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
      final data = document.data();
      if (data['storageProvider'] == 'firestore') {
        await _deleteFirestoreChunks(document.reference);
      } else {
        final storagePath = data['storagePath'];
        if (storagePath is String && storagePath.isNotEmpty) {
          try {
            await FirebaseStorage.instance.ref(storagePath).delete();
          } on FirebaseException catch (error) {
            if (error.code != 'object-not-found') rethrow;
          }
        }
      }
      await document.reference.delete();
      _message('تم حذف المرفق.');
    } on FirebaseException catch (error) {
      _message(error.code == 'permission-denied'
          ? 'حذف المرفقات متاح للمالك ومسؤول المؤسسة فقط.'
          : 'تعذر حذف الملف. تحقق من صلاحية الوصول.');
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
    final screenSize = MediaQuery.sizeOf(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final dialogWidth =
        (screenSize.width - 48).clamp(0.0, 560.0).toDouble();
    final availableHeight = (screenSize.height - viewInsets.vertical - 176)
        .clamp(120.0, 480.0)
        .toDouble();
    final dialogHeight =
        (screenSize.height * 0.55).clamp(120.0, availableHeight).toDouble();

    return AlertDialog(
      title: Text(
        'مرفقات ${widget.employeeName}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      content: SizedBox(
        width: dialogWidth,
        height: dialogHeight,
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
              'PDF أو JPEG أو PNG أو WebP • حتى 10 MB لكل ملف • الحفظ ضمن حصة Firestore المجانية',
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
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'تعذر تحميل قائمة المرفقات. تحقق من قواعد Firestore.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppTheme.muted,
                              fontSize: 11,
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
                              tooltip: 'مشاركة الملف أو حفظه',
                              onPressed:
                                  _busy ? null : () => _shareOrCopyDocument(document),
                              icon: const Icon(Icons.share_outlined, size: 18),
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
