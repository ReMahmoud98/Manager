import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../attendance/attendance_repository.dart';
import '../attendance/attendance_screen.dart';
import '../attendance/employee_attendance_screen.dart';
import '../expenses/expenses_screen.dart';
import '../employees/employees_screen.dart';
import '../leaves/leaves_screen.dart';
import '../notifications/notifications_dialog.dart';
import '../payroll/payroll_screen.dart';
import '../projects/projects_screen.dart';
import '../reports/reports_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.orgId, required this.role});

  final String orgId;
  final String role;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _selectedIndex = 0;

  bool get _canManage =>
      ['owner', 'admin', 'manager'].contains(widget.role);

  List<_Destination> get _destinations => [
        const _Destination(
          label: 'الرئيسية',
          icon: Icons.space_dashboard_outlined,
          selectedIcon: Icons.space_dashboard_rounded,
        ),
        if (_canManage) ...[
          const _Destination(
            label: 'الموظفون',
            icon: Icons.groups_outlined,
            selectedIcon: Icons.groups_rounded,
          ),
          const _Destination(
            label: 'الحضور والانصراف',
            icon: Icons.schedule_outlined,
            selectedIcon: Icons.schedule_rounded,
          ),
        ] else
          const _Destination(
            label: 'الحضور والانصراف',
            icon: Icons.schedule_outlined,
            selectedIcon: Icons.schedule_rounded,
          ),
        const _Destination(
          label: 'المشاريع',
          icon: Icons.apartment_outlined,
          selectedIcon: Icons.apartment_rounded,
        ),
        if (_canManage)
          const _Destination(
            label: 'المصروفات',
            icon: Icons.receipt_long_outlined,
            selectedIcon: Icons.receipt_long_rounded,
          ),
        const _Destination(
          label: 'الرواتب',
          icon: Icons.account_balance_wallet_outlined,
          selectedIcon: Icons.account_balance_wallet_rounded,
        ),
        const _Destination(
          label: 'الإجازات',
          icon: Icons.event_note_outlined,
          selectedIcon: Icons.event_note_rounded,
        ),
        if (_canManage)
          const _Destination(
            label: 'التقارير',
            icon: Icons.assessment_outlined,
            selectedIcon: Icons.assessment_rounded,
          ),
      ];

  void _select(int index) => setState(() => _selectedIndex = index);

  @override
  void didUpdateWidget(covariant DashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.role != widget.role) {
      _selectedIndex = 0;
    }
  }

  Widget _selectedPage() {
    if (_selectedIndex == 0) {
      return _OverviewPage(
        orgId: widget.orgId,
        role: widget.role,
        onOpenEmployees: _canManage ? () => _select(1) : null,
        onOpenAttendance: () => _select(_canManage ? 2 : 1),
        onOpenProjects: () => _select(_canManage ? 3 : 2),
        onOpenExpenses: _canManage ? () => _select(4) : null,
        onOpenPayroll: () => _select(_canManage ? 5 : 3),
        onOpenLeaves: () => _select(_canManage ? 6 : 4),
        onOpenReports: _canManage ? () => _select(7) : null,
      );
    }
    if (_canManage && _selectedIndex == 1) {
      return EmployeesScreen(orgId: widget.orgId, role: widget.role);
    }
    if (_canManage && _selectedIndex == 2) {
      return AttendanceScreen(orgId: widget.orgId);
    }
    if (!_canManage && _selectedIndex == 1) {
      return EmployeeAttendanceScreen(orgId: widget.orgId);
    }
    if (_selectedIndex == (_canManage ? 3 : 2)) {
      return ProjectsScreen(orgId: widget.orgId, role: widget.role);
    }
    if (_canManage && _selectedIndex == 4) {
      return ExpensesScreen(orgId: widget.orgId, role: widget.role);
    }
    if (_selectedIndex == (_canManage ? 5 : 3)) {
      return PayrollScreen(orgId: widget.orgId, role: widget.role);
    }
    if (_selectedIndex == (_canManage ? 6 : 4)) {
      return LeavesScreen(orgId: widget.orgId, role: widget.role);
    }
    if (_canManage && _selectedIndex == 7) {
      return ReportsScreen(orgId: widget.orgId);
    }
    return _OverviewPage(orgId: widget.orgId, role: widget.role);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = constraints.maxWidth >= 1000;
        return Scaffold(
          body: SafeArea(
            child: Row(
              children: [
                if (desktop)
                  _DesktopSidebar(
                    destinations: _destinations,
                    selectedIndex: _selectedIndex,
                    onSelect: _select,
                  ),
                Expanded(
                  child: Column(
                    children: [
                      _TopBar(
                        title: _destinations[_selectedIndex].label,
                        orgId: widget.orgId,
                        onSignOut: () async {
                          await FirebaseAuth.instance.signOut();
                        },
                      ),
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          child: KeyedSubtree(
                            key: ValueKey(_selectedIndex),
                            child: _selectedPage(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: desktop
              ? null
              : _MobileNavigationBar(
                  destinations: _destinations,
                  selectedIndex: _selectedIndex,
                  onSelect: _select,
                ),
        );
      },
    );
  }
}

class _MobileNavigationBar extends StatefulWidget {
  const _MobileNavigationBar({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
  });

  final List<_Destination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  State<_MobileNavigationBar> createState() => _MobileNavigationBarState();
}

class _MobileNavigationBarState extends State<_MobileNavigationBar> {
  final ScrollController _scrollController = ScrollController();

  @override
  void didUpdateWidget(covariant _MobileNavigationBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        final position = _scrollController.position;
        const itemWidth = 88.0;
        final centeredOffset = (widget.selectedIndex * itemWidth +
                itemWidth / 2 -
                position.viewportDimension / 2)
            .clamp(0.0, position.maxScrollExtent)
            .toDouble();
        _scrollController.animateTo(
          centeredOffset,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        height: 76,
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppTheme.line)),
        ),
        child: SingleChildScrollView(
          controller: _scrollController,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            children: [
              for (var index = 0; index < widget.destinations.length; index++)
                _MobileNavigationItem(
                  destination: widget.destinations[index],
                  selected: widget.selectedIndex == index,
                  onTap: () => widget.onSelect(index),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MobileNavigationItem extends StatelessWidget {
  const _MobileNavigationItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final _Destination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = destination.label == 'الحضور والانصراف'
        ? 'الدوام'
        : destination.label;
    return SizedBox(
      width: 88,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Semantics(
          selected: selected,
          child: Material(
            color: selected ? AppTheme.softBlue : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(vertical: 8, horizontal: 3),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      selected ? destination.selectedIcon : destination.icon,
                      size: 21,
                      color: selected ? AppTheme.primary : AppTheme.muted,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: selected ? AppTheme.ink : AppTheme.muted,
                        fontSize: 11,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Destination {
  const _Destination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
  });

  final List<_Destination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 248,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(left: BorderSide(color: AppTheme.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 28),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppTheme.softBlue,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(
                    Icons.business_center_rounded,
                    color: AppTheme.primary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Manager',
                      style: TextStyle(
                        color: AppTheme.ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'إدارة الموارد البشرية',
                      style: TextStyle(color: AppTheme.muted, fontSize: 11),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Text(
              'القائمة الرئيسية',
              style: TextStyle(
                color: AppTheme.muted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 12),
              children: [
                for (var index = 0; index < destinations.length; index++)
                  _SidebarItem(
                    destination: destinations[index],
                    selected: selectedIndex == index,
                    onTap: () => onSelect(index),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          const Padding(
            padding: EdgeInsets.all(20),
            child: Text(
              'Manager  •  نظام إدارة العمل',
              style: TextStyle(color: AppTheme.muted, fontSize: 11),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final _Destination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: Material(
        color: selected ? AppTheme.softBlue : Colors.transparent,
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
            child: Row(
              children: [
                Icon(
                  selected ? destination.selectedIcon : destination.icon,
                  size: 20,
                  color: selected ? AppTheme.primary : AppTheme.muted,
                ),
                const SizedBox(width: 12),
                Text(
                  destination.label,
                  style: TextStyle(
                    color: selected ? AppTheme.ink : AppTheme.muted,
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.orgId,
    required this.onSignOut,
  });

  final String title;
  final String orgId;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final compact = MediaQuery.sizeOf(context).width < 500;
    return Container(
      height: 72,
      padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 24),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppTheme.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Manager  •  إدارة الفريق والعمليات اليومية',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppTheme.muted, fontSize: 11),
                ),
              ],
            ),
          ),
          if (user?.email != null && MediaQuery.sizeOf(context).width >= 650)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 12),
                child: Text(
                  user!.email!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
              ),
            ),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('organizations')
                .doc(orgId)
                .collection('notifications')
                .where('uid', isEqualTo: user?.uid ?? '')
                .where('read', isEqualTo: false)
                .snapshots(),
            builder: (context, snapshot) {
              final unread = snapshot.data?.size ?? 0;
              return IconButton(
                tooltip: unread == 0
                    ? 'الإشعارات'
                    : 'الإشعارات • $unread غير مقروء',
                onPressed: user == null
                    ? null
                    : () => showDialog<void>(
                          context: context,
                          builder: (_) =>
                              NotificationsDialog(orgId: orgId),
                        ),
                style: IconButton.styleFrom(
                  backgroundColor: AppTheme.canvas,
                  foregroundColor: AppTheme.ink,
                ),
                icon: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const Icon(Icons.notifications_none_rounded, size: 19),
                    if (unread > 0)
                      PositionedDirectional(
                        top: -6,
                        end: -7,
                        child: Container(
                          constraints: const BoxConstraints(
                            minWidth: 15,
                            minHeight: 15,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 3,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.primary,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            unread > 9 ? '9+' : unread.toString(),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 8,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'تسجيل الخروج',
            onPressed: onSignOut,
            style: IconButton.styleFrom(
              backgroundColor: AppTheme.canvas,
              foregroundColor: AppTheme.ink,
            ),
            icon: const Icon(Icons.logout_rounded, size: 19),
          ),
        ],
      ),
    );
  }
}

class _OverviewPage extends StatelessWidget {
  const _OverviewPage({
    required this.orgId,
    required this.role,
    this.onOpenEmployees,
    this.onOpenAttendance,
    this.onOpenProjects,
    this.onOpenExpenses,
    this.onOpenLeaves,
    this.onOpenPayroll,
    this.onOpenReports,
  });

  final String orgId;
  final String role;
  final VoidCallback? onOpenEmployees;
  final VoidCallback? onOpenAttendance;
  final VoidCallback? onOpenProjects;
  final VoidCallback? onOpenExpenses;
  final VoidCallback? onOpenLeaves;
  final VoidCallback? onOpenPayroll;
  final VoidCallback? onOpenReports;

  bool get _canManage =>
      ['owner', 'admin', 'manager'].contains(role);

  @override
  Widget build(BuildContext context) {
    final today = AttendanceRepository.dateKeyFor(DateTime.now());
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontalPadding = constraints.maxWidth < 500 ? 18.0 : 28.0;
        final availableWidth =
            constraints.maxWidth - (horizontalPadding * 2);
        final width = availableWidth > 1280 ? 1280.0 : availableWidth;
        final contentWidth = width;
        final columns =
            contentWidth >= 1024 ? 4 : contentWidth >= 650 ? 2 : 1;
        final spacing = 14.0;
        final cardWidth =
            (contentWidth - (spacing * (columns - 1))) / columns;

        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: 26,
          ),
          child: Center(
            child: SizedBox(
              width: width,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _WelcomePanel(canManage: _canManage),
                  const SizedBox(height: 28),
                  const _SectionHeading(
                    title: 'نظرة عامة',
                    subtitle: 'ملخص سريع عن العمل اليوم',
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: [
                      SizedBox(
                        width: cardWidth,
                        child: _LiveMetric(
                          title: 'الموظفون',
                          description: 'إجمالي سجلات الموظفين',
                          icon: Icons.groups_outlined,
                          tint: AppTheme.softBlue,
                          valueStream: _canManage
                              ? FirebaseFirestore.instance
                                  .collection('organizations')
                                  .doc(orgId)
                                  .collection('employees')
                                  .snapshots()
                              : null,
                        ),
                      ),
                      SizedBox(
                        width: cardWidth,
                        child: _LiveMetric(
                          title: 'الحضور اليوم',
                          description: 'سجلات الدوام المسجلة',
                          icon: Icons.fact_check_outlined,
                          tint: AppTheme.softGreen,
                          valueStream: _canManage
                              ? FirebaseFirestore.instance
                                  .collection('organizations')
                                  .doc(orgId)
                                  .collection('attendance')
                                  .where('dateKey', isEqualTo: today)
                                  .snapshots()
                              : null,
                        ),
                      ),
                      SizedBox(
                        width: cardWidth,
                        child: _PendingLeaveMetric(
                          orgId: orgId,
                          canReview: _canManage,
                        ),
                      ),
                      SizedBox(
                        width: cardWidth,
                        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                          stream: FirebaseFirestore.instance
                              .collection('organizations')
                              .doc(orgId)
                              .collection('projects')
                              .snapshots(),
                          builder: (context, snapshot) => _MetricSurface(
                            title: 'المشاريع',
                            description: 'مشاريع ومواقع العمل',
                            value: snapshot.hasData
                                ? snapshot.data!.size.toString()
                                : snapshot.hasError
                                    ? '—'
                                    : '…',
                            icon: Icons.apartment_outlined,
                            tint: AppTheme.softBlue,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: cardWidth,
                        child: _LivePayrollMetric(
                          orgId: orgId,
                          role: role,
                        ),
                      ),
                      if (_canManage)
                        SizedBox(
                          width: cardWidth,
                          child: _ExpensesTotalMetric(orgId: orgId),
                        ),
                    ],
                  ),
                  if (_canManage) ...[
                    const SizedBox(height: 30),
                    const _SectionHeading(
                      title: 'الوصول السريع',
                      subtitle: 'انتقل مباشرة إلى المهام اليومية',
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 14,
                      runSpacing: 14,
                      children: [
                        SizedBox(
                          width: contentWidth >= 720
                              ? (contentWidth - 14) / 2
                              : contentWidth,
                          child: _QuickActionCard(
                            icon: Icons.person_search_outlined,
                            title: 'إدارة الموظفين',
                            subtitle: 'عرض الملفات وإضافة موظفين وتحديث بياناتهم',
                            onTap: onOpenEmployees,
                          ),
                        ),
                        SizedBox(
                          width: width >= 720 ? (width - 14) / 2 : width,
                          child: _QuickActionCard(
                            icon: Icons.schedule_outlined,
                            title: 'الحضور والانصراف',
                            subtitle: 'متابعة سجلات الدوام وتسجيل الانصراف',
                            onTap: onOpenAttendance,
                          ),
                        ),
                        SizedBox(
                          width: width >= 720 ? (width - 14) / 2 : width,
                          child: _QuickActionCard(
                            icon: Icons.apartment_outlined,
                            title: 'المشاريع ومواقع العمل',
                            subtitle: 'عرض المشاريع وتنظيم مواقع التنفيذ',
                            onTap: onOpenProjects,
                          ),
                        ),
                        if (onOpenExpenses != null)
                          SizedBox(
                            width: width >= 720 ? (width - 14) / 2 : width,
                            child: _QuickActionCard(
                              icon: Icons.receipt_long_outlined,
                              title: 'المصروفات',
                              subtitle: 'تسجيل المصروفات ومراجعة إجماليها',
                              onTap: onOpenExpenses,
                            ),
                          ),
                        if (onOpenPayroll != null)
                          SizedBox(
                            width: width >= 720 ? (width - 14) / 2 : width,
                            child: _QuickActionCard(
                              icon: Icons.account_balance_wallet_outlined,
                              title: 'الرواتب',
                              subtitle: 'مراجعة السجلات وتأكيد حالة الصرف',
                              onTap: onOpenPayroll,
                            ),
                          ),
                        if (onOpenReports != null)
                          SizedBox(
                            width: width >= 720 ? (width - 14) / 2 : width,
                            child: _QuickActionCard(
                              icon: Icons.assessment_outlined,
                              title: 'تقارير المؤسسة',
                              subtitle: 'ملخص التشغيل والمصروفات',
                              onTap: onOpenReports,
                            ),
                          ),
                        SizedBox(
                          width: width >= 720 ? (width - 14) / 2 : width,
                          child: _QuickActionCard(
                            icon: Icons.event_note_outlined,
                            title: 'طلبات الإجازات',
                            subtitle: 'إرسال الطلبات ومراجعة حالتها',
                            onTap: onOpenLeaves,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 24),
                  Text(
                    'يتم تحديث بيانات الموظفين والحضور من قاعدة البيانات مباشرة.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppTheme.muted,
                        ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WelcomePanel extends StatelessWidget {
  const _WelcomePanel({required this.canManage});

  final bool canManage;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 440;
        final introduction = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              canManage ? 'مرحبًا بك في Manager' : 'مرحبًا بك',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppTheme.ink,
                fontSize: 23,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              canManage
                  ? 'كل ما تحتاجه لمتابعة فريق العمل في مساحة واحدة.'
                  : 'يمكنك متابعة معلومات العمل والمهام المرتبطة بحسابك.',
              maxLines: compact ? 3 : 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFF627286),
                height: 1.5,
                fontSize: 13,
              ),
            ),
          ],
        );
        final symbol = Container(
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(17),
          ),
          child: const Icon(
            Icons.dashboard_customize_outlined,
            color: AppTheme.primary,
            size: 29,
          ),
        );

        return Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFFEAF0F5),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFDCE4EB)),
          ),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    symbol,
                    const SizedBox(height: 16),
                    introduction,
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: introduction),
                    const SizedBox(width: 18),
                    symbol,
                  ],
                ),
        );
      },
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: AppTheme.ink,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: const TextStyle(fontSize: 12, color: AppTheme.muted),
        ),
      ],
    );
  }
}

class _LiveMetric extends StatelessWidget {
  const _LiveMetric({
    required this.title,
    required this.description,
    required this.icon,
    required this.tint,
    required this.valueStream,
  });

  final String title;
  final String description;
  final IconData icon;
  final Color tint;
  final Stream<QuerySnapshot<Map<String, dynamic>>>? valueStream;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: valueStream,
      builder: (context, snapshot) {
        final value = valueStream == null
            ? '—'
            : snapshot.hasData
                ? snapshot.data!.size.toString()
                : snapshot.hasError
                    ? '—'
                    : '…';
        return _MetricSurface(
          title: title,
          description: description,
          value: value,
          icon: icon,
          tint: tint,
        );
      },
    );
  }
}

class _LivePayrollMetric extends StatelessWidget {
  const _LivePayrollMetric({
    required this.orgId,
    required this.role,
  });

  final String orgId;
  final String role;

  @override
  Widget build(BuildContext context) {
    final canManage = ['owner', 'admin', 'manager'].contains(role);
    final user = FirebaseAuth.instance.currentUser;
    final collection = FirebaseFirestore.instance
        .collection('organizations')
        .doc(orgId)
        .collection('payroll');
    final stream = canManage
        ? collection.snapshots()
        : collection.where('uid', isEqualTo: user?.uid ?? '').snapshots();
    final now = DateTime.now();
    final period =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snapshot) {
        final currentRows = snapshot.hasData
            ? snapshot.data!.docs.where(
                (doc) => doc.data()['period'] == period,
              )
            : const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
        final totalCents = currentRows.fold<int>(
          0,
          (sum, doc) =>
              sum + ((doc.data()['netCents'] as num?)?.toInt() ?? 0),
        );
        final value = snapshot.hasData
            ? (totalCents / 100).toStringAsFixed(2) + ' ₪'
            : snapshot.hasError
                ? '—'
                : '…';
        return _MetricSurface(
          title: 'الرواتب',
          description: canManage
              ? 'صافي سجلات الشهر الحالي'
              : 'صافي مستحقاتك للشهر الحالي',
          value: value,
          icon: Icons.account_balance_wallet_outlined,
          tint: AppTheme.softRose,
        );
      },
    );
  }
}

class _ExpensesTotalMetric extends StatelessWidget {
  const _ExpensesTotalMetric({required this.orgId});

  final String orgId;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('organizations')
          .doc(orgId)
          .collection('expenses')
          .snapshots(),
      builder: (context, snapshot) {
        final total = snapshot.hasData
            ? snapshot.data!.docs.fold<double>(
                0,
                (sum, doc) =>
                    sum + ((doc.data()['amount'] as num?)?.toDouble() ?? 0),
              )
            : 0.0;
        final value = snapshot.hasData
            ? total.toStringAsFixed(2) + ' ₪'
            : snapshot.hasError
                ? '—'
                : '…';
        return _MetricSurface(
          title: 'المصروفات',
          description: 'إجمالي المصروفات المسجلة',
          value: value,
          icon: Icons.receipt_long_outlined,
          tint: AppTheme.softRose,
        );
      },
    );
  }
}

