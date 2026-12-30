import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'organization_repository.dart';

class OrganizationSetupScreen extends StatefulWidget {
  const OrganizationSetupScreen({super.key});

  @override
  State<OrganizationSetupScreen> createState() =>
      _OrganizationSetupScreenState();
}

class _OrganizationSetupScreenState extends State<OrganizationSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _organizationName = TextEditingController();
  final _displayName = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _displayName.text =
        FirebaseAuth.instance.currentUser?.displayName?.trim() ?? '';
  }

  @override
  void dispose() {
    _organizationName.dispose();
    _displayName.dispose();
    super.dispose();
  }

  Future<void> _createOrganization() async {
    if (!_formKey.currentState!.validate()) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      setState(() => _error = 'انتهت جلسة الدخول. سجّل الدخول مرة أخرى.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      await OrganizationRepository(FirebaseFirestore.instance)
          .createOwnerOrganization(
        user: user,
        organizationName: _organizationName.text,
        displayName: _displayName.text,
      );
    } on FirebaseException catch (e) {
      if (mounted) {
        setState(() => _error = e.code == 'permission-denied'
            ? 'رفضت قواعد Firestore العملية. راجع نشر قواعد الأمان للمشروع.'
            : 'تعذر حفظ بيانات المؤسسة. تحقق من الاتصال وحاول مجدداً.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error =
            e is StateError ? e.message.toString() : 'حدث خطأ غير متوقع أثناء الإعداد.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('إعداد المؤسسة'),
        actions: [
          IconButton(
            tooltip: 'تسجيل الخروج',
            onPressed: _busy ? null : () => FirebaseAuth.instance.signOut(),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.apartment_rounded,
                      size: 58, color: Color(0xFF2563EB)),
                  const SizedBox(height: 16),
                  const Text(
                    'أنشئ مؤسسة Manager',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'هذه الخطوة تنشئ ملف المؤسسة وعضوية المالك للحساب الحالي.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 28),
                  TextFormField(
                    controller: _organizationName,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'اسم المؤسسة',
                      prefixIcon: Icon(Icons.business_outlined),
                    ),
                    validator: (value) => value == null || value.trim().length < 2
                        ? 'أدخل اسم المؤسسة (حرفان على الأقل).'
                        : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _displayName,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      labelText: 'اسم المدير',
                      prefixIcon: Icon(Icons.person_outline_rounded),
                    ),
                    validator: (value) => value == null || value.trim().length < 2
                        ? 'أدخل اسم المدير.'
                        : null,
                    onFieldSubmitted: (_) =>
                        _busy ? null : _createOrganization(),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 14),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  FilledButton(
                    onPressed: _busy ? null : _createOrganization,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: _busy
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('إنشاء المؤسسة والمتابعة'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
