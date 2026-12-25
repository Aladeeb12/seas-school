import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/seas_theme.dart';
import '../domain/exam_permissions.dart';

class ExamsScreen extends StatefulWidget {
  const ExamsScreen({
    required this.institutionId,
    required this.roles,
    super.key,
  });

  final String institutionId;
  final Set<String> roles;

  @override
  State<ExamsScreen> createState() => _ExamsScreenState();
}

class _ExamsScreenState extends State<ExamsScreen> {
  SupabaseClient get _db => Supabase.instance.client;

  List<Map<String, dynamic>> _years = [];
  List<Map<String, dynamic>> _scopes = [];
  List<Map<String, dynamic>> _banks = [];
  List<Map<String, dynamic>> _exams = [];
  String? _yearId;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  bool get _canCreate => ExamPermissions.canCreate(widget.roles);
  bool get _canApprove => ExamPermissions.canApproveAndPublish(widget.roles);
  bool get _isTeacherOnly =>
      widget.roles.contains('teacher') && !_canApprove;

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
      final selectedYear = years.any((row) => row['id'] == _yearId)
          ? _yearId
          : (years.isEmpty ? null : years.first['id'] as String);
      final userId = _db.auth.currentUser?.id;

      final teacher = userId == null
          ? null
          : await _db
              .from('teacher_profiles')
              .select('id')
              .eq('institution_id', widget.institutionId)
              .eq('user_id', userId)
              .eq('status', 'active')
              .maybeSingle();
      final teacherId = teacher?['id'] as String?;

