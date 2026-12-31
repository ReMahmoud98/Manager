import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'project_repository.dart';

class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({super.key, required this.orgId, required this.role});

  final String orgId;
  final String role;

  @override
  State<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends State<ProjectsScreen> {
  final _searchController = TextEditingController();
  String _statusFilter = 'all';
  bool _busy = false;

  bool get _canManage =>
      ['owner', 'admin', 'manager'].contains(widget.role);
  bool get _canDelete => ['owner', 'admin'].contains(widget.role);

  ProjectRepository get _repository =>
      ProjectRepository(FirebaseFirestore.instance);

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _addProject() async {
    final draft = await showDialog<_ProjectDraft>(
      context: context,
      builder: (_) => const _ProjectDialog(),
    );
    if (draft == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await _repository.createProject(
        orgId: widget.orgId,
        name: draft.name,
        location: draft.location,
        description: draft.description,
      );
      _message('تمت إضافة المشروع.');
    } on FirebaseException catch (error) {
      _message(error.code == 'permission-denied'
          ? 'ليست لديك صلاحية إضافة المشاريع.'
          : 'تعذر حفظ المشروع. تحقق من الاتصال وحاول مجدداً.');
    } catch (_) {
      _message('حدث خطأ أثناء حفظ المشروع.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editProject(
    String projectId,
    Map<String, dynamic> data,
  ) async {
    final draft = await showDialog<_ProjectDraft>(
      context: context,
      builder: (_) => _ProjectDialog(
        initial: _ProjectDraft(
          name: data['name'] as String? ?? '',
          location: data['location'] as String? ?? '',
          description: data['description'] as String? ?? '',
        ),
      ),
    );
    if (draft == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await _repository.updateProject(
        orgId: widget.orgId,
        projectId: projectId,
        name: draft.name,
        location: draft.location,
        description: draft.description,
      );
      _message('تم تحديث بيانات المشروع.');
    } on FirebaseException catch (error) {
      _message(error.code == 'permission-denied'
          ? 'ليست لديك صلاحية تعديل المشروع.'
          : 'تعذر تحديث المشروع.');
    } catch (_) {
      _message('حدث خطأ أثناء تحديث المشروع.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setStatus(String projectId, String status) async {
    setState(() => _busy = true);
    try {
      await _repository.setProjectStatus(
        orgId: widget.orgId,
        projectId: projectId,
        status: status,
      );
      _message('تم تحديث حالة المشروع.');
    } on FirebaseException catch (error) {
      _message(error.code == 'permission-denied'
          ? 'ليست لديك صلاحية تغيير حالة المشروع.'
          : 'تعذر تحديث حالة المشروع.');
    } catch (_) {
      _message('حدث خطأ أثناء تحديث الحالة.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteProject(String projectId, String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف المشروع'),
        content: Text(
          'هل تريد حذف مشروع ' + name + '؟ لا يمكن التراجع عن هذا الإجراء.',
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
      await _repository.deleteProject(
        orgId: widget.orgId,
        projectId: projectId,
      );
      _message('تم حذف المشروع.');
    } on FirebaseException catch (error) {
      _message(error.code == 'permission-denied'
          ? 'الحذف متاح للمالك ومسؤول المؤسسة فقط.'
          : 'تعذر حذف المشروع.');
    } catch (_) {
      _message('حدث خطأ أثناء حذف المشروع.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _normalizeSearchText(String value) {
    const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
    const persianDigits = '۰۱۲۳۴۵۶۷۸۹';

    return value
        .toLowerCase()
        .replaceAllMapped(RegExp(r'[٠-٩۰-۹]'), (match) {
          final digit = match.group(0)!;
          final arabicIndex = arabicDigits.indexOf(digit);
          final index = arabicIndex >= 0
              ? arabicIndex
              : persianDigits.indexOf(digit);
          return index.toString();
        })
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
        .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  bool _matches(Map<String, dynamic> data) {
    final status = data['status'] as String? ?? 'active';
    if (_statusFilter != 'all' && status != _statusFilter) return false;
    final query = _normalizeSearchText(_searchController.text);
    if (query.isEmpty) return true;
    final text = [
      data['name'],
      data['location'],
      data['description'],
    ].whereType<String>().join(' ');
    final normalizedHaystack = _normalizeSearchText(text);
    return normalizedHaystack.contains(query);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _repository.watchProjects(widget.orgId),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _ProjectsEmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'تعذر تحميل المشاريع',
              description:
                  'تحقق من الاتصال وصلاحيات Firestore ثم حاول مرة أخرى.',
              action: TextButton.icon(
                onPressed: () => setState(() {}),
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('إعادة المحاولة'),
              ),
            );
          }

          final allProjects = snapshot.data?.docs ?? [];
          final projects = allProjects
              .where((project) => _matches(project.data()))
              .toList()
            ..sort((a, b) {
              final aName = a.data()['name'] as String? ?? '';
              final bName = b.data()['name'] as String? ?? '';
              return aName.toLowerCase().compareTo(bName.toLowerCase());
            });
          final activeCount = allProjects
              .where((project) => project.data()['status'] == 'active')
              .length;
          final pausedCount = allProjects
              .where((project) => project.data()['status'] == 'paused')
              .length;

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
                                    'المشاريع ومواقع العمل',
                                    style: TextStyle(
                                      color: AppTheme.ink,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  SizedBox(height: 5),
                                  Text(
                                    'تنظيم المشاريع ومتابعة مواقع التنفيذ',
                                    style: TextStyle(
                                      color: AppTheme.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_canManage)
                              FilledButton.icon(
                                onPressed: _busy ? null : _addProject,
                                icon: const Icon(Icons.add_rounded, size: 18),
                                label: Text(narrow ? 'إضافة' : 'مشروع جديد'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            _ProjectSummaryCard(
                              width: contentWidth < 520
                                  ? contentWidth
                                  : (contentWidth - 24) / 3,
                              title: 'إجمالي المشاريع',
                              value: allProjects.length.toString(),
                              tint: AppTheme.softBlue,
                              icon: Icons.apartment_outlined,
                            ),
                            _ProjectSummaryCard(
                              width: contentWidth < 520
                                  ? contentWidth
                                  : (contentWidth - 24) / 3,
                              title: 'مشاريع نشطة',
                              value: activeCount.toString(),
                              tint: AppTheme.softGreen,
                              icon: Icons.play_circle_outline_rounded,
                            ),
                            _ProjectSummaryCard(
                              width: contentWidth < 520
                                  ? contentWidth
                                  : (contentWidth - 24) / 3,
                              title: 'متوقفة مؤقتاً',
                              value: pausedCount.toString(),
                              tint: AppTheme.softAmber,
                              icon: Icons.pause_circle_outline_rounded,
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        LayoutBuilder(
                          builder: (context, searchConstraints) {
                            if (searchConstraints.maxWidth < 520) {
                              return Column(
                                children: [
                                  _searchField(),
                                  const SizedBox(height: 10),
                                  _statusField(),
                                ],
                              );
                            }
                            return Row(
                              children: [
                                Expanded(child: _searchField()),
                                const SizedBox(width: 12),
                                SizedBox(width: 160, child: _statusField()),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        if (projects.isEmpty)
                          _ProjectsEmptyState(
                            icon: allProjects.isEmpty
                                ? Icons.apartment_outlined
                                : Icons.search_off_rounded,
                            title: allProjects.isEmpty
                                ? 'لا توجد مشاريع مسجلة'
                                : 'لا توجد نتائج مطابقة',
                            description: allProjects.isEmpty
                                ? 'أضف أول مشروع لتنظيم مواقع العمل.'
                                : 'غيّر البحث أو عامل التصفية لعرض نتائج أخرى.',
                          )
                        else
                          ...projects.map((project) {
                            final data = project.data();
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _ProjectCard(
                                name: data['name'] as String? ?? 'مشروع',
                                location:
                                    data['location'] as String? ?? '',
                                description:
                                    data['description'] as String? ?? '',
                                status:
                                    data['status'] as String? ?? 'active',
                                canManage: _canManage,
                                canDelete: _canDelete,
                                busy: _busy,
                                onEdit: () =>
                                    _editProject(project.id, data),
                                onStatus: (status) =>
                                    _setStatus(project.id, status),
                                onDelete: () => _deleteProject(
                                  project.id,
                                  data['name'] as String? ?? 'المشروع',
                                ),
                              ),
                            );
                          }),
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

  Widget _searchField() => TextField(
        controller: _searchController,
        textInputAction: TextInputAction.search,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          hintText: 'ابحث باسم المشروع أو الموقع',
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: _searchController.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'مسح البحث',
                  onPressed: () => setState(_searchController.clear),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
          isDense: true,
        ),
      );

  Widget _statusField() => DropdownButtonFormField<String>(
        value: _statusFilter,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'الحالة', isDense: true),
        items: const [
          DropdownMenuItem(value: 'all', child: Text('كل الحالات')),
          DropdownMenuItem(value: 'active', child: Text('نشط')),
          DropdownMenuItem(value: 'paused', child: Text('متوقف')),
          DropdownMenuItem(value: 'completed', child: Text('مكتمل')),
        ],
        onChanged: (value) =>
            setState(() => _statusFilter = value ?? 'all'),
      );
}

class _ProjectSummaryCard extends StatelessWidget {
  const _ProjectSummaryCard({
    required this.width,
    required this.title,
    required this.value,
    required this.tint,
    required this.icon,
  });

  final double width;
  final String title;
  final String value;
  final Color tint;
  final IconData icon;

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
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    title,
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

class _ProjectCard extends StatelessWidget {
  const _ProjectCard({
    required this.name,
    required this.location,
    required this.description,
    required this.status,
    required this.canManage,
    required this.canDelete,
    required this.busy,
    required this.onEdit,
    required this.onStatus,
    required this.onDelete,
  });

  final String name;
  final String location;
  final String description;
  final String status;
  final bool canManage;
  final bool canDelete;
  final bool busy;
  final VoidCallback onEdit;
  final ValueChanged<String> onStatus;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final isActive = status == 'active';
    final isCompleted = status == 'completed';
    final label = isActive
        ? 'نشط'
        : isCompleted
            ? 'مكتمل'
            : 'متوقف';
    final tint = isActive
        ? AppTheme.softGreen
        : isCompleted
            ? AppTheme.softBlue
            : AppTheme.softAmber;
    final statusColor = isActive
        ? const Color(0xFF58745F)
        : isCompleted
            ? AppTheme.primary
            : const Color(0xFF867552);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppTheme.softBlue,
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(
                Icons.apartment_outlined,
                color: AppTheme.primary,
              ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (location.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      location,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                  if (description.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(
                      description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 11,
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: tint,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Text(
                label,
                style: TextStyle(
                  color: statusColor,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (canManage)
              PopupMenuButton<String>(
                enabled: !busy,
                tooltip: 'إجراءات المشروع',
                onSelected: (action) {
                  switch (action) {
                    case 'edit':
                      onEdit();
                      break;
                    case 'pause':
                      onStatus('paused');
                      break;
                    case 'activate':
                      onStatus('active');
                      break;
                    case 'complete':
                      onStatus('completed');
                      break;
                    case 'delete':
                      onDelete();
                      break;
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'edit',
                    child: Text('تعديل البيانات'),
                  ),
                  if (status != 'active')
                    const PopupMenuItem(
                      value: 'activate',
                      child: Text('تفعيل المشروع'),
                    ),
                  if (status == 'active')
                    const PopupMenuItem(
                      value: 'pause',
                      child: Text('إيقاف مؤقت'),
                    ),
                  if (!isCompleted)
                    const PopupMenuItem(
                      value: 'complete',
                      child: Text('إنهاء المشروع'),
                    ),
                  if (canDelete)
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text('حذف المشروع'),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _ProjectsEmptyState extends StatelessWidget {
  const _ProjectsEmptyState({
    required this.icon,
    required this.title,
    required this.description,
    this.action,
  });

  final IconData icon;
  final String title;
  final String description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 38),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppTheme.line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Icon(icon, size: 42, color: AppTheme.muted),
          const SizedBox(height: 14),
          Text(
            title,
            style: const TextStyle(
              color: AppTheme.ink,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            description,
            style: const TextStyle(
              color: AppTheme.muted,
              fontSize: 12,
              height: 1.5,
            ),
            textAlign: TextAlign.center,
          ),
          if (action != null) ...[
            const SizedBox(height: 14),
            action!,
          ],
        ],
      ),
    );
  }
}

class _ProjectDraft {
  const _ProjectDraft({
    required this.name,
    required this.location,
    required this.description,
  });

  final String name;
  final String location;
  final String description;
}

class _ProjectDialog extends StatefulWidget {
  const _ProjectDialog({this.initial});

  final _ProjectDraft? initial;

  @override
  State<_ProjectDialog> createState() => _ProjectDialogState();
}

class _ProjectDialogState extends State<_ProjectDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _location;
  late final TextEditingController _description;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initial?.name ?? '');
    _location = TextEditingController(text: widget.initial?.location ?? '');
    _description =
        TextEditingController(text: widget.initial?.description ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
    _description.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(
      _ProjectDraft(
        name: _name.text.trim(),
        location: _location.text.trim(),
        description: _description.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxContentHeight = (screenSize.height - keyboardInset - 184)
        .clamp(120.0, 560.0)
        .toDouble();
    final editing = widget.initial != null;
    return AlertDialog(
      title: Text(editing ? 'تعديل المشروع' : 'مشروع جديد'),
      content: SizedBox(
        width: (screenSize.width * 0.88)
            .clamp(0.0, 440.0)
            .toDouble(),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxContentHeight),
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'اسم المشروع',
                    prefixIcon: Icon(Icons.apartment_outlined),
                  ),
                  validator: (value) =>
                      value == null || value.trim().length < 2
                          ? 'أدخل اسم المشروع.'
                          : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _location,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'الموقع',
                    prefixIcon: Icon(Icons.location_on_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _description,
                  textCapitalization: TextCapitalization.sentences,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'وصف مختصر',
                    alignLabelWithHint: true,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(editing ? 'حفظ التعديلات' : 'إضافة المشروع'),
        ),
      ],
    );
  }
}
