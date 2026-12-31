import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/firebase/firebase_bootstrap.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/manager_form_layout.dart';
import 'auth_repository.dart';
import 'registration_screen.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  static final RegExp _emailPattern =
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+
    if (!_formKey.currentState!.validate()) return;
    if (!FirebaseBootstrap.isConfigured) {
      setState(() => _error = FirebaseBootstrap.initializationError != null
          ? 'تعذر تهيئة Firebase: ${FirebaseBootstrap.initializationError}'
          : 'إعداد Firebase غير متاح لهذه المنصة بعد.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AuthRepository(FirebaseAuth.instance).signIn(
        email: _email.text,
        password: _password.text,
      );
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = _messageFor(e.code));
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر تسجيل الدخول. حاول مرة أخرى.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetPassword() async {
    final email = _email.text.trim();
    if (!_isValidEmail(email)) {
      setState(() => _error = 'أدخل بريدك الإلكتروني أولاً.');
      return;
    }
    if (!FirebaseBootstrap.isConfigured) {
      setState(() => _error = 'إعداد Firebase غير متاح لهذه المنصة بعد.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AuthRepository(FirebaseAuth.instance)
          .sendPasswordReset(email: email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'إذا كان الحساب موجوداً، ستصلك رسالة لإعادة تعيين كلمة المرور.',
            ),
          ),
        );
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = _messageFor(e.code));
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر إرسال الطلب حالياً.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _messageFor(String code) {
    switch (code) {
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'بيانات تسجيل الدخول غير صحيحة.';
      case 'invalid-email':
        return 'صيغة البريد الإلكتروني غير صحيحة.';
      case 'too-many-requests':
        return 'محاولات كثيرة. يرجى المحاولة لاحقاً.';
      case 'network-request-failed':
        return 'تحقق من اتصال الإنترنت.';
      default:
        return 'تعذر تسجيل الدخول حالياً.';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ManagerFormLayout(
        icon: Icons.business_center_outlined,
        title: 'مرحباً بك في Manager',
        subtitle: 'سجّل الدخول لمتابعة فريق العمل والعمليات اليومية.',
        footer: 'نظام موحّد لإدارة الموظفين والدوام والعمليات الإدارية.',
        child: AutofillGroup(
          child: Form(
            key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.none,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.username, AutofillHints.email],
                decoration: const InputDecoration(
                  labelText: 'البريد الإلكتروني',
                  prefixIcon: Icon(Icons.mail_outline_rounded),
                ),
                validator: (value) =>
                    value == null || !_isValidEmail(value)
                        ? 'أدخل بريداً إلكترونياً صحيحاً.'
                        : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _password,
                obscureText: _obscure,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.none,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                onFieldSubmitted: (_) => _busy ? null : _signIn(),
                decoration: InputDecoration(
                  labelText: 'كلمة المرور',
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    tooltip: _obscure ? 'إظهار كلمة المرور' : 'إخفاء كلمة المرور',
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
                validator: (value) => value == null || value.length < 6
                    ? 'كلمة المرور يجب أن تكون 6 أحرف على الأقل.'
                    : null,
              ),
              if (!FirebaseBootstrap.isConfigured) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.softAmber,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text(
                    FirebaseBootstrap.initializationError ??
                        'يجب إكمال إعداد Firebase لهذه المنصة قبل تسجيل الدخول.',
                    style: const TextStyle(
                      color: Color(0xFF786B55),
                      fontSize: 11,
                      height: 1.5,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: _busy || !FirebaseBootstrap.isConfigured
                      ? null
                      : _resetPassword,
                  child: const Text('نسيت كلمة المرور؟'),
                ),
              ),
              if (_error != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.softRose,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      color: Color(0xFF865858),
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              FilledButton(
                onPressed: _busy || !FirebaseBootstrap.isConfigured ? null : _signIn,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: _busy
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('تسجيل الدخول'),
                ),
              ),
              const SizedBox(height: 12),
              if (FirebaseBootstrap.isConfigured)
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const RegistrationScreen(),
                            ),
                          ),
                  icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
                  label: const Text('إنشاء حساب مدير المؤسسة'),
                ),
            ],
          ),
          ),
        ),
      ),
    );
  }
}
);

  bool _isValidEmail(String value) => _emailPattern.hasMatch(value.trim());

  Future<void> _signIn() async {
    if (!_formKey.currentState!.validate()) return;
    if (!FirebaseBootstrap.isConfigured) {
      setState(() => _error = FirebaseBootstrap.initializationError != null
          ? 'تعذر تهيئة Firebase: ${FirebaseBootstrap.initializationError}'
          : 'إعداد Firebase غير متاح لهذه المنصة بعد.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AuthRepository(FirebaseAuth.instance).signIn(
        email: _email.text,
        password: _password.text,
      );
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = _messageFor(e.code));
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر تسجيل الدخول. حاول مرة أخرى.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetPassword() async {
    final email = _email.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = 'أدخل بريدك الإلكتروني أولاً.');
      return;
    }
    if (!FirebaseBootstrap.isConfigured) {
      setState(() => _error = 'إعداد Firebase غير متاح لهذه المنصة بعد.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AuthRepository(FirebaseAuth.instance)
          .sendPasswordReset(email: email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'إذا كان الحساب موجوداً، ستصلك رسالة لإعادة تعيين كلمة المرور.',
            ),
          ),
        );
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = _messageFor(e.code));
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر إرسال الطلب حالياً.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _messageFor(String code) {
    switch (code) {
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'بيانات تسجيل الدخول غير صحيحة.';
      case 'invalid-email':
        return 'صيغة البريد الإلكتروني غير صحيحة.';
      case 'too-many-requests':
        return 'محاولات كثيرة. يرجى المحاولة لاحقاً.';
      case 'network-request-failed':
        return 'تحقق من اتصال الإنترنت.';
      default:
        return 'تعذر تسجيل الدخول حالياً.';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ManagerFormLayout(
        icon: Icons.business_center_outlined,
        title: 'مرحباً بك في Manager',
        subtitle: 'سجّل الدخول لمتابعة فريق العمل والعمليات اليومية.',
        footer: 'نظام موحّد لإدارة الموظفين والدوام والعمليات الإدارية.',
        child: AutofillGroup(
          child: Form(
            key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.none,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.username, AutofillHints.email],
                decoration: const InputDecoration(
                  labelText: 'البريد الإلكتروني',
                  prefixIcon: Icon(Icons.mail_outline_rounded),
                ),
                validator: (value) =>
                    value == null || !_isValidEmail(value)
                        ? 'أدخل بريداً إلكترونياً صحيحاً.'
                        : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _password,
                obscureText: _obscure,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.none,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                onFieldSubmitted: (_) => _busy ? null : _signIn(),
                decoration: InputDecoration(
                  labelText: 'كلمة المرور',
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    tooltip: _obscure ? 'إظهار كلمة المرور' : 'إخفاء كلمة المرور',
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
                validator: (value) => value == null || value.length < 6
                    ? 'كلمة المرور يجب أن تكون 6 أحرف على الأقل.'
                    : null,
              ),
              if (!FirebaseBootstrap.isConfigured) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.softAmber,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text(
                    FirebaseBootstrap.initializationError ??
                        'يجب إكمال إعداد Firebase لهذه المنصة قبل تسجيل الدخول.',
                    style: const TextStyle(
                      color: Color(0xFF786B55),
                      fontSize: 11,
                      height: 1.5,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: _busy || !FirebaseBootstrap.isConfigured
                      ? null
                      : _resetPassword,
                  child: const Text('نسيت كلمة المرور؟'),
                ),
              ),
              if (_error != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.softRose,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      color: Color(0xFF865858),
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              FilledButton(
                onPressed: _busy || !FirebaseBootstrap.isConfigured ? null : _signIn,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: _busy
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('تسجيل الدخول'),
                ),
              ),
              const SizedBox(height: 12),
              if (FirebaseBootstrap.isConfigured)
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const RegistrationScreen(),
                            ),
                          ),
                  icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
                  label: const Text('إنشاء حساب مدير المؤسسة'),
                ),
            ],
          ),
          ),
        ),
      ),
    );
  }
}
