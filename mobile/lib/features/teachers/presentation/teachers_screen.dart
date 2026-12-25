import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/seas_theme.dart';
import '../domain/teacher_permissions.dart';

class TeachersScreen extends StatefulWidget {
  const TeachersScreen({
    required this.institutionId,
    required this.roles,
    super.key,
  });

  final String institutionId;
  final Set<String> roles;

  @override
  State<TeachersScreen> createState() => _TeachersScreenState();
}

class _TeachersScreenState extends State<TeachersScreen> {
  SupabaseClient get _db => Supabase.instance.client;

  List<Map<String, dynamic>> _years = [];
  List<Map<String, dynamic>> _teachers = [];
  List<Map<String, dynamic>> _units = [];
  List<Map<String, dynamic>> _subjects = [];
  List<Map<String, dynamic>> _assignments = [];
  String? _yearId;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  bool get _canManageProfiles =>
      TeacherPermissions.canManageProfiles(widget.roles);
  bool get _canManageAssignments =>
      TeacherPermissions.canManageAssignments(widget.roles);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final years = List<Map<String, dynamic>>.from(
        await _db
            .from('academic_years')
            .select('id,name,status')
            .eq('institution_id', widget.institutionId)
            .order('starts_on', ascending: false),
      );
      final teachers = List<Map<String, dynamic>>.from(
        await _db
            .from('teacher_profiles')
            .select('id,user_id,employee_number,full_name,status')
            .eq('institution_id', widget.institutionId)
            .order('full_name'),
      );
      final yearId = years.any((row) => row['id'] == _yearId)
          ? _yearId
          : (years.isEmpty ? null : years.first['id'] as String);

