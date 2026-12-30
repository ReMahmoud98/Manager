import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../attendance/attendance_repository.dart';
import '../attendance/attendance_screen.dart';
import '../employees/employees_screen.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key, required this.orgId, required this.role});

  final String orgId;
  final String role;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Manager', style: TextStyle(fontWeight: FontWeight.w800)),
            Text('نظام إدارة العمال والموظفين',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.normal)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'تسجيل الخروج',
            onPressed: () async {
              await FirebaseAuth.instance.signOut();
            },
            icon: const Icon(Icons.logout_rounded),
          ),
          IconButton(
            tooltip: 'الإشعارات',
            onPressed: () {},
            icon: const Icon(Icons.notifications_none_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 1000
                ? 4
                : constraints.maxWidth >= 600
                    ? 3
                    : 2;
            return SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF14243A), Color(0xFF28558A)],
                        begin: Alignment.topRight,
                        end: Alignment.bottomLeft,
                      ),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('لوحة التحكم',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                            )),
                        SizedBox(height: 8),
                        Text('تابع فريق العمل والعمليات اليومية من مكان واحد.',
                            style: TextStyle(color: Colors.white70)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text('نظرة عامة',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  GridView.count(
                    crossAxisCount: columns,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: constraints.maxWidth < 400 ? 1.15 : 1.45,
                    children: [
                      if (['owner', 'admin', 'manager'].contains(role))
                        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                          stream: FirebaseFirestore.instance
                              .collection('organizations')
                              .doc(orgId)
                              .collection('employees')
                              .snapshots(),
                          builder: (context, snapshot) {
                            final value = snapshot.hasData
                                ? snapshot.data!.size.toString()
                                : snapshot.hasError
                                    ? '—'
                                    : '…';
                            return _MetricCard(
                              title: 'الموظفون',
                              value: value,
                              icon: Icons.groups_rounded,
                              color: const Color(0xFF2563EB),
                            );
                          },
                        )
                      else
                        const _MetricCard(
                          title: 'الموظفون',
                          value: '—',
                          icon: Icons.groups_rounded,
                          color: Color(0xFF2563EB),
                        ),
                      if (['owner', 'admin', 'manager'].contains(role))
                        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                          stream: FirebaseFirestore.instance
                              .collection('organizations')
                              .doc(orgId)
                              .collection('attendance')
                              .where(
                                'dateKey',
                                isEqualTo: AttendanceRepository.dateKeyFor(
                                  DateTime.now(),
                                ),
                              )
                              .snapshots(),
                          builder: (context, snapshot) => _MetricCard(
                            title: 'الحضور اليوم',
                            value: snapshot.hasData
                                ? snapshot.data!.size.toString()
                                : snapshot.hasError
                                    ? '—'
                                    : '…',
                            icon: Icons.fact_check_rounded,
                            color: const Color(0xFF0F9D78),
                          ),
                        )
                      else
                        const _MetricCard(
                          title: 'الحضور اليوم',
                          value: '—',
                          icon: Icons.fact_check_rounded,
                          color: Color(0xFF0F9D78),
                        ),
                      _MetricCard(
                        title: 'الإجازات',
                        value: '—',
                        icon: Icons.event_available_rounded,
                        color: Color(0xFFB7791F),
                      ),
                      _MetricCard(
                        title: 'المستحقات',
                        value: '₪ —',
                        icon: Icons.payments_rounded,
                        color: Color(0xFF7C3AED),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  const Text('الإدارة',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  if (['owner', 'admin', 'manager'].contains(role))
                    _MenuTile(
                      icon: Icons.badge_outlined,
                      title: 'إدارة الموظفين',
                      subtitle: 'الملفات والبيانات الوظيفية',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              EmployeesScreen(orgId: orgId, role: role),
                        ),
                      ),
                    ),
                  if (['owner', 'admin', 'manager'].contains(role))
                    _MenuTile(
                      icon: Icons.schedule_rounded,
                      title: 'الحضور والانصراف',
                      subtitle: 'سجلات الدوام والتأخير',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => AttendanceScreen(orgId: orgId),
                        ),
                      ),
                    ),
                  const _MenuTile(
                    icon: Icons.account_balance_wallet_outlined,
                    title: 'الرواتب والسلف',
                    subtitle: 'الرواتب والخصومات والإضافي',
                  ),
                  const _MenuTile(
                    icon: Icons.apartment_rounded,
                    title: 'المشاريع ومواقع العمل',
                    subtitle: 'توزيع الفرق ومتابعة المواقع',
                  ),
                  const _MenuTile(
                    icon: Icons.bar_chart_rounded,
                    title: 'التقارير والمصروفات',
                    subtitle: 'ملخصات الأداء والحسابات',
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(icon, color: color, size: 26),
            Text(value,
                style:
                    const TextStyle(fontSize: 23, fontWeight: FontWeight.w800)),
            Text(title,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
        leading: CircleAvatar(
          backgroundColor: const Color(0xFFEAF0FC),
          foregroundColor: const Color(0xFF2563EB),
          child: Icon(icon),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_left_rounded),
        onTap: onTap,
      ),
    );
  }
}