      final rawScopes = selectedYear == null
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('teacher_assignments')
                  .select('id,teacher_id,academic_unit_id,subject_id,academic_year_id')
                  .eq('institution_id', widget.institutionId)
                  .eq('academic_year_id', selectedYear)
                  .order('created_at'),
            );
      final visibleScopes = _isTeacherOnly
          ? rawScopes.where((row) => row['teacher_id'] == teacherId).toList()
          : rawScopes;

      final teacherIds = visibleScopes
          .map((row) => row['teacher_id'] as String)
          .toSet()
          .toList();
      final unitIds = visibleScopes
          .map((row) => row['academic_unit_id'] as String)
          .toSet()
          .toList();
      final subjectIds = visibleScopes
          .map((row) => row['subject_id'] as String)
          .toSet()
          .toList();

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
      final teacherIndex = {for (final row in teacherRows) row['id']: row};
      final unitIndex = {for (final row in unitRows) row['id']: row};
      final subjectIndex = {for (final row in subjectRows) row['id']: row};
      final scopes = visibleScopes
          .map((row) => {
                ...row,
                'teacher_name':
                    teacherIndex[row['teacher_id']]?['full_name'] ?? 'معلم',
                'unit_name': unitIndex[row['academic_unit_id']]?['name'] ?? 'صف',
                'subject_name':
                    subjectIndex[row['subject_id']]?['name'] ?? 'مادة',
              })
          .toList();

      final banks = List<Map<String, dynamic>>.from(
        await _db
            .from('question_banks')
            .select('id,owner_user_id,name,subject_id,visibility,status')
            .eq('institution_id', widget.institutionId)
            .eq('status', 'active')
            .order('name'),
      );

      final exams = selectedYear == null
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('exams')
                  .select('id,title,exam_type,status,academic_unit_id,subject_id,created_by,starts_at,ends_at,published_at,created_at')
                  .eq('institution_id', widget.institutionId)
                  .eq('academic_year_id', selectedYear)
                  .order('created_at', ascending: false),
            );

      final examIds = exams.map((row) => row['id'] as String).toList();
      final rawQuestions = examIds.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('exam_questions')
                  .select('id,exam_id,sequence_number,question_type,points,answer_key,question_snapshot')
                  .eq('institution_id', widget.institutionId)
                  .inFilter('exam_id', examIds)
                  .order('sequence_number'),
            );
      final unitById = {for (final row in unitRows) row['id']: row};
      final subjectById = {for (final row in subjectRows) row['id']: row};
      final enrichedExams = exams.map((exam) => {
            ...exam,
            'unit_name': unitById[exam['academic_unit_id']]?['name'] ?? 'صف',
            'subject_name': subjectById[exam['subject_id']]?['name'] ?? 'مادة',
            'questions': rawQuestions
                .where((question) => question['exam_id'] == exam['id'])
                .toList(),
          }).toList();

      if (!mounted) { return; }
      setState(() {
        _years = years;
        _yearId = selectedYear;
        _scopes = scopes;
        _banks = banks;
        _exams = enrichedExams;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل الامتحانات. تحقق من السنوات والتكليفات والصلاحيات.';
      });
    }
  }

  Future<void> _createExam() async {
    if (!_canCreate || _busy || _yearId == null) { return; }
    if (_scopes.isEmpty || _banks.isEmpty) {
      _message('أضف تكليفاً أكاديمياً وبنك أسئلة نشطاً أولاً.');
      return;
    }

    final titleController = TextEditingController();
    var scopeId = _scopes.first['id'] as String;
    var bankId = _banks.first['id'] as String;
    var validation = '';

    final draft = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('إنشاء امتحان جديد'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'اسم الامتحان',
                    hintText: 'مثال: امتحان منتصف الفصل',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: scopeId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'المعلم والصف والمادة'),
                  items: _scopes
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
                      setDialogState(() => scopeId = value);
                      final scope = _scopes.firstWhere((row) => row['id'] == value);
                      final matching = _banks.where(
                        (bank) =>
                            bank['subject_id'] == null ||
                            bank['subject_id'] == scope['subject_id'],
                      );
                      if (matching.isNotEmpty) {
                        setDialogState(() => bankId = matching.first['id'] as String);
                      }
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: bankId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'بنك الأسئلة'),
                  items: _banks
                      .map((row) => DropdownMenuItem<String>(
                            value: row['id'] as String,
                            child: Text(row['name'] as String),
                          ))
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => bankId = value);
                    }
                  },
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    'سيُنشأ الامتحان كمسودة، وتُحفظ نسخة من كل سؤال وخياراته داخل الامتحان.',
                    style: TextStyle(color: SeasColors.muted),
                  ),
                ),
                if (validation.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(validation, style: const TextStyle(color: Colors.red)),
                  ),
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
                final title = titleController.text.trim();
                if (title.isEmpty || title.length > 200) {
                  setDialogState(() => validation = 'أدخل اسماً من حرف إلى 200 حرف.');
                  return;
                }
                Navigator.pop(dialogContext, {
                  'title': title,
                  'scope_id': scopeId,
                  'bank_id': bankId,
                });
              },
              child: const Text('التالي'),
            ),
          ],
        ),
      ),
    );
    titleController.dispose();
    if (draft == null) { return; }

    final scope = _scopes.firstWhere((row) => row['id'] == draft['scope_id']);
    final selectedQuestions = await _selectQuestions(draft['bank_id']!);
    if (selectedQuestions == null || selectedQuestions.isEmpty) { return; }

    setState(() => _busy = true);
    try {
      await _db.rpc<Map<String, dynamic>>(
        'create_exam_from_bank_questions',
        params: {
          'p_institution_id': widget.institutionId,
          'p_academic_year_id': _yearId,
          'p_academic_unit_id': scope['academic_unit_id'],
          'p_subject_id': scope['subject_id'],
          'p_question_bank_id': draft['bank_id'],
          'p_title': draft['title'],
          'p_starts_at': null,
          'p_ends_at': null,
          'p_question_ids': selectedQuestions,
        },
      );
      await _load();
      if (mounted) {
        _message('تم إنشاء الامتحان بالأسئلة المحددة كمسودة.');
      }
    } on PostgrestException catch (error) {
      if (mounted) {
        _message(
          error.message.contains('QUESTION_BANK_FORBIDDEN')
              ? 'لا تملك صلاحية استخدام بنك الأسئلة هذا.'
              : error.message.contains('EXAM_CREATE_FORBIDDEN')
                  ? 'هذا التكليف غير مرتبط بحسابك.'
                  : 'رفضت قاعدة البيانات إنشاء الامتحان؛ تحقق من البنك والأسئلة والتكليف.',
        );
      }
    } catch (_) {
      if (mounted) { _message('تعذر إنشاء الامتحان.'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  Future<List<String>?> _selectQuestions(String bankId) async {
    try {
      final questions = List<Map<String, dynamic>>.from(
        await _db
            .from('question_items')
            .select('id,prompt,question_type,points,status')
            .eq('institution_id', widget.institutionId)
            .eq('question_bank_id', bankId)
            .eq('status', 'active')
            .order('created_at', ascending: false),
      );
      if (questions.isEmpty) {
        _message('لا توجد أسئلة نشطة في البنك المحدد.');
        return null;
      }
      final selected = <String>{};
      return await showDialog<List<String>>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('اختيار أسئلة الامتحان'),
            content: SizedBox(
              width: 560,
              height: 480,
              child: Column(
                children: [
                  Text('الأسئلة المتاحة: ' + questions.length.toString()),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.builder(
                      itemCount: questions.length,
                      itemBuilder: (context, index) {
                        final question = questions[index];
                        final id = question['id'] as String;
                        final checked = selected.contains(id);
                        final prompt = question['prompt'] as String;
                        return CheckboxListTile(
                          value: checked,
                          onChanged: (value) {
                            setDialogState(() {
                              if (value == true) {
                                if (selected.length < 300) {
                                  selected.add(id);
                                }
                              } else {
                                selected.remove(id);
                              }
                            });
                          },
                          title: Text(
                            prompt,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            (question['question_type'] == 'multiple_choice'
                                    ? 'اختيار من متعدد'
                                    : 'صح أو خطأ') +
                                ' • ' + question['points'].toString() + ' درجة',
                          ),
                        );
                      },
                    ),
                  ),
                  Text('المحدد: ' + selected.length.toString() + ' / 300'),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              ElevatedButton(
                onPressed: selected.isEmpty
                    ? null
                    : () => Navigator.pop(dialogContext, selected.toList()),
                child: const Text('إضافة الأسئلة'),
              ),
            ],
          ),
        ),
      );
    } on PostgrestException catch (_) {
      _message('تعذر قراءة أسئلة البنك. تحقق من الصلاحيات.');
      return null;
    } catch (_) {
      _message('تعذر تحميل الأسئلة المحددة.');
      return null;
    }
  }

  Future<void> _transition(
    Map<String, dynamic> exam,
    String nextStatus,
  ) async {
    if (_busy) { return; }
    setState(() => _busy = true);
    try {
      await _db.rpc<Map<String, dynamic>>(
        'transition_exam_status',
        params: {
          'p_institution_id': widget.institutionId,
          'p_exam_id': exam['id'],
          'p_status': nextStatus,
        },
      );
      await _load();
      if (mounted) {
        _message('تم تحديث حالة الامتحان إلى ' + _statusLabel(nextStatus) + '.');
      }
    } on PostgrestException catch (error) {
      if (mounted) {
        _message(
          error.message.contains('EXAM_APPROVAL_FORBIDDEN')
              ? 'اعتماد الامتحانات ونشرها متاح للإدارة ومسؤول الامتحانات فقط.'
              : 'رفضت قاعدة البيانات الانتقال المطلوب لحالة الامتحان.',
        );
      }
    } catch (_) {
      if (mounted) { _message('تعذر تحديث حالة الامتحان.'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  String _statusLabel(String status) => switch (status) {
        'draft' => 'مسودة',
        'scheduled' => 'مجدول',
        'in_progress' => 'جارٍ',
        'under_review' => 'قيد المراجعة',
        'approved' => 'معتمد',
        'published' => 'منشور',
        'archived' => 'مؤرشف',
        _ => status,
      };

  String _dateLabel(dynamic value) {
    if (value == null) { return 'غير محدد'; }
    final date = DateTime.tryParse(value.toString());
    if (date == null) { return value.toString(); }
    final local = date.toLocal();
    return local.year.toString() + '-' +
        local.month.toString().padLeft(2, '0') + '-' +
        local.day.toString().padLeft(2, '0');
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
                      'الامتحانات',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: SeasColors.navy,
                      ),
                    ),
                    Text('إنشاء امتحان من بنك الأسئلة ومتابعة دورة الاعتماد والنشر.'),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'تحديث',
                onPressed: _loading || _busy ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
              if (_canCreate)
                ElevatedButton.icon(
                  onPressed: _loading || _busy ? null : _createExam,
                  icon: const Icon(Icons.add),
                  label: const Text('امتحان جديد'),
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
                                items: _years.map((year) => DropdownMenuItem<String>(
                                  value: year['id'] as String,
                                  child: Text(year['name'] as String),
                                )).toList(),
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
                        const SizedBox(height: 12),
                        if (_exams.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('لا توجد امتحانات في السنة المحددة.'),
                          ),
                        ..._exams.map(_examCard),
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _examCard(Map<String, dynamic> exam) {
    final questions = exam['questions'] as List<Map<String, dynamic>>;
    final status = exam['status'] as String;
    final canTransition = !_isTeacherOnly || status != 'under_review';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.quiz_outlined, color: SeasColors.teal),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    exam['title'] as String,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Chip(label: Text(_statusLabel(status))),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              (exam['unit_name'] as String) + ' • ' +
                  (exam['subject_name'] as String) + ' • ' +
                  questions.length.toString() + ' سؤال',
              style: const TextStyle(color: SeasColors.muted),
            ),
            Text(
              'البداية: ' + _dateLabel(exam['starts_at']) +
                  ' • النهاية: ' + _dateLabel(exam['ends_at']),
            ),
            if (canTransition)
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  if (status == 'draft')
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _transition(exam, 'scheduled'),
                      child: const Text('جدولة'),
                    ),
                  if (status == 'draft' || status == 'scheduled')
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _transition(exam, 'in_progress'),
                      child: const Text('بدء الامتحان'),
                    ),
                  if (status == 'in_progress' || status == 'scheduled')
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _transition(exam, 'under_review'),
                      child: const Text('إرسال للمراجعة'),
                    ),
                  if (_canApprove && status == 'under_review')
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _transition(exam, 'approved'),
                      child: const Text('اعتماد'),
                    ),
                  if (_canApprove && status == 'approved')
                    ElevatedButton(
                      onPressed: _busy
                          ? null
                          : () => _transition(exam, 'published'),
                      child: const Text('نشر النتائج'),
                    ),
                  if (_canApprove && status != 'archived' && status != 'published')
                    IconButton(
                      tooltip: 'أرشفة',
                      onPressed: _busy
                          ? null
                          : () => _transition(exam, 'archived'),
                      icon: const Icon(Icons.archive_outlined),
                    ),
                ],
              ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('أسئلة الامتحان (' + questions.length.toString() + ')'),
              children: questions.isEmpty
                  ? [const ListTile(title: Text('لا توجد أسئلة مرتبطة.'))]
                  : questions.map((question) {
                      final snapshot = question['question_snapshot']
                          as Map<String, dynamic>? ?? {};
                      final prompt = snapshot['prompt']?.toString() ?? 'سؤال';
                      final options = snapshot['options'] is List
                          ? List<Map<String, dynamic>>.from(snapshot['options'] as List)
                          : <Map<String, dynamic>>[];
                      final answerKey = question['answer_key'] as Map<String, dynamic>? ?? {};
                      return ListTile(
                        title: Text(
                          question['sequence_number'].toString() + '. ' + prompt,
                        ),
                        subtitle: Text(
                          options.map((option) =>
                            option['option_key'].toString() + '. ' +
                            option['option_text'].toString()
                          ).join('   •   ') +
                          ' • الإجابة: ' +
                          (answerKey['correct_option_key']?.toString() ?? '—'),
                        ),
                      );
                    }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}