      final units = yearId == null
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('academic_units')
                  .select('id,name,unit_type')
                  .eq('institution_id', widget.institutionId)
                  .eq('academic_year_id', yearId)
                  .eq('is_active', true)
                  .order('name'),
            );
      final subjects = List<Map<String, dynamic>>.from(
        await _db
            .from('subjects')
            .select('id,name,code')
            .eq('institution_id', widget.institutionId)
            .eq('is_active', true)
            .order('name'),
      );
      final rawAssignments = yearId == null
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('teacher_assignments')
                  .select('id,teacher_id,academic_unit_id,subject_id')
                  .eq('institution_id', widget.institutionId)
                  .eq('academic_year_id', yearId),
            );

      final teacherIndex = {
        for (final row in teachers) row['id'] as String: row,
      };
      final unitIndex = {for (final row in units) row['id'] as String: row};
      final subjectIndex = {
        for (final row in subjects) row['id'] as String: row,
      };
      final assignments = rawAssignments.map((row) => {
            ...row,
            'teacher_name':
                teacherIndex[row['teacher_id']]?['full_name'] ?? 'معلم غير معروف',
            'unit_name': unitIndex[row['academic_unit_id']]?['name'] ?? 'صف غير معروف',
            'subject_name':
                subjectIndex[row['subject_id']]?['name'] ?? 'مادة غير معروفة',
          }).toList();

      if (!mounted) { return; }
      setState(() {
        _years = years;
        _yearId = yearId;
        _teachers = teachers;
        _units = units;
        _subjects = subjects;
        _assignments = assignments;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل ملفات المعلمين والتكليفات.';
      });
    }
  }

  Future<void> _addAssignment() async {
    if (!_canManageAssignments || _busy) { return; }
    final activeTeachers = _teachers
        .where((row) => row['status'] == 'active')
        .toList();
    final assignableUnits = _units
        .where((row) => row['unit_type'] == 'class' || row['unit_type'] == 'section')
        .toList();

    if (_yearId == null ||
        activeTeachers.isEmpty ||
        assignableUnits.isEmpty ||
        _subjects.isEmpty) {
      _message('أكمل السنة والصفوف والمواد وأضف معلماً نشطاً أولاً.');
      return;
    }

    var teacherId = activeTeachers.first['id'] as String;
    var unitId = assignableUnits.first['id'] as String;
    var subjectId = _subjects.first['id'] as String;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('تكليف معلم'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: teacherId,
                  decoration: const InputDecoration(labelText: 'المعلم'),
                  items: activeTeachers
                      .map((row) => DropdownMenuItem<String>(
                            value: row['id'] as String,
                            child: Text(row['full_name'] as String),
                          ))
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => teacherId = value);
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: unitId,
                  decoration: const InputDecoration(labelText: 'الصف أو الشعبة'),
                  items: assignableUnits
                      .map((row) => DropdownMenuItem<String>(
                            value: row['id'] as String,
                            child: Text(row['name'] as String),
                          ))
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => unitId = value);
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: subjectId,
                  decoration: const InputDecoration(labelText: 'المادة'),
                  items: _subjects
                      .map((row) => DropdownMenuItem<String>(
                            value: row['id'] as String,
                            child: Text(row['name'] as String),
                          ))
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => subjectId = value);
                    }
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('حفظ التكليف'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) { return; }

    setState(() => _busy = true);
    try {
      await _db.from('teacher_assignments').insert({
        'institution_id': widget.institutionId,
        'teacher_id': teacherId,
        'academic_unit_id': unitId,
        'subject_id': subjectId,
        'academic_year_id': _yearId,
      });
      await _load();
      if (mounted) { _message('تم حفظ تكليف المعلم.'); }
    } on PostgrestException catch (error) {
      if (mounted) {
        _message(
          error.code == '23505'
              ? 'هذا التكليف مسجل مسبقاً.'
              : error.code == '42501'
                  ? 'لا تملك صلاحية إنشاء التكليفات.'
                  : 'رفضت قاعدة البيانات إنشاء التكليف.',
        );
      }
    } catch (_) {
      if (mounted) { _message('تعذر حفظ التكليف.'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  Future<void> _removeAssignment(Map<String, dynamic> assignment) async {
    if (!_canManageAssignments || _busy) { return; }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('إلغاء التكليف'),
        content: Text(
          'إلغاء تكليف ' + assignment['teacher_name'].toString() +
              ' بمادة ' + assignment['subject_name'].toString() +
              ' في ' + assignment['unit_name'].toString() + '؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إبقاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('إلغاء التكليف'),
          ),
        ],
      ),
    );
    if (confirmed != true) { return; }

    setState(() => _busy = true);
    try {
      await _db
          .from('teacher_assignments')
          .delete()
          .eq('institution_id', widget.institutionId)
          .eq('id', assignment['id']);
      await _load();
      if (mounted) { _message('تم إلغاء التكليف.'); }
    } on PostgrestException catch (error) {
      if (mounted) {
        _message(
          error.code == '42501'
              ? 'لا تملك صلاحية إلغاء التكليف.'
              : 'تعذر إلغاء التكليف؛ قد يكون مرتبطاً بجدول دراسي قائم.',
        );
      }
    } catch (_) {
      if (mounted) { _message('تعذر إلغاء التكليف.'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  Future<void> _updateTeacherStatus(
    Map<String, dynamic> teacher,
    String? status,
  ) async {
    if (status == null ||
        status == teacher['status'] ||
        !_canManageProfiles ||
        _busy) { return; }

    setState(() => _busy = true);
    try {
      await _db
          .from('teacher_profiles')
          .update({'status': status})
          .eq('institution_id', widget.institutionId)
          .eq('id', teacher['id']);
      await _load();
      if (mounted) { _message('تم تحديث حالة المعلم.'); }
    } on PostgrestException catch (error) {
      if (mounted) {
        _message(
          error.code == '42501'
              ? 'لا تملك صلاحية تعديل ملف المعلم.'
              : 'تعذر تحديث حالة المعلم.',
        );
      }
    } catch (_) {
      if (mounted) { _message('تعذر تحديث حالة المعلم.'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  String _statusLabel(String status) => switch (status) {
        'active' => 'نشط',
        'inactive' => 'غير نشط',
        'suspended' => 'موقوف',
        _ => status,
      };

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'المعلمون والتكليفات',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: SeasColors.navy,
                      ),
                    ),
                    Text('إدارة ملفات المعلمين وتوزيع المواد على الصفوف.'),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'تحديث',
                onPressed: _loading || _busy ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
              if (_canManageAssignments)
                ElevatedButton.icon(
                  onPressed: _loading || _busy ? null : _addAssignment,
                  icon: const Icon(Icons.assignment_ind_outlined),
                  label: const Text('تكليف معلم'),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: _load,
                            child: const Text('إعادة المحاولة'),
                          ),
                        ],
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.all(24),
                      children: [
                        Text(
                          'ملفات المعلمين: ' + _teachers.length.toString(),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (_teachers.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'لا توجد ملفات معلمين. افتح المستخدمين والصلاحيات، وادعُ الحساب بدور «معلم» ليُنشأ ملفه تلقائياً.',
                            ),
                          ),
                        ..._teachers.map(_teacherCard),
                        const Divider(height: 28),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'التكليفات حسب السنة',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 220,
                              child: DropdownButtonFormField<String>(
                                initialValue: _yearId,
                                decoration: const InputDecoration(
                                  labelText: 'السنة الدراسية',
                                  isDense: true,
                                ),
                                items: _years
                                    .map((row) => DropdownMenuItem<String>(
                                          value: row['id'] as String,
                                          child: Text(row['name'] as String),
                                        ))
                                    .toList(),
                                onChanged: _busy
                                    ? null
                                    : (value) async {
                                        if (value == null) { return; }
                                        setState(() => _yearId = value);
                                        await _load();
                                      },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        if (_assignments.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('لا توجد تكليفات لهذه السنة الدراسية.'),
                          ),
                        ..._assignments.map(_assignmentCard),
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _teacherCard(Map<String, dynamic> teacher) {
    final employeeNumber = teacher['employee_number']?.toString();
    return Card(
      child: ListTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFE9F5F5),
          child: Icon(Icons.person_outline, color: SeasColors.navy),
        ),
        title: Text(teacher['full_name'] as String),
        subtitle: Text(
          employeeNumber == null || employeeNumber.isEmpty
              ? 'ملف المعلم مرتبط بحساب المؤسسة'
              : 'الرقم الوظيفي: ' + employeeNumber,
        ),
        trailing: SizedBox(
          width: 150,
          child: DropdownButtonFormField<String>(
            key: ValueKey(
              (teacher['id'] as String) + '-' + (teacher['status'] as String),
            ),
            initialValue: teacher['status'] as String,
            decoration: const InputDecoration(
              labelText: 'الحالة',
              isDense: true,
            ),
            items: const [
              DropdownMenuItem(value: 'active', child: Text('نشط')),
              DropdownMenuItem(value: 'inactive', child: Text('غير نشط')),
              DropdownMenuItem(value: 'suspended', child: Text('موقوف')),
            ],
            onChanged: _busy || !_canManageProfiles
                ? null
                : (value) => _updateTeacherStatus(teacher, value),
          ),
        ),
      ),
    );
  }

  Widget _assignmentCard(Map<String, dynamic> assignment) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.assignment_ind_outlined, color: SeasColors.teal),
        title: Text(assignment['teacher_name'] as String),
        subtitle: Text(
          (assignment['subject_name'] as String) +
              ' • ' + (assignment['unit_name'] as String),
        ),
        trailing: _canManageAssignments
            ? IconButton(
                tooltip: 'إلغاء التكليف',
                onPressed: _busy ? null : () => _removeAssignment(assignment),
                icon: const Icon(Icons.delete_outline),
              )
            : null,
      ),
    );
  }
}