class _PendingLeaveMetric extends StatelessWidget {
  const _PendingLeaveMetric({
    required this.orgId,
    required this.canReview,
  });

  final String orgId;
  final bool canReview;

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final collection = FirebaseFirestore.instance
        .collection('organizations')
        .doc(orgId)
        .collection('leaves');
    final stream = canReview
        ? collection.snapshots()
        : collection.where('uid', isEqualTo: user?.uid ?? '').snapshots();

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snapshot) {
        final pending = snapshot.hasData
            ? snapshot.data!.docs
                .where((doc) => doc.data()['status'] == 'pending')
                .length
                .toString()
            : snapshot.hasError
                ? '—'
                : '…';
        return _MetricSurface(
          title: 'طلبات الإجازات',
          description: 'طلبات بانتظار المراجعة',
          value: pending,
          icon: Icons.event_available_outlined,
          tint: AppTheme.softAmber,
        );
      },
    );
  }
}

class _StaticMetric extends StatelessWidget {
  const _StaticMetric({
    required this.title,
    required this.description,
    required this.value,
    required this.icon,
    required this.tint,
  });

  final String title;
  final String description;
  final String value;
  final IconData icon;
  final Color tint;

  @override
  Widget build(BuildContext context) => _MetricSurface(
        title: title,
        description: description,
        value: value,
        icon: icon,
        tint: tint,
      );
}

class _MetricSurface extends StatelessWidget {
  const _MetricSurface({
    required this.title,
    required this.description,
    required this.value,
    required this.icon,
    required this.tint,
  });

  final String title;
  final String description;
  final String value;
  final IconData icon;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppTheme.line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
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
              const Spacer(),
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 25,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 17),
          Text(
            title,
            style: const TextStyle(
              color: AppTheme.ink,
              fontWeight: FontWeight.w700,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            description,
            style: const TextStyle(color: AppTheme.muted, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _QuickActionCard extends StatelessWidget {
  const _QuickActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            border: Border.all(color: AppTheme.line),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppTheme.softBlue,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: AppTheme.primary),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 11,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.arrow_back_ios_new_rounded,
                color: AppTheme.muted,
                size: 15,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
