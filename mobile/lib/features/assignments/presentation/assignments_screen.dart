import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/seas_theme.dart';
import '../domain/assignment_permissions.dart';

class AssignmentsScreen extends StatefulWidget {
  const AssignmentsScreen({
    required this.institutionId,
    required this.roles,
    super.key,
  });

  final String institutionId;
  final Set<String> roles;

  @override
  State<AssignmentsScreen> createState() => _AssignmentsScreenState();
}

class _AssignmentsScreenState extends State<AssignmentsScreen> {
  SupabaseClient get _db => Supabase.instance.client;

  List<Map<String, dynamic>> _years = [];
  List<Map<String, dynamic>> _teachingScopes = [];
  List<Map<String, dynamic>> _assignments = [];
  List<Map<String, dynamic>> _submissions = [];
  String? _yearId;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  bool get _canManageAll => AssignmentPermissions.canManageAll(widget.roles);
  bool get _canWork => AssignmentPermissions.canWork(widget.roles);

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
            .inFilter('status', ['planned', 'active'])
            .order('starts_on', ascending: false),
      );
      final yearId = years.any((row) => row['id'] == _yearId)
          ? _yearId
          : (years.isEmpty ? null : years.first['id'] as String);

      final userId = _db.auth.currentUser?.id;
      final teacher = _canWork && userId != null
          ? await _db
              .from('teacher_profiles')
              .select('id,full_name')
              .eq('institution_id', widget.institutionId)
              .eq('user_id', userId)
              .eq('status', 'active')
              .maybeSingle()
          : null;
      final teacherId = teacher?['id'] as String?;

      final rawScopes = yearId == null
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('teacher_assignments')
                  .select('id,teacher_id,academic_unit_id,subject_id,academic_year_id')
                  .eq('institution_id', widget.institutionId)
                  .eq('academic_year_id', yearId)
                  .order('created_at'),
            );

      final scopes = _canManageAll
          ? rawScopes
          : rawScopes.where((row) => row['teacher_id'] == teacherId).toList();

      final teacherIds =
          scopes.map((row) => row['teacher_id'] as String).toSet().toList();
      final unitIds =
          scopes.map((row) => row['academic_unit_id'] as String).toSet().toList();
      final subjectIds =
          scopes.map((row) => row['subject_id'] as String).toSet().toList();

      final teacherRows = teacherIds.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('teacher_profiles')
                  .select('id,full_name')
                  .eq('institution_id', widget.institutionId)
                  .inFilter('id', teacherIds),
            );
      final unitRows = unitIds.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('academic_units')
                  .select('id,name')
                  .eq('institution_id', widget.institutionId)
                  .inFilter('id', unitIds),
            );
      final subjectRows = subjectIds.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('subjects')
                  .select('id,name')
                  .eq('institution_id', widget.institutionId)
                  .inFilter('id', subjectIds),
            );
      final teachersById = {for (final row in teacherRows) row['id']: row};
      final unitsById = {for (final row in unitRows) row['id']: row};
      final subjectsById = {for (final row in subjectRows) row['id']: row};

      final enrichedScopes = scopes.map((row) => {
            ...row,
            'teacher_name':
                teachersById[row['teacher_id']]?['full_name'] ?? 'معلم',
            'unit_name': unitsById[row['academic_unit_id']]?['name'] ?? 'صف',
            'subject_name':
                subjectsById[row['subject_id']]?['name'] ?? 'مادة',
          }).toList();

      final rawAssignments = yearId == null
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('assignments')
                  .select(
                    'id,teacher_id,academic_unit_id,subject_id,title,instructions,due_at,status,published_at,created_at',
                  )
                  .eq('institution_id', widget.institutionId)
                  .eq('academic_year_id', yearId)
                  .order('created_at', ascending: false),
            );

      final assignmentIds =
          rawAssignments.map((row) => row['id'] as String).toList();
      final rawSubmissions = assignmentIds.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('assignment_submissions')
                  .select('id,assignment_id,student_id,status,score,feedback,submitted_at,graded_at')
                  .eq('institution_id', widget.institutionId)
                  .inFilter('assignment_id', assignmentIds)
                  .order('submitted_at', ascending: false),
            );

      final studentIds =
          rawSubmissions.map((row) => row['student_id'] as String).toSet().toList();
      final students = studentIds.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('student_profiles')
                  .select('id,student_number,full_name')
                  .eq('institution_id', widget.institutionId)
                  .inFilter('id', studentIds),
            );
      final studentsById = {for (final row in students) row['id']: row};

      final submissions = rawSubmissions.map((row) => {
            ...row,
            'student_name':
                studentsById[row['student_id']]?['full_name'] ?? 'طالب',
            'student_number':
                studentsById[row['student_id']]?['student_number'] ?? '—',
          }).toList();

      final scopesByKey = {
        for (final row in enrichedScopes)
          _scopeKey(row['teacher_id'], row['academic_unit_id'], row['subject_id']): row,
      };
      final assignments = rawAssignments.map((row) {
        final scope = scopesByKey[
          _scopeKey(row['teacher_id'], row['academic_unit_id'], row['subject_id'])
        ];
        return {
          ...row,
          'teacher_name': scope?['teacher_name'] ?? 'معلم',
          'unit_name': scope?['unit_name'] ?? 'صف',
          'subject_name': scope?['subject_name'] ?? 'مادة',
          'submissions': submissions
              .where((submission) => submission['assignment_id'] == row['id'])
              .toList(),
        };
      }).toList();

      if (!mounted) { return; }
      setState(() {
        _years = years;
        _yearId = yearId;
        _teachingScopes = enrichedScopes;
        _assignments = assignments;
        _submissions = submissions;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل الواجبات والتسليمات. تحقق من التكليفات والصلاحيات.';
      });
    }
  }

  String _scopeKey(dynamic teacherId, dynamic unitId, dynamic subjectId) =>
      teacherId.toString() + '|' + unitId.toString() + '|' + subjectId.toString();

  Future<void> _createAssignment() async {
    if (!_canWork || _busy || _yearId == null) { return; }
    if (_teachingScopes.isEmpty) {
      _message('لا توجد تكليفات معلم متاحة لهذه السنة. أضف تكليفاً أولاً.');
      return;
    }

    final titleController = TextEditingController();
    final instructionsController = TextEditingController();
    var selectedScopeId = _teachingScopes.first['id'] as String;
    var publishNow = false;
    var hasDueDate = true;
    var dueDate = DateTime.now().add(const Duration(days: 7));
    var validation = '';

    final draft = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('إنشاء واجب أو تمرين'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleController,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'عنوان الواجب',
                      hintText: 'مثال: حل تدريبات الوحدة الأولى',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: instructionsController,
                    minLines: 3,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: 'التعليمات والتفاصيل',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: selectedScopeId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'المعلم والصف والمادة',
                    ),
                    items: _teachingScopes
                        .map((row) => DropdownMenuItem<String>(
                              value: row['id'] as String,
                              child: Text(
                                row['teacher_name'].toString() + ' • ' +
                                    row['unit_name'].toString() + ' • ' +
                                    row['subject_name'].toString(),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => selectedScopeId = value);
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('تحديد موعد للتسليم'),
                    value: hasDueDate,
                    onChanged: (value) => setDialogState(() => hasDueDate = value),
                  ),
                  if (hasDueDate)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('آخر موعد للتسليم'),
                      subtitle: Text(_dateTimeLabel(dueDate)),
                      trailing: const Icon(Icons.event_outlined),
                      onTap: () async {
                        final date = await showDatePicker(
                          context: dialogContext,
                          initialDate: dueDate,
                          firstDate: DateTime.now(),
                          lastDate: DateTime(2100),
                        );
                        if (date != null) {
                          setDialogState(() => dueDate = DateTime(
                                date.year,
                                date.month,
                                date.day,
                                23,
                                59,
                              ));
                        }
                      },
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('نشر الواجب فور الحفظ'),
                    subtitle: const Text('عند النشر يظهر الواجب للطلاب المسجلين في الصف.'),
                    value: publishNow,
                    onChanged: (value) => setDialogState(() => publishNow = value),
                  ),
                  if (validation.isNotEmpty)
                    Text(validation, style: const TextStyle(color: Colors.red)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () {
                if (titleController.text.trim().isEmpty ||
                    titleController.text.trim().length > 200) {
                  setDialogState(() => validation = 'أدخل عنواناً من حرف واحد إلى 200 حرف.');
                  return;
                }
                final scope = _teachingScopes.firstWhere(
                  (row) => row['id'] == selectedScopeId,
                );
                Navigator.pop(dialogContext, {
                  'title': titleController.text.trim(),
                  'instructions': instructionsController.text.trim(),
                  'scope': scope,
                  'due_at': hasDueDate ? dueDate.toUtc().toIso8601String() : null,
                  'status': publishNow ? 'published' : 'draft',
                });
              },
              child: const Text('حفظ الواجب'),
            ),
          ],
        ),
      ),
    );

    titleController.dispose();
    instructionsController.dispose();
    if (draft == null) { return; }

    final scope = draft['scope'] as Map<String, dynamic>;
    final userId = _db.auth.currentUser?.id;
    if (userId == null) {
      _message('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      return;
    }

    setState(() => _busy = true);
    try {
      await _db.from('assignments').insert({
        'institution_id': widget.institutionId,
        'academic_year_id': _yearId,
        'academic_unit_id': scope['academic_unit_id'],
        'subject_id': scope['subject_id'],
        'teacher_id': scope['teacher_id'],
        'title': draft['title'],
        'instructions': (draft['instructions'] as String).isEmpty
            ? null
            : draft['instructions'],
        'due_at': draft['due_at'],
        'status': draft['status'],
        'published_at': draft['status'] == 'published'
            ? DateTime.now().toUtc().toIso8601String()
            : null,
        'created_by': userId,
      });
      await _load();
      if (mounted) { _message('تم إنشاء الواجب.'); }
    } on PostgrestException catch (error) {
      if (mounted) {
        _message(
          error.code == '23505'
              ? 'الواجب مسجل مسبقاً.'
              : error.code == '42501'
                  ? 'لا تملك صلاحية إنشاء الواجب لهذا التكليف.'
                  : 'رفضت قاعدة البيانات إنشاء الواجب. تأكد من التكليف والسنة.',
        );
      }
    } catch (_) {
      if (mounted) { _message('تعذر إنشاء الواجب.'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  Future<void> _changeAssignmentStatus(
    Map<String, dynamic> assignment,
    String status,
  ) async {
    if (!_canWork || _busy || assignment['status'] == status) { return; }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(status == 'published' ? 'نشر الواجب' : 'إغلاق الواجب'),
        content: Text(
          status == 'published'
              ? 'سيصبح الواجب مرئياً للطلاب المسجلين في الصف.'
              : 'سيُغلق الواجب ولن يُسمح بتسليمات جديدة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('رجوع'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
    if (confirmed != true) { return; }

    setState(() => _busy = true);
    try {
      await _db
          .from('assignments')
          .update({
            'status': status,
            'published_at': status == 'published'
                ? DateTime.now().toUtc().toIso8601String()
                : null,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('institution_id', widget.institutionId)
          .eq('id', assignment['id']);
      await _load();
      if (mounted) {
        _message(status == 'published' ? 'تم نشر الواجب.' : 'تم إغلاق الواجب.');
      }
    } on PostgrestException catch (error) {
      if (mounted) {
        _message(
          error.code == '42501'
              ? 'لا تملك صلاحية تعديل هذا الواجب.'
              : 'تعذر تحديث حالة الواجب.',
        );
      }
    } catch (_) {
      if (mounted) { _message('تعذر تحديث حالة الواجب.'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  Future<void> _gradeSubmission(Map<String, dynamic> submission) async {
    if (!_canWork || _busy) { return; }
    final scoreController = TextEditingController(
      text: submission['score']?.toString() ?? '',
    );
    final feedbackController = TextEditingController(
      text: submission['feedback']?.toString() ?? '',
    );
    var validation = '';

    final draft = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('تصحيح عمل ' + submission['student_name'].toString()),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: scoreController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'الدرجة'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: feedbackController,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(labelText: 'ملاحظات المعلم'),
                ),
                if (validation.isNotEmpty)
                  Text(validation, style: const TextStyle(color: Colors.red)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () {
                final scoreText = scoreController.text.trim();
                final score = scoreText.isEmpty ? null : double.tryParse(scoreText);
                if (scoreText.isNotEmpty &&
                    (score == null || !score.isFinite || score < 0)) {
                  setDialogState(() => validation = 'أدخل درجة صحيحة لا تقل عن صفر.');
                  return;
                }
                Navigator.pop(dialogContext, {
                  'score': score,
                  'feedback': feedbackController.text.trim(),
                });
              },
              child: const Text('حفظ التصحيح'),
            ),
          ],
        ),
      ),
    );

    scoreController.dispose();
    feedbackController.dispose();
    if (draft == null) { return; }

    final userId = _db.auth.currentUser?.id;
    if (userId == null) { return; }
    setState(() => _busy = true);
    try {
      await _db
          .from('assignment_submissions')
          .update({
            'score': draft['score'],
            'feedback': (draft['feedback'] as String).isEmpty
                ? null
                : draft['feedback'],
            'status': 'graded',
            'graded_by': userId,
            'graded_at': DateTime.now().toUtc().toIso8601String(),
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('institution_id', widget.institutionId)
          .eq('id', submission['id']);
      await _load();
      if (mounted) { _message('تم حفظ التصحيح.'); }
    } on PostgrestException catch (error) {
      if (mounted) {
        _message(
          error.code == '42501'
              ? 'لا تملك صلاحية تصحيح هذا التسليم.'
              : 'تعذر حفظ التصحيح.',
        );
      }
    } catch (_) {
      if (mounted) { _message('تعذر حفظ التصحيح.'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  String _statusLabel(String value) => switch (value) {
        'draft' => 'مسودة',
        'published' => 'منشور',
        'closed' => 'مغلق',
        'archived' => 'مؤرشف',
        'submitted' => 'تم التسليم',
        'late' => 'متأخر',
        'graded' => 'تم التصحيح',
        'returned' => 'أعيد للطالب',
        _ => value,
      };

  String _dateTimeLabel(DateTime value) =>
      value.year.toString().padLeft(4, '0') + '-' +
      value.month.toString().padLeft(2, '0') + '-' +
      value.day.toString().padLeft(2, '0');

  String _dueLabel(dynamic value) {
    if (value == null) { return 'دون موعد محدد'; }
    final parsed = DateTime.tryParse(value.toString());
    return parsed == null ? value.toString() : _dateTimeLabel(parsed.toLocal());
  }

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
                      'الواجبات والتمارين',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: SeasColors.navy,
                      ),
                    ),
                    Text('إنشاء الواجبات ونشرها ومتابعة تسليمات الطلاب وتصحيحها.'),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'تحديث',
                onPressed: _loading || _busy ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
              if (_canWork)
                ElevatedButton.icon(
                  onPressed: _loading || _busy ? null : _createAssignment,
                  icon: const Icon(Icons.add_task),
                  label: const Text('واجب جديد'),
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
                        if (_years.isNotEmpty)
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: SizedBox(
                              width: 260,
                              child: DropdownButtonFormField<String>(
                                initialValue: _yearId,
                                decoration: const InputDecoration(
                                  labelText: 'السنة الدراسية',
                                ),
                                items: _years
                                    .map((year) => DropdownMenuItem<String>(
                                          value: year['id'] as String,
                                          child: Text(year['name'] as String),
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
                          ),
                        const SizedBox(height: 14),
                        if (_assignments.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('لا توجد واجبات لهذه السنة الدراسية.'),
                          ),
                        ..._assignments.map(_assignmentCard),
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _assignmentCard(Map<String, dynamic> assignment) {
    final submissions =
        assignment['submissions'] as List<Map<String, dynamic>>;
    final pending = submissions
        .where((row) => row['status'] != 'graded')
        .length;
    final status = assignment['status'] as String;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.assignment_outlined, color: SeasColors.teal),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    assignment['title'] as String,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Chip(label: Text(_statusLabel(status))),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              assignment['teacher_name'].toString() + ' • ' +
                  assignment['unit_name'].toString() + ' • ' +
                  assignment['subject_name'].toString(),
              style: const TextStyle(color: SeasColors.muted),
            ),
            if ((assignment['instructions'] as String?)?.isNotEmpty == true)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(assignment['instructions'] as String),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('آخر موعد: ' + _dueLabel(assignment['due_at'])),
            ),
            if (_canWork)
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  if (status == 'draft')
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _changeAssignmentStatus(assignment, 'published'),
                      child: const Text('نشر'),
                    ),
                  if (status == 'published')
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _changeAssignmentStatus(assignment, 'closed'),
                      child: const Text('إغلاق'),
                    ),
                ],
              ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                'التسليمات: ' + submissions.length.toString() +
                    ' • بحاجة إلى تصحيح: ' + pending.toString(),
              ),
              children: submissions.isEmpty
                  ? [const ListTile(title: Text('لم تصل تسليمات بعد.'))]
                  : submissions.map((submission) {
                      return ListTile(
                        title: Text(submission['student_name'].toString()),
                        subtitle: Text(
                          submission['student_number'].toString() + ' • ' +
                              _statusLabel(submission['status'] as String) +
                              (submission['score'] == null
                                  ? ''
                                  : ' • الدرجة: ' + submission['score'].toString()),
                        ),
                        trailing: _canWork
                            ? TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _gradeSubmission(submission),
                                child: const Text('تصحيح'),
                              )
                            : null,
                      );
                    }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}
