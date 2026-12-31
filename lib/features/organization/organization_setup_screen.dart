import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/widgets/manager_form_layout.dart';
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
  final _inviteCode = TextEditingController();
  bool _busy = false;
  bool _acceptingInvite = false;
  String? _error;
  String? _inviteError;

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
    _inviteCode.dispose();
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
        setState(() => _error = e is StateError
            ? e.message.toString()
            : 'حدث خطأ غير متوقع أثناء الإعداد.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _acceptInvite() async {
    final code = _inviteCode.text.trim();
    if (code.isEmpty) {
      setState(() => _inviteError = 'أدخل رمز الدعوة أولاً.');
      return;
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      setState(() => _inviteError = 'انتهت جلسة الدخول. سجّل الدخول مرة أخرى.');
      return;
    }

    setState(() {
      _acceptingInvite = true;
      _inviteError = null;
    });

    try {
      await user.reload();
      final refreshedUser = FirebaseAuth.instance.currentUser;
      if (refreshedUser == null) {
        throw StateError('انتهت جلسة الدخول. سجّل الدخول مرة أخرى.');
      }
      if (!refreshedUser.emailVerified) {
        await refreshedUser.sendEmailVerification();
        if (mounted) {
          setState(() {
            _inviteError =
                'يجب تأكيد بريدك أولاً. أرسلنا رسالة تحقق جديدة إلى بريدك؛ افتحها ثم أعد المحاولة.';
          });
        }
        return;
      }
      await refreshedUser.getIdToken(true);

      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('acceptEmployeeInvite')
          .call({'inviteCode': code});

      if (!mounted) return;
      setState(() => _inviteError = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم قبول الدعوة. جارٍ فتح مساحة عمل المؤسسة.'),
        ),
      );
    } on FirebaseFunctionsException catch (error) {
      final message = switch (error.code) {
        'invalid-argument' => 'رمز الدعوة غير صالح. تحقق من الرمز المنسوخ.',
        'permission-denied' => 'رمز الدعوة غير صحيح أو لم يعد منشئها مخولاً.',
        'not-found' => 'الدعوة أو المؤسسة غير موجودة.',
        'deadline-exceeded' => 'انتهت صلاحية الدعوة. اطلب رمزًا جديدًا.',
        'already-exists' => 'هذا الحساب لديه عضوية مسجلة بالفعل.',
        'failed-precondition' => error.message ??
            'لا يمكن قبول الدعوة بهذا الحساب. تحقق من البريد والمؤسسة.',
        'unauthenticated' => 'سجّل الدخول ثم حاول قبول الدعوة.',
        _ => 'تعذر قبول الدعوة. تحقق من الاتصال ونشر خدمات Firebase.',
      };
      if (mounted) setState(() => _inviteError = message);
    } on FirebaseAuthException catch (error) {
      if (mounted) {
        setState(() => _inviteError = error.code == 'network-request-failed'
            ? 'تحقق من اتصال الإنترنت ثم حاول مجددًا.'
            : 'تعذر التحقق من البريد الإلكتروني.');
      }
    } on StateError catch (error) {
      if (mounted) setState(() => _inviteError = error.message);
    } catch (_) {
      if (mounted) {
        setState(() =>
            _inviteError = 'تعذر قبول الدعوة. تحقق من الرمز وحاول مجددًا.');
      }
    } finally {
      if (mounted) setState(() => _acceptingInvite = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الإعداد الأولي'),
        actions: [
          IconButton(
            tooltip: 'تسجيل الخروج',
            onPressed: _busy || _acceptingInvite
              ? null
              : () => FirebaseAuth.instance.signOut(),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: ManagerFormLayout(
        icon: Icons.apartment_outlined,
        title: 'إعداد المؤسسة',
        subtitle:
            'أدخل بيانات المؤسسة لإنشاء مساحة العمل وربط حسابك بصفة المالك.',
        footer:
            'يمكنك إضافة الموظفين وإدارة بقية التفاصيل بعد إكمال هذه الخطوة.',
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: const Color(0xFFE2E7ED)),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'لديك رمز دعوة؟',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    'سجّل الدخول بالبريد الذي استلم الدعوة، وتأكد من صحة البريد قبل إدخال الرمز.',
                    style: TextStyle(fontSize: 11, height: 1.5),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _inviteCode,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.left,
                    minLines: 1,
                    maxLines: 2,
                    autocorrect: false,
                    enableSuggestions: false,
                    textCapitalization: TextCapitalization.none,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) =>
                        _acceptingInvite || _busy ? null : _acceptInvite(),
                    decoration: const InputDecoration(
                      labelText: 'رمز الدعوة',
                      hintText: 'الصق الرمز هنا',
                      prefixIcon: Icon(Icons.vpn_key_outlined),
                    ),
                  ),
                  if (_inviteError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _inviteError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontSize: 11,
                        height: 1.5,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _acceptingInvite || _busy ? null : _acceptInvite,
                    icon: _acceptingInvite
                        ? const SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.login_rounded, size: 17),
                    label: const Text('قبول الدعوة والانضمام'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            const Row(
              children: [
                Expanded(child: Divider()),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    'أو أنشئ مؤسسة جديدة',
                    style: TextStyle(fontSize: 11, color: Color(0xFF718096)),
                  ),
                ),
                Expanded(child: Divider()),
              ],
            ),
            const SizedBox(height: 18),
            Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              TextFormField(
                controller: _organizationName,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.organizationName],
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'اسم المؤسسة',
                  prefixIcon: Icon(Icons.business_outlined),
                ),
                validator: (value) =>
                    value == null || value.trim().length < 2
                        ? 'أدخل اسم المؤسسة (حرفان على الأقل).'
                        : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _displayName,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.name],
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'اسم المدير',
                  prefixIcon: Icon(Icons.person_outline_rounded),
                ),
                validator: (value) =>
                    value == null || value.trim().length < 2
                        ? 'أدخل اسم المدير.'
                        : null,
                onFieldSubmitted: (_) =>
                    _busy || _acceptingInvite ? null : _createOrganization(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 14),
                Text(
                  _error!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 22),
              FilledButton(
                onPressed: _busy || _acceptingInvite ? null : _createOrganization,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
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
            ],
          ),
        ),
      ),
    );
  }
}
