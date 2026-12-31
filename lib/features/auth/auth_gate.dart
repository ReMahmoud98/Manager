import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/firebase/firebase_bootstrap.dart';
import '../dashboard/dashboard_screen.dart';
import '../organization/organization_setup_screen.dart';
import 'auth_screen.dart';

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    if (!FirebaseBootstrap.isConfigured) {
      return const AuthScreen();
    }

    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, authSnapshot) {
        if (authSnapshot.connectionState == ConnectionState.waiting) {
          return const _LoadingScreen();
        }
        final user = authSnapshot.data;
        if (user == null) return const AuthScreen();

        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('users')
              .doc(user.uid)
              .snapshots(),
          builder: (context, profileSnapshot) {
            if (profileSnapshot.connectionState == ConnectionState.waiting) {
              return const _LoadingScreen();
            }
            if (profileSnapshot.hasError) {
              return _AccountErrorScreen(
                message:
                    'تعذر تحميل ملف الحساب. تحقق من قواعد Firestore واتصال الإنترنت.',
                onSignOut: () => FirebaseAuth.instance.signOut(),
                onRetry: () => Navigator.of(context).pushReplacement(
                  MaterialPageRoute<void>(
                    builder: (_) => const AuthGate(),
                  ),
                ),
              );
            }
            if (!profileSnapshot.hasData || !profileSnapshot.data!.exists) {
              return const OrganizationSetupScreen();
            }

            final profile = profileSnapshot.data!.data();
            final orgId = profile?['orgId'];
            if (orgId is! String || orgId.isEmpty) {
              return const OrganizationSetupScreen();
            }

            return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('organizations')
                  .doc(orgId)
                  .collection('members')
                  .doc(user.uid)
                  .snapshots(),
              builder: (context, membershipSnapshot) {
                if (membershipSnapshot.connectionState ==
                    ConnectionState.waiting) {
                  return const _LoadingScreen();
                }
                if (membershipSnapshot.hasError) {
                  return _AccountErrorScreen(
                    message:
                        'تعذر التحقق من عضوية المؤسسة. تحقق من قواعد Firestore.',
                    onSignOut: () => FirebaseAuth.instance.signOut(),
                onRetry: () => Navigator.of(context).pushReplacement(
                  MaterialPageRoute<void>(
                    builder: (_) => const AuthGate(),
                  ),
                ),
                  );
                }
                final membership = membershipSnapshot.data?.data();
                if (membership == null || membership['status'] != 'active') {
                  return _AccountErrorScreen(
                    message:
                        'لا توجد عضوية نشطة لهذا الحساب في المؤسسة. تواصل مع مدير المؤسسة.',
                    onSignOut: () => FirebaseAuth.instance.signOut(),
                onRetry: () => Navigator.of(context).pushReplacement(
                  MaterialPageRoute<void>(
                    builder: (_) => const AuthGate(),
                  ),
                ),
                  );
                }
                return DashboardScreen(
                  orgId: orgId,
                  role: membership['role'] as String? ?? 'employee',
                );
              },
            );
          },
        );
      },
    );
  }
}

class _LoadingScreen extends StatelessWidget {
  const _LoadingScreen();

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
}

class _AccountErrorScreen extends StatelessWidget {
  const _AccountErrorScreen({
    required this.message,
    required this.onSignOut,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onSignOut;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.cloud_off_rounded, size: 48),
                  const SizedBox(height: 12),
                  Text(message, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('إعادة المحاولة'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: onSignOut,
                      child: const Text('تسجيل الخروج'),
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
