import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';
import '../attendance/attendance_repository.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, required this.orgId});

  final String orgId;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  late Future<_ReportData> _reportFuture;

  @override
  void initState() {
    super.initState();
    _reportFuture = _loadReport();
  }

  Future<_ReportData> _loadReport() async {
    final firestore = FirebaseFirestore.instance;
    final base = firestore.collection('organizations').doc(widget.orgId);
    final results = await Future.wait<QuerySnapshot<Map<String, dynamic>>>([
      base.collection('employees').get(),
      base.collection('attendance').get(),
      base.collection('leaves').get(),
      base.collection('projects').get(),
      base.collection('expenses').get(),
      base.collection('payroll').get(),
      base.collection('auditLogs').orderBy('createdAt', descending: true).limit(20).get(),
    ]);

    final now = DateTime.now();
    final todayKey = AttendanceRepository.dateKeyFor(now);
    final employees = results[0].docs;
    final attendance = results[1].docs;
    final leaves = results[2].docs;
    final projects = results[3].docs;
    final expenses = results[4].docs;
    final payroll = results[5].docs;
    final auditRecords = results[6].docs;

    final activeEmployees =
        employees.where((doc) => doc.data()['active'] == true).length;
    final todayAttendance = attendance
        .where((doc) => doc.data()['dateKey'] == todayKey)
        .length;
    final pendingLeaves =
        leaves.where((doc) => doc.data()['status'] == 'pending').length;
    final approvedLeaves =
        leaves.where((doc) => doc.data()['status'] == 'approved').length;
    final activeProjects =
        projects.where((doc) => doc.data()['status'] == 'active').length;
    final currentPayroll = payroll.where((record) {
      final data = record.data();
      return data['period'] ==
          now.year.toString().padLeft(4, '0') + '-' +
              now.month.toString().padLeft(2, '0');
    }).toList();
    final payrollNetCents = currentPayroll.fold<int>(
      0,
      (sum, record) =>
          sum + ((record.data()['netCents'] as num?)?.toInt() ?? 0),
    );
    final payrollPaid = currentPayroll
        .where((record) => record.data()['status'] == 'paid')
        .length;
    final payrollPending = currentPayroll.length - payrollPaid;
    final payrollRows = currentPayroll.map((record) {
      final data = record.data();
      return _PayrollReportRow(
        employeeName: data['employeeName'] as String? ?? 'موظف',
        basePayCents: (data['basePayCents'] as num?)?.toInt() ?? 0,
        bonusCents: (data['bonusCents'] as num?)?.toInt() ?? 0,
        deductionCents: (data['deductionCents'] as num?)?.toInt() ?? 0,
        netCents: (data['netCents'] as num?)?.toInt() ?? 0,
        paid: data['status'] == 'paid',
      );
    }).toList()
      ..sort((a, b) => a.employeeName.compareTo(b.employeeName));
    final recentActivity = auditRecords.map((record) {
      final data = record.data();
      final action = data['action'] as String? ?? '';
      final label = switch (action) {
        'employee.invite.created' => 'إنشاء دعوة موظف',
        'employee.invite.accepted' => 'قبول دعوة موظف',
        'employee.invite.revoked' => 'إلغاء دعوة موظف',
        'payroll.created' => 'إنشاء سجل راتب',
        'payroll.marked_paid' => 'توثيق صرف راتب',
        'leave.created' => 'تقديم طلب إجازة',
        'leave.approved' => 'اعتماد إجازة',
        'leave.rejected' => 'رفض طلب إجازة',
        'attendance.checked_in' => 'تسجيل حضور',
        'attendance.checked_out' => 'تسجيل انصراف',
        'expense.created' => 'تسجيل مصروف',
        'employee.document.uploaded' => 'رفع مرفق موظف',
        _ => 'نشاط إداري موثق',
      };
      final rawDate = data['createdAt'];
      final details = data['details'];
      final detailParts = <String>[];
      if (data['period'] is String) {
        detailParts.add('الفترة: ${data['period']}');
      }
      if (details is Map) {
        if (details['category'] is String &&
            (details['category'] as String).isNotEmpty) {
          detailParts.add('التصنيف: ${details['category']}');
        }
        if (details['amount'] is num) {
          detailParts.add(
            'القيمة: ${(details['amount'] as num).toStringAsFixed(2)} ₪',
          );
        }
        if (details['dateKey'] is String) {
          detailParts.add('التاريخ: ${details['dateKey']}');
        }
        if (details['employeeName'] is String &&
            (details['employeeName'] as String).isNotEmpty) {
          detailParts.add('الموظف: ${details['employeeName']}');
        }
        if (details['fileName'] is String &&
            (details['fileName'] as String).isNotEmpty) {
          detailParts.add('الملف: ${details['fileName']}');
        }
      }
      final detail = detailParts.isEmpty
          ? 'تم تسجيل العملية في سجل المؤسسة'
          : detailParts.join(' • ');
      return _AuditActivity(
        label: label,
        detail: detail,
        date: rawDate is Timestamp ? rawDate.toDate() : null,
      );
    }).toList();

    double totalExpenses = 0;
    double monthlyExpenses = 0;
    final monthlyTrendTotals = <DateTime, double>{};
    for (var offset = 5; offset >= 0; offset--) {
      final month = DateTime(now.year, now.month - offset, 1);
      monthlyTrendTotals[month] = 0;
    }
    final byCategory = <String, double>{};
    for (final expense in expenses) {
      final data = expense.data();
      final amount = (data['amount'] as num?)?.toDouble() ?? 0;
      final category = data['category'] as String? ?? 'أخرى';
      totalExpenses += amount;
      byCategory[category] = (byCategory[category] ?? 0) + amount;

      final date = data['expenseDate'];
      if (date is Timestamp) {
        final value = date.toDate();
        if (value.year == now.year && value.month == now.month) {
          monthlyExpenses += amount;
        }
        final monthKey = DateTime(value.year, value.month, 1);
        if (monthlyTrendTotals.containsKey(monthKey)) {
          monthlyTrendTotals[monthKey] =
              (monthlyTrendTotals[monthKey] ?? 0) + amount;
        }
      }
    }

    final categories = byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final monthlyExpenseTrend = monthlyTrendTotals.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final expenseRows = expenses.map((expense) {
      final data = expense.data();
      final rawDate = data['expenseDate'];
      return _ExpenseReportRow(
        title: data['title'] as String? ?? 'مصروف',
        category: data['category'] as String? ?? 'أخرى',
        amount: (data['amount'] as num?)?.toDouble() ?? 0,
        date: rawDate is Timestamp ? rawDate.toDate() : null,
        note: data['note'] as String? ?? '',
      );
    }).toList()
      ..sort((a, b) => (b.date ?? DateTime(1970))
          .compareTo(a.date ?? DateTime(1970)));

    return _ReportData(
      employees: employees.length,
      activeEmployees: activeEmployees,
      todayAttendance: todayAttendance,
      pendingLeaves: pendingLeaves,
      approvedLeaves: approvedLeaves,
      activeProjects: activeProjects,
      totalExpenses: totalExpenses,
      monthlyExpenses: monthlyExpenses,
      categoryTotals: categories,
      expenseRecords: expenses.length,
      expenseRows: expenseRows,
      monthlyExpenseTrend: monthlyExpenseTrend,
      payrollRecords: currentPayroll.length,
      payrollNet: payrollNetCents / 100,
      payrollPaid: payrollPaid,
      payrollPending: payrollPending,
      payrollRows: payrollRows,
      recentActivity: recentActivity,
    );
  }

  void _refresh() {
    setState(() => _reportFuture = _loadReport());
  }

  Future<void> _copyReport(_ReportData data) async {
    final monthLabelForExport = DateTime.now().month.toString().padLeft(2, '0') +
        '/' +
        DateTime.now().year.toString();
    final rows = <List<String>>[
      ['نوع السجل', 'البند', 'التصنيف', 'القيمة (₪)', 'التاريخ', 'ملاحظات'],
      ['ملخص', 'إجمالي الموظفين', '', data.employees.toString(), '', ''],
      ['ملخص', 'الموظفون النشطون', '', data.activeEmployees.toString(), '', ''],
      ['ملخص', 'حضور اليوم', '', data.todayAttendance.toString(), '', ''],
      ['ملخص', 'الإجازات المعلقة', '', data.pendingLeaves.toString(), '', ''],
      ['ملخص', 'الإجازات المعتمدة', '', data.approvedLeaves.toString(), '', ''],
      ['ملخص', 'المشاريع النشطة', '', data.activeProjects.toString(), '', ''],
      ['ملخص', 'إجمالي المصروفات', '', data.totalExpenses.toStringAsFixed(2), '', ''],
      ['ملخص', 'مصروفات الشهر', '', data.monthlyExpenses.toStringAsFixed(2), '', ''],
      ['رواتب', 'صافي رواتب الشهر', '', data.payrollNet.toStringAsFixed(2), '', ''],
      ['رواتب', 'سجلات معلّقة', '', data.payrollPending.toString(), '', ''],
      ['رواتب', 'سجلات مدفوعة', '', data.payrollPaid.toString(), '', ''],
      ['رواتب', 'إجمالي السجلات', '', data.payrollRecords.toString(), '', ''],
    ];
    for (final payroll in data.payrollRows) {
      final details = 'أساسي: ' + (payroll.basePayCents / 100).toStringAsFixed(2) +
          '؛ مكافآت: ' + (payroll.bonusCents / 100).toStringAsFixed(2) +
          '؛ خصومات: ' + (payroll.deductionCents / 100).toStringAsFixed(2);
      rows.add([
        'سجل راتب',
        payroll.employeeName,
        payroll.paid ? 'مدفوع' : 'معلّق',
        (payroll.netCents / 100).toStringAsFixed(2),
        monthLabelForExport,
        details,
      ]);
    }
    for (final activity in data.recentActivity) {
      final date = activity.date;
      final dateLabel = date == null
          ? ''
          : date.day.toString().padLeft(2, '0') + '/' +
              date.month.toString().padLeft(2, '0') + '/' +
              date.year.toString();
      rows.add([
        'نشاط موثق',
        activity.label,
        '',
        '',
        dateLabel,
        activity.detail,
      ]);
    }
    for (final entry in data.monthlyExpenseTrend) {
      rows.add([
        'اتجاه شهري',
        entry.key.month.toString().padLeft(2, '0') + '/' + entry.key.year.toString(),
        '',
        entry.value.toStringAsFixed(2),
        '',
        '',
      ]);
    }
    for (final expense in data.expenseRows) {
      final date = expense.date;
      final dateLabel = date == null
          ? ''
          : date.year.toString().padLeft(4, '0') + '-' +
              date.month.toString().padLeft(2, '0') + '-' +
              date.day.toString().padLeft(2, '0');
      rows.add([
        'مصروف',
        expense.title,
        expense.category,
        expense.amount.toStringAsFixed(2),
        dateLabel,
        expense.note,
      ]);
    }

    String cell(String value) {
      final formulaLike = RegExp(r'^\s*[=+@-]').hasMatch(value);
      final safeValue = formulaLike ? "'" + value : value;
      return '"' + safeValue.replaceAll('"', '""') + '"';
    }
    final csv = '\uFEFF' +
        rows.map((row) => row.map(cell).join(',')).join('\r\n');
    try {
      await Clipboard.setData(ClipboardData(text: csv));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم نسخ التقرير بصيغة CSV.')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر نسخ التقرير.')),
      );
    }
  }

  String _money(double value) => value.toStringAsFixed(2) + ' ₪';

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final monthLabel = now.month.toString().padLeft(2, '0') +
        '/' +
        now.year.toString();

    return Scaffold(
      body: FutureBuilder<_ReportData>(
        future: _reportFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return _ReportMessage(
              title: 'تعذر إعداد التقرير',
              description:
                  'تحقق من صلاحيات Firestore والاتصال، ثم حدّث التقرير.',
              action: FilledButton.icon(
                onPressed: _refresh,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('تحديث التقرير'),
              ),
            );
          }

          final data = snapshot.data!;
          final maxCategory = data.categoryTotals.isEmpty
              ? 1.0
              : data.categoryTotals.first.value;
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
              final columns =
                  contentWidth >= 1000 ? 4 : contentWidth >= 560 ? 2 : 1;
              final gap = 12.0;
              final metricWidth =
                  (contentWidth - (gap * (columns - 1))) / columns;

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
                                    'تقارير المؤسسة',
                                    style: TextStyle(
                                      color: AppTheme.ink,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  SizedBox(height: 5),
                                  Text(
                                    'ملخص تشغيلي ومالي من البيانات المسجلة',
                                    style: TextStyle(
                                      color: AppTheme.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (narrow)
                              IconButton(
                                tooltip: 'نسخ التقرير CSV',
                                onPressed: () => _copyReport(data),
                                style: IconButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: AppTheme.ink,
                                ),
                                icon: const Icon(Icons.content_copy_rounded),
                              )
                            else
                              OutlinedButton.icon(
                                onPressed: () => _copyReport(data),
                                icon: const Icon(Icons.content_copy_rounded, size: 17),
                                label: const Text('نسخ CSV'),
                              ),
                            IconButton(
                              tooltip: 'تحديث التقرير',
                              onPressed: _refresh,
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: AppTheme.ink,
                              ),
                              icon: const Icon(Icons.refresh_rounded),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'آخر تحديث عند فتح التقرير • $monthLabel',
                          style: const TextStyle(
                            color: AppTheme.muted,
                            fontSize: 10,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: [
                            _ReportMetric(
                              width: metricWidth,
                              title: 'إجمالي الموظفين',
                              value: data.employees.toString(),
                              note: data.activeEmployees.toString() + ' نشط',
                              icon: Icons.groups_outlined,
                              tint: AppTheme.softBlue,
                            ),
                            _ReportMetric(
                              width: metricWidth,
                              title: 'حضور اليوم',
                              value: data.todayAttendance.toString(),
                              note: 'سجل حضور',
                              icon: Icons.fact_check_outlined,
                              tint: AppTheme.softGreen,
                            ),
                            _ReportMetric(
                              width: metricWidth,
                              title: 'إجازات معلّقة',
                              value: data.pendingLeaves.toString(),
                              note: data.approvedLeaves.toString() + ' معتمدة',
                              icon: Icons.event_note_outlined,
                              tint: AppTheme.softAmber,
                            ),
                            _ReportMetric(
                              width: metricWidth,
                              title: 'المشاريع النشطة',
                              value: data.activeProjects.toString(),
                              note: 'موقع عمل نشط',
                              icon: Icons.apartment_outlined,
                              tint: AppTheme.softBlue,
                            ),
                          ],
                        ),
                        const SizedBox(height: 22),
                        _ExpenseReportPanel(
                          total: _money(data.totalExpenses),
                          monthly: _money(data.monthlyExpenses),
                          records: data.expenseRecords,
                          categories: data.categoryTotals,
                          maxCategory: maxCategory,
                        ),
                        const SizedBox(height: 16),
                        _PayrollReportPanel(
                          net: _money(data.payrollNet),
                          records: data.payrollRecords,
                          paid: data.payrollPaid,
                          pending: data.payrollPending,
                        ),
                        const SizedBox(height: 16),
                        _RecentActivityPanel(activities: data.recentActivity),
                        const SizedBox(height: 16),
                        _MonthlyExpenseTrend(entries: data.monthlyExpenseTrend),
                        const SizedBox(height: 18),
                        const Text(
                          'ملاحظة',
                          style: TextStyle(
                            color: AppTheme.ink,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 5),
                        const Text(
                          'الأرقام محسوبة من السجلات الحالية في Firestore. '
                          'التقرير لا يضيف أو يغيّر أي بيانات مالية.',
                          style: TextStyle(
                            color: AppTheme.muted,
                            fontSize: 11,
                            height: 1.5,
                          ),
                        ),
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

class _ReportData {
  const _ReportData({
    required this.employees,
    required this.activeEmployees,
    required this.todayAttendance,
    required this.pendingLeaves,
    required this.approvedLeaves,
    required this.activeProjects,
    required this.totalExpenses,
    required this.monthlyExpenses,
    required this.categoryTotals,
    required this.expenseRecords,
    required this.expenseRows,
    required this.monthlyExpenseTrend,
    required this.payrollRecords,
    required this.payrollNet,
    required this.payrollPaid,
    required this.payrollPending,
    required this.payrollRows,
    required this.recentActivity,
  });

  final int employees;
  final int activeEmployees;
  final int todayAttendance;
  final int pendingLeaves;
  final int approvedLeaves;
  final int activeProjects;
  final double totalExpenses;
  final double monthlyExpenses;
  final List<MapEntry<String, double>> categoryTotals;
  final int expenseRecords;
  final List<_ExpenseReportRow> expenseRows;
  final List<MapEntry<DateTime, double>> monthlyExpenseTrend;
  final int payrollRecords;
  final double payrollNet;
  final int payrollPaid;
  final int payrollPending;
  final List<_PayrollReportRow> payrollRows;
  final List<_AuditActivity> recentActivity;
}

class _PayrollReportRow {
  const _PayrollReportRow({
    required this.employeeName,
    required this.basePayCents,
    required this.bonusCents,
    required this.deductionCents,
    required this.netCents,
    required this.paid,
  });

  final String employeeName;
  final int basePayCents;
  final int bonusCents;
  final int deductionCents;
  final int netCents;
  final bool paid;
}

class _AuditActivity {
  const _AuditActivity({
    required this.label,
    required this.detail,
    required this.date,
  });

  final String label;
  final String detail;
  final DateTime? date;
}

class _ExpenseReportRow {
  const _ExpenseReportRow({
    required this.title,
    required this.category,
    required this.amount,
    required this.date,
    required this.note,
  });

  final String title;
  final String category;
  final double amount;
  final DateTime? date;
  final String note;
}

class _ReportMetric extends StatelessWidget {
  const _ReportMetric({
    required this.width,
    required this.title,
    required this.value,
    required this.note,
    required this.icon,
    required this.tint,
  });

  final double width;
  final String title;
  final String value;
  final String note;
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
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.ink,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    note,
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

class _ExpenseReportPanel extends StatelessWidget {
  const _ExpenseReportPanel({
    required this.total,
    required this.monthly,
    required this.records,
    required this.categories,
    required this.maxCategory,
  });

  final String total;
  final String monthly;
  final int records;
  final List<MapEntry<String, double>> categories;
  final double maxCategory;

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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'ملخص المصروفات',
            style: TextStyle(
              color: AppTheme.ink,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 15),
          Wrap(
            spacing: 24,
            runSpacing: 12,
            children: [
              _ExpenseReportValue(
                label: 'الإجمالي المسجل',
                value: total,
              ),
              _ExpenseReportValue(
                label: 'هذا الشهر',
                value: monthly,
              ),
              _ExpenseReportValue(
                label: 'عدد السجلات',
                value: records.toString(),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Divider(color: AppTheme.line),
          const SizedBox(height: 14),
          const Text(
            'التوزيع حسب التصنيف',
            style: TextStyle(
              color: AppTheme.ink,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          if (categories.isEmpty)
            const Text(
              'لا توجد مصروفات لتصنيفها بعد.',
              style: TextStyle(color: AppTheme.muted, fontSize: 11),
            )
          else
            ...categories.map(
              (entry) => _CategoryExpenseBar(
                name: entry.key,
                amount: entry.value,
                fraction: maxCategory <= 0 ? 0 : entry.value / maxCategory,
              ),
            ),
        ],
      ),
    );
  }
}

class _PayrollReportPanel extends StatelessWidget {
  const _PayrollReportPanel({
    required this.net,
    required this.records,
    required this.paid,
    required this.pending,
  });

  final String net;
  final int records;
  final int paid;
  final int pending;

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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'ملخص الرواتب لهذا الشهر',
            style: TextStyle(
              color: AppTheme.ink,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 22,
            runSpacing: 12,
            children: [
              _ExpenseReportValue(label: 'صافي الرواتب', value: net),
              _ExpenseReportValue(
                label: 'السجلات المعلّقة',
                value: pending.toString(),
              ),
              _ExpenseReportValue(
                label: 'السجلات المدفوعة',
                value: paid.toString(),
              ),
              _ExpenseReportValue(
                label: 'إجمالي السجلات',
                value: records.toString(),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'حالة «مدفوع» تعني توثيقها في النظام، ولا تؤكد تحويل المبلغ خارج التطبيق.',
            style: TextStyle(
              color: AppTheme.muted,
              fontSize: 10,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentActivityPanel extends StatelessWidget {
  const _RecentActivityPanel({required this.activities});

  final List<_AuditActivity> activities;

  String _dateLabel(DateTime? date, BuildContext context) {
    if (date == null) return 'وقت العملية غير متاح';
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final year = date.year.toString();
    final time = TimeOfDay.fromDateTime(date).format(context);
    return '$day/$month/$year • $time';
  }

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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'آخر العمليات الموثقة',
            style: TextStyle(
              color: AppTheme.ink,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'عمليات الدعوات والرواتب التي سجلها الخادم',
            style: TextStyle(color: AppTheme.muted, fontSize: 10),
          ),
          const SizedBox(height: 12),
          if (activities.isEmpty)
            const Text(
              'لا توجد عمليات موثقة حتى الآن.',
              style: TextStyle(color: AppTheme.muted, fontSize: 11),
            )
          else
            ...activities.map(
              (activity) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.verified_user_outlined,
                      color: AppTheme.primary,
                      size: 17,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            activity.label,
                            style: const TextStyle(
                              color: AppTheme.ink,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            activity.detail,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.muted,
                              fontSize: 10,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _dateLabel(activity.date, context),
                            style: const TextStyle(
                              color: AppTheme.muted,
                              fontSize: 9,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MonthlyExpenseTrend extends StatelessWidget {
  const _MonthlyExpenseTrend({required this.entries});

  final List<MapEntry<DateTime, double>> entries;

  @override
  Widget build(BuildContext context) {
    final maxValue = entries.fold<double>(
      0,
      (current, entry) => entry.value > current ? entry.value : current,
    );
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppTheme.line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'حركة المصروفات — آخر 6 أشهر',
            style: TextStyle(
              color: AppTheme.ink,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'مقارنة شهرية للقيم المسجلة بالشيكل',
            style: TextStyle(color: AppTheme.muted, fontSize: 10),
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: entries.map((entry) {
              final fraction = maxValue <= 0
                  ? 0.0
                  : (entry.value / maxValue).clamp(0.0, 1.0).toDouble();
              final month = entry.key.month.toString().padLeft(2, '0');
              final year = (entry.key.year % 100).toString().padLeft(2, '0');
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Column(
                    children: [
                      Text(
                        entry.value.toStringAsFixed(0),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 7),
                      SizedBox(
                        height: 76,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: FractionallySizedBox(
                            heightFactor: fraction,
                            child: Container(
                              width: 18,
                              decoration: BoxDecoration(
                                color: AppTheme.primary,
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        '$month/$year',
                        style: const TextStyle(
                          color: AppTheme.ink,
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          if (maxValue <= 0) ...[
            const SizedBox(height: 8),
            const Text(
              'لا توجد مصروفات مسجلة خلال هذه الفترة.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.muted, fontSize: 10),
            ),
          ],
        ],
      ),
    );
  }
}

class _ExpenseReportValue extends StatelessWidget {
  const _ExpenseReportValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: AppTheme.muted, fontSize: 10),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: AppTheme.ink,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

class _CategoryExpenseBar extends StatelessWidget {
  const _CategoryExpenseBar({
    required this.name,
    required this.amount,
    required this.fraction,
  });

  final String name;
  final double amount;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 11,
                  ),
                ),
              ),
              Text(
                amount.toStringAsFixed(2) + ' ₪',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppTheme.ink,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: fraction.clamp(0.0, 1.0).toDouble(),
              minHeight: 7,
              backgroundColor: AppTheme.canvas,
              color: AppTheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ReportMessage extends StatelessWidget {
  const _ReportMessage({
    required this.title,
    required this.description,
    required this.action,
  });

  final String title;
  final String description;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.assessment_outlined,
              color: AppTheme.muted,
              size: 44,
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                color: AppTheme.ink,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              description,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppTheme.muted,
                fontSize: 12,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 14),
            action,
          ],
        ),
      ),
    );
  }
}
