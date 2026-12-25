import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/seas_theme.dart';
import '../../academics/presentation/academic_structure_screen.dart';
import '../../subjects/presentation/subjects_screen.dart';
import '../../assignments/presentation/assignments_screen.dart';
import '../../attendance/presentation/attendance_screen.dart';
import '../../auth/data/auth_repository.dart';
import '../../fees/presentation/fees_screen.dart';
import '../../exams/presentation/exams_screen.dart';
import '../../omr/presentation/omr_screen.dart';
import '../../results/presentation/results_screen.dart';
import '../../question_bank/presentation/question_bank_screen.dart';
import '../../settings/presentation/settings_screen.dart';
import '../../students/presentation/students_screen.dart';
import '../../teachers/presentation/teachers_screen.dart';
import '../../users/presentation/user_management_screen.dart';
import '../domain/module_definition.dart';
import 'module_placeholder_page.dart';

class _InstitutionContext {
  const _InstitutionContext({
    required this.institutionId,
    required this.institutionName,
    required this.roles,
  });

  final String institutionId;
  final String institutionName;
  final Set<String> roles;
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late final Future<({List<_InstitutionContext> institutions, List<String> platformRoles})> _context;
  String? _selectedInstitutionId;
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    _context = _loadContext();
  }

  Future<({List<_InstitutionContext> institutions, List<String> platformRoles})> _loadContext() async {
    if (!AppConfig.cloudConfigured) {
      return (institutions: <_InstitutionContext>[], platformRoles: <String>[]);
    }
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) {
      return (institutions: <_InstitutionContext>[], platformRoles: <String>[]);
    }

    final membershipRows = await client
        .from('institution_memberships')
        .select('institution_id, role')
        .eq('user_id', user.id)
        .eq('status', 'active');

    final rolesByInstitution = <String, Set<String>>{};
    for (final row in membershipRows) {
      final id = row['institution_id'] as String;
      rolesByInstitution.putIfAbsent(id, () => <String>{}).add(row['role'] as String);
    }

    final institutions = <_InstitutionContext>[];
    for (final entry in rolesByInstitution.entries) {
      final institution = await client
          .from('institutions')
          .select('name')
          .eq('id', entry.key)
          .maybeSingle();
      institutions.add(
        _InstitutionContext(
          institutionId: entry.key,
          institutionName: institution?['name'] as String? ?? 'المؤسسة',
          roles: Set.unmodifiable(entry.value),
        ),
      );
    }

    final platformRows = await client
        .from('platform_memberships')
        .select('role')
        .eq('user_id', user.id)
        .eq('active', true);

    return (
      institutions: institutions,
      platformRoles: platformRows.map((row) => row['role'] as String).toList(),
    );
  }

  Future<void> _signOut() async {
    await AuthRepository().signOut();
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _context,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (snapshot.hasError) {
          return _AccessMessage(
            title: 'تعذر تحميل صلاحيات الحساب',
            description: 'تعذر التحقق من عضويتك. أعد المحاولة أو تواصل مع مسؤول النظام.',
            onSignOut: _signOut,
          );
        }
        final data = snapshot.data!;
        final institutions = data.institutions;
        final platformRoles = data.platformRoles;

        if (institutions.isEmpty && platformRoles.isEmpty) {
          return _AccessMessage(
            title: 'لا توجد عضوية فعّالة',
            description: 'حسابك غير مرتبط بمؤسسة أو دور منصة فعّال. اطلب من المسؤول ربط الحساب.',
            onSignOut: _signOut,
          );
        }

        final selected = institutions.where((item) => item.institutionId == _selectedInstitutionId);
        final activeInstitution = selected.isNotEmpty
            ? selected.first
            : institutions.isNotEmpty
                ? institutions.first
                : null;
        final roles = activeInstitution?.roles ?? platformRoles.toSet();
        final modules = activeInstitution == null
            ? ModuleCatalog.platformModules.where((item) => roles.any(item.allows)).toList()
            : ModuleCatalog.allModules.where((item) => roles.any(item.allows)).toList();

        if (modules.isEmpty) {
          return _AccessMessage(
            title: 'لا توجد وحدات متاحة',
            description: 'لم يتم ربط دور الحساب بوحدات في التطبيق. راجع مسؤول الصلاحيات.',
            onSignOut: _signOut,
          );
        }
        if (_selectedIndex >= modules.length) _selectedIndex = 0;
        final currentModule = modules[_selectedIndex];

        return LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 900;
            return Scaffold(
              appBar: AppBar(
                title: Text(currentModule.title),
                actions: [
                  if (activeInstitution != null && institutions.length > 1)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: activeInstitution.institutionId,
                          items: institutions
                              .map((item) => DropdownMenuItem(
                                    value: item.institutionId,
                                    child: Text(item.institutionName),
                                  ))
                              .toList(),
                          onChanged: (value) => setState(() {
                            _selectedInstitutionId = value;
                            _selectedIndex = 0;
                          }),
                        ),
                      ),
                    ),
                  IconButton(
                    tooltip: 'تسجيل الخروج',
                    onPressed: _signOut,
                    icon: const Icon(Icons.logout),
                  ),
                  const SizedBox(width: 8),
                ],
              ),
              drawer: isWide
                  ? null
                  : Drawer(
                      child: SafeArea(
                        child: _ModuleList(
                          modules: modules,
                          selectedIndex: _selectedIndex,
                          onSelected: (index) {
                            setState(() => _selectedIndex = index);
                            Navigator.pop(context);
                          },
                          institutionName: activeInstitution?.institutionName ?? 'إدارة المنصة',
                        ),
                      ),
                    ),
              body: Row(
                children: [
                  if (isWide)
                    Container(
                      width: 270,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        border: Border(left: BorderSide(color: SeasColors.border)),
                      ),
                      child: SafeArea(
                        child: _ModuleList(
                          modules: modules,
                          selectedIndex: _selectedIndex,
                          onSelected: (index) => setState(() => _selectedIndex = index),
                          institutionName: activeInstitution?.institutionName ?? 'إدارة المنصة',
                        ),
                      ),
                    ),
                  Expanded(
                    child: activeInstitution == null
                        ? ModulePlaceholderPage(module: currentModule)
                        : currentModule.id == 'dashboard'
                            ? _DashboardPage(
                                institutionName: activeInstitution.institutionName,
                                roles: activeInstitution.roles,
                              )
                            : currentModule.id == 'students'
                                ? StudentsScreen(institutionId: activeInstitution.institutionId)
                                : currentModule.id == 'subjects'
                                ? SubjectsScreen(institutionId: activeInstitution.institutionId, roles: activeInstitution.roles)
                                : currentModule.id == 'academics'
                                    ? AcademicStructureScreen(institutionId: activeInstitution.institutionId, roles: activeInstitution.roles)
                                    : currentModule.id == 'fees'
                                        ? FeesScreen(institutionId: activeInstitution.institutionId, roles: activeInstitution.roles)
                                        : currentModule.id == 'attendance'
                                            ? AttendanceScreen(institutionId: activeInstitution.institutionId, roles: activeInstitution.roles)
                                            : currentModule.id == 'users'
                                                ? UserManagementScreen(institutionId: activeInstitution.institutionId, roles: activeInstitution.roles)
                                                : currentModule.id == 'teachers'
                                                    ? TeachersScreen(institutionId: activeInstitution.institutionId, roles: activeInstitution.roles)
                                                    : currentModule.id == 'assignments'
                                                        ? AssignmentsScreen(institutionId: activeInstitution.institutionId, roles: activeInstitution.roles)
                                                        : currentModule.id == 'question-bank'
                                                            ? QuestionBankScreen(institutionId: activeInstitution.institutionId, roles: activeInstitution.roles)
                                                            : currentModule.id == 'exams'
                                                                ? ExamsScreen(institutionId: activeInstitution.institutionId, roles: activeInstitution.roles)
                                                                : currentModule.id == 'omr'
                                                                    ? OmrScreen(institutionId: activeInstitution.institutionId, roles: activeInstitution.roles)
                                                                    : currentModule.id == 'results'
                                                                        ? ResultsScreen(institutionId: activeInstitution.institutionId, roles: activeInstitution.roles)
                                                                        : currentModule.id == 'settings'
                                                                        ? InstitutionSettingsScreen(institutionId: activeInstitution.institutionId, roles: activeInstitution.roles)
                                                                        : ModulePlaceholderPage(module: currentModule),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _ModuleList extends StatelessWidget {
  const _ModuleList({
    required this.modules,
    required this.selectedIndex,
    required this.onSelected,
    this.institutionName,
  });

  final List<ModuleDefinition> modules;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final String? institutionName;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (institutionName != null)
          Padding(
            padding: const EdgeInsets.all(22),
            child: Row(
              children: [
                const CircleAvatar(
                  backgroundColor: SeasColors.navy,
                  child: Text('S', style: TextStyle(color: SeasColors.gold, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    institutionName!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800, color: SeasColors.navy),
                  ),
                ),
              ],
            ),
          ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: modules.length,
            itemBuilder: (context, index) {
              final module = modules[index];
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: ListTile(
                  selected: index == selectedIndex,
                  selectedTileColor: const Color(0xFFE9F5F5),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  leading: Icon(module.icon),
                  title: Text(module.title),
                  onTap: () => onSelected(index),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _DashboardPage extends StatelessWidget {
  const _DashboardPage({required this.institutionName, required this.roles});

  final String institutionName;
  final Set<String> roles;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1180),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'مرحباً بك في SEAS School',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      color: SeasColors.navy,
                      fontWeight: FontWeight.w900,
                    ),
              ),
              const SizedBox(height: 8),
              Text(institutionName, style: const TextStyle(color: SeasColors.muted, fontSize: 16)),
              const SizedBox(height: 24),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Row(
                    children: [
                      const Icon(Icons.verified_user_outlined, color: SeasColors.teal, size: 30),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('تم التحقق من عضوية المؤسسة'),
                            const SizedBox(height: 4),
                            Text(
                              'الأدوار: ${roles.join('، ')}',
                              style: const TextStyle(color: SeasColors.muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('لوحة المعلومات'),
                      SizedBox(height: 8),
                      Text(
                        'لن نعرض أرقاماً تجريبية أو بيانات وهمية. ستظهر مؤشرات الطلاب والمعلمين والحضور والرسوم والنتائج بعد ربط مستودعات كل وحدة.',
                        style: TextStyle(color: SeasColors.muted, height: 1.5),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccessMessage extends StatelessWidget {
  const _AccessMessage({
    required this.title,
    required this.description,
    required this.onSignOut,
  });

  final String title;
  final String description;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.info_outline, size: 44, color: SeasColors.teal),
                    const SizedBox(height: 18),
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    Text(description, textAlign: TextAlign.center),
                    const SizedBox(height: 20),
                    OutlinedButton(onPressed: onSignOut, child: const Text('تسجيل الخروج')),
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
