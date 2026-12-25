import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/seas_theme.dart';
import '../domain/question_bank_permissions.dart';

class QuestionBankScreen extends StatefulWidget {
  const QuestionBankScreen({
    required this.institutionId,
    required this.roles,
    super.key,
  });

  final String institutionId;
  final Set<String> roles;

  @override
  State<QuestionBankScreen> createState() => _QuestionBankScreenState();
}

class _QuestionBankScreenState extends State<QuestionBankScreen> {
  SupabaseClient get _db => Supabase.instance.client;

  List<Map<String, dynamic>> _banks = [];
  List<Map<String, dynamic>> _subjects = [];
  List<Map<String, dynamic>> _questions = [];
  String? _bankId;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  bool get _canCreate => QuestionBankPermissions.canCreate(widget.roles);

  bool _canManageBank(Map<String, dynamic>? bank) {
    if (bank == null) { return false; }
    final currentUserId = _db.auth.currentUser?.id;
    return bank['owner_user_id'] == currentUserId ||
        QuestionBankPermissions.canManageShared(widget.roles);
  }

  Map<String, dynamic>? get _selectedBank {
    final matches = _banks.where((bank) => bank['id'] == _bankId).toList();
    return matches.isEmpty ? null : matches.first;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final banks = List<Map<String, dynamic>>.from(
        await _db
            .from('question_banks')
            .select('id,owner_user_id,name,description,subject_id,visibility,status,created_at')
            .eq('institution_id', widget.institutionId)
            .order('created_at', ascending: false),
      );
      final subjects = List<Map<String, dynamic>>.from(
        await _db
            .from('subjects')
            .select('id,name,code')
            .eq('institution_id', widget.institutionId)
            .order('name'),
      );
      final selected = banks.any((row) => row['id'] == _bankId)
          ? _bankId
          : (banks.isEmpty ? null : banks.first['id'] as String);

      if (!mounted) { return; }
      setState(() {
        _banks = banks;
        _subjects = subjects;
        _bankId = selected;
      });
      await _loadQuestions(selected);
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل بنك الأسئلة. تحقق من الصلاحيات والاتصال.';
      });
    }
  }

  Future<void> _loadQuestions(String? bankId) async {
    if (bankId == null) {
      if (!mounted) { return; }
      setState(() {
        _questions = [];
        _loading = false;
      });
      return;
    }
    try {
      final questions = List<Map<String, dynamic>>.from(
        await _db
            .from('question_items')
            .select('id,question_type,prompt,points,explanation,difficulty,answer_key,status,created_at')
            .eq('institution_id', widget.institutionId)
            .eq('question_bank_id', bankId)
            .order('created_at', ascending: false),
      );
      final ids = questions.map((row) => row['id'] as String).toList();
      final options = ids.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('question_options')
                  .select('question_id,option_key,option_text,sequence_number,is_correct')
                  .eq('institution_id', widget.institutionId)
                  .inFilter('question_id', ids)
                  .order('sequence_number'),
            );
      final enriched = questions.map((question) => {
            ...question,
            'options': options
                .where((option) => option['question_id'] == question['id'])
                .toList(),
          }).toList();
      if (!mounted) { return; }
      setState(() {
        _questions = enriched;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل أسئلة البنك المحدد.';
      });
    }
  }

  Future<void> _createBank() async {
    if (!_canCreate || _busy) { return; }
    final nameController = TextEditingController();
    final descriptionController = TextEditingController();
    var subjectId = '__none__';
    var visibility = 'private';
    var validation = '';

    final draft = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('إنشاء بنك أسئلة'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'اسم البنك'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descriptionController,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(labelText: 'الوصف (اختياري)'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: subjectId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'المادة'),
                  items: [
                    const DropdownMenuItem(
                      value: '__none__',
                      child: Text('دون تحديد مادة'),
                    ),
                    ..._subjects.map((subject) => DropdownMenuItem<String>(
                          value: subject['id'] as String,
                          child: Text(subject['name'] as String),
                        )),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => subjectId = value);
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: visibility,
                  decoration: const InputDecoration(labelText: 'مشاركة البنك'),
                  items: const [
                    DropdownMenuItem(value: 'private', child: Text('خاص بي')),
                    DropdownMenuItem(value: 'institution', child: Text('مشترك مع معلمي المؤسسة')),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => visibility = value);
                    }
                  },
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
                final name = nameController.text.trim();
                if (name.isEmpty || name.length > 160) {
                  setDialogState(() => validation = 'أدخل اسماً من حرف إلى 160 حرفاً.');
                  return;
                }
                Navigator.pop(dialogContext, {
                  'name': name,
                  'description': descriptionController.text.trim(),
                  'subject_id': subjectId,
                  'visibility': visibility,
                });
              },
              child: const Text('حفظ البنك'),
            ),
          ],
        ),
      ),
    );

    nameController.dispose();
    descriptionController.dispose();
    if (draft == null) { return; }
    final userId = _db.auth.currentUser?.id;
    if (userId == null) {
      _message('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      return;
    }

    setState(() => _busy = true);
    try {
      final created = await _db.from('question_banks').insert({
        'institution_id': widget.institutionId,
        'owner_user_id': userId,
        'name': draft['name'],
        'description': draft['description']!.isEmpty ? null : draft['description'],
        'subject_id': draft['subject_id'] == '__none__' ? null : draft['subject_id'],
        'visibility': draft['visibility'],
        'status': 'active',
      }).select('id').single();
      _bankId = created['id'] as String;
      await _load();
      if (mounted) { _message('تم إنشاء بنك الأسئلة.'); }
    } on PostgrestException catch (error) {
      if (mounted) {
        _message(
          error.code == '42501'
              ? 'لا تملك صلاحية إنشاء بنك الأسئلة.'
              : 'تعذر إنشاء البنك. تحقق من المادة والبيانات.',
        );
      }
    } catch (_) {
      if (mounted) { _message('تعذر إنشاء بنك الأسئلة.'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  Future<void> _createQuestion() async {
    final bankId = _bankId;
    if (!_canCreate || _busy || bankId == null || !_canManageBank(_selectedBank)) { return; }

    final promptController = TextEditingController();
    final pointsController = TextEditingController(text: '1');
    final explanationController = TextEditingController();
    final optionControllers =
        List.generate(4, (_) => TextEditingController());
    var questionType = 'multiple_choice';
    var difficulty = 'medium';
    var correctKey = 'A';
    var validation = '';

    final draft = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('إضافة سؤال'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: questionType,
                    decoration: const InputDecoration(labelText: 'نوع السؤال'),
                    items: const [
                      DropdownMenuItem(
                        value: 'multiple_choice',
                        child: Text('اختيار من متعدد'),
                      ),
                      DropdownMenuItem(
                        value: 'true_false',
                        child: Text('صح أم خطأ'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value == null) { return; }
                      setDialogState(() {
                        questionType = value;
                        for (final controller in optionControllers) {
                          controller.clear();
                        }
                        if (value == 'true_false') {
                          optionControllers[0].text = 'صح';
                          optionControllers[1].text = 'خطأ';
                          correctKey = 'T';
                        } else {
                          correctKey = 'A';
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: promptController,
                    autofocus: true,
                    minLines: 2,
                    maxLines: 5,
                    decoration: const InputDecoration(labelText: 'نص السؤال'),
                  ),
                  const SizedBox(height: 12),
                  ...List.generate(
                    questionType == 'true_false' ? 2 : 4,
                    (index) {
                      final key = questionType == 'true_false'
                          ? (index == 0 ? 'T' : 'F')
                          : String.fromCharCode(65 + index);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: TextField(
                          controller: optionControllers[index],
                          decoration: InputDecoration(
                            labelText: 'الخيار ' + key,
                          ),
                        ),
                      );
                    },
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: correctKey,
                    decoration: const InputDecoration(labelText: 'الإجابة الصحيحة'),
                    items: (questionType == 'true_false'
                            ? ['T', 'F']
                            : ['A', 'B', 'C', 'D'])
                        .map((key) => DropdownMenuItem<String>(
                              value: key,
                              child: Text(key),
                            ))
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => correctKey = value);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pointsController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'درجة السؤال'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: difficulty,
                    decoration: const InputDecoration(labelText: 'الصعوبة'),
                    items: const [
                      DropdownMenuItem(value: 'easy', child: Text('سهل')),
                      DropdownMenuItem(value: 'medium', child: Text('متوسط')),
                      DropdownMenuItem(value: 'hard', child: Text('صعب')),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => difficulty = value);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: explanationController,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'تفسير الإجابة (اختياري)',
                    ),
                  ),
                  if (validation.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(validation, style: const TextStyle(color: Colors.red)),
                    ),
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
                final prompt = promptController.text.trim();
                final points = double.tryParse(pointsController.text.trim());
                final count = questionType == 'true_false' ? 2 : 4;
                final keys = questionType == 'true_false'
                    ? ['T', 'F']
                    : ['A', 'B', 'C', 'D'];
                final options = <Map<String, dynamic>>[];
                for (var index = 0; index < count; index++) {
                  final optionText = optionControllers[index].text.trim();
                  if (optionText.isNotEmpty) {
                    options.add({
                      'option_key': keys[index],
                      'option_text': optionText,
                      'is_correct': keys[index] == correctKey,
                    });
                  }
                }
                if (prompt.isEmpty || prompt.length > 4000) {
                  setDialogState(() => validation = 'أدخل نص السؤال (حتى 4000 حرف).');
                  return;
                }
                if (points == null || !points.isFinite || points <= 0 || points > 1000) {
                  setDialogState(() => validation = 'أدخل درجة أكبر من صفر ولا تتجاوز 1000.');
                  return;
                }
                if (options.length < 2 ||
                    !options.any((option) => option['option_key'] == correctKey)) {
                  setDialogState(() => validation = 'أدخل خيارين على الأقل وحدد خياراً صحيحاً.');
                  return;
                }
                Navigator.pop(dialogContext, {
                  'question_type': questionType,
                  'prompt': prompt,
                  'points': points,
                  'explanation': explanationController.text.trim(),
                  'difficulty': difficulty,
                  'options': options,
                });
              },
              child: const Text('حفظ السؤال'),
            ),
          ],
        ),
      ),
    );

    promptController.dispose();
    pointsController.dispose();
    explanationController.dispose();
    for (final controller in optionControllers) {
      controller.dispose();
    }
    if (draft == null) { return; }

    setState(() => _busy = true);
    try {
      await _db.rpc<Map<String, dynamic>>(
        'create_question_item',
        params: {
          'p_institution_id': widget.institutionId,
          'p_question_bank_id': bankId,
          'p_question_type': draft['question_type'],
          'p_prompt': draft['prompt'],
          'p_points': draft['points'],
          'p_explanation': (draft['explanation'] as String).isEmpty
              ? null
              : draft['explanation'],
          'p_difficulty': draft['difficulty'],
          'p_options': draft['options'],
        },
      );
      await _loadQuestions(bankId);
      if (mounted) { _message('تم حفظ السؤال وخياراته والإجابة الصحيحة معاً.'); }
    } on PostgrestException catch (error) {
      if (mounted) {
        _message(
          error.message.contains('INVALID_CORRECT_ANSWER_COUNT')
              ? 'حدد إجابة صحيحة واحدة فقط.'
              : 'رفضت قاعدة البيانات السؤال أو خياراته. راجع الحقول وحالة البنك.',
        );
      }
    } catch (_) {
      if (mounted) { _message('تعذر حفظ السؤال.'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  Future<void> _archiveQuestion(Map<String, dynamic> question) async {
    if (_busy || question['status'] == 'archived' || !_canManageBank(_selectedBank)) { return; }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('أرشفة السؤال'),
        content: const Text('سيختفي السؤال من الاستخدام الجديد مع الاحتفاظ بسجله.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('أرشفة'),
          ),
        ],
      ),
    );
    if (confirmed != true) { return; }
    setState(() => _busy = true);
    try {
      await _db
          .from('question_items')
          .update({'status': 'archived'})
          .eq('institution_id', widget.institutionId)
          .eq('id', question['id'] as String);
      await _loadQuestions(_bankId);
      if (mounted) { _message('تمت أرشفة السؤال.'); }
    } on PostgrestException catch (_) {
      if (mounted) { _message('لا تملك صلاحية أرشفة هذا السؤال.'); }
    } catch (_) {
      if (mounted) { _message('تعذر أرشفة السؤال.'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  Future<void> _archiveBank(Map<String, dynamic> bank) async {
    if (_busy || bank['status'] == 'archived' || !_canManageBank(bank)) { return; }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('أرشفة بنك الأسئلة'),
        content: Text('أرشفة البنك «' + bank['name'].toString() + '» مع الاحتفاظ بأسئلته؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('أرشفة البنك'),
          ),
        ],
      ),
    );
    if (confirmed != true) { return; }
    setState(() => _busy = true);
    try {
      await _db
          .from('question_banks')
          .update({'status': 'archived'})
          .eq('institution_id', widget.institutionId)
          .eq('id', bank['id'] as String);
      await _load();
      if (mounted) { _message('تمت أرشفة البنك.'); }
    } on PostgrestException catch (_) {
      if (mounted) { _message('لا تملك صلاحية أرشفة هذا البنك.'); }
    } catch (_) {
      if (mounted) { _message('تعذر أرشفة البنك.'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  String _questionTypeLabel(String value) => value == 'multiple_choice'
      ? 'اختيار من متعدد'
      : 'صح أو خطأ';

  String _difficultyLabel(String value) => switch (value) {
        'easy' => 'سهل',
        'medium' => 'متوسط',
        'hard' => 'صعب',
        _ => value,
      };

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) {
    final selectedBank = _selectedBank;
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
                      'بنك الأسئلة',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: SeasColors.navy,
                      ),
                    ),
                    Text('بناء مكتبة أسئلة الاختيار المتعدد والصح والخطأ.'),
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
                  onPressed: _loading || _busy ? null : _createBank,
                  icon: const Icon(Icons.create_new_folder_outlined),
                  label: const Text('بنك جديد'),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Text(_error!))
                  : ListView(
                      padding: const EdgeInsets.all(24),
                      children: [
                        DropdownButtonFormField<String>(
                          initialValue: _bankId,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'البنك'),
                          items: _banks
                              .map((bank) => DropdownMenuItem<String>(
                                    value: bank['id'] as String,
                                    child: Text(
                                      bank['name'].toString() +
                                          (bank['status'] == 'archived' ? ' • مؤرشف' : ''),
                                    ),
                                  ))
                              .toList(),
                          onChanged: _busy
                              ? null
                              : (value) async {
                                  if (value == null) { return; }
                                  setState(() {
                                    _bankId = value;
                                    _loading = true;
                                  });
                                  await _loadQuestions(value);
                                },
                        ),
                        if (selectedBank != null) ...[
                          const SizedBox(height: 12),
                          Card(
                            child: ListTile(
                              title: Text(selectedBank['name'] as String),
                              subtitle: Text(
                                (selectedBank['visibility'] == 'institution'
                                        ? 'مشترك داخل المؤسسة'
                                        : 'بنك خاص') +
                                    ' • الأسئلة: ' + _questions.length.toString(),
                              ),
                              trailing: selectedBank['status'] != 'active'
                                  ? const Chip(label: Text('مؤرشف'))
                                  : _canManageBank(selectedBank)
                                      ? TextButton(
                                          onPressed: _busy
                                              ? null
                                              : () => _archiveBank(selectedBank),
                                          child: const Text('أرشفة البنك'),
                                        )
                                      : null,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'الأسئلة',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            if (_canCreate &&
                                _canManageBank(selectedBank) &&
                                selectedBank != null &&
                                selectedBank['status'] == 'active')
                              ElevatedButton.icon(
                                onPressed: _busy ? null : _createQuestion,
                                icon: const Icon(Icons.add),
                                label: const Text('إضافة سؤال'),
                              ),
                          ],
                        ),
                        if (_questions.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('لا توجد أسئلة في هذا البنك.'),
                          ),
                        ..._questions.map(_questionCard),
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _questionCard(Map<String, dynamic> question) {
    final options = question['options'] as List<Map<String, dynamic>>;
    final answerKey = question['answer_key'] as Map<String, dynamic>;
    final correctKey = answerKey['correct_option_key']?.toString();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    question['prompt'] as String,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Chip(label: Text(_questionTypeLabel(question['question_type'] as String))),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'الدرجة: ' + question['points'].toString() +
                  ' • الصعوبة: ' + _difficultyLabel(question['difficulty'] as String),
              style: const TextStyle(color: SeasColors.muted),
            ),
            const SizedBox(height: 8),
            ...options.map((option) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Icon(
                        option['is_correct'] == true
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        size: 18,
                        color: option['is_correct'] == true
                            ? SeasColors.teal
                            : SeasColors.muted,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          option['option_key'].toString() + '. ' +
                              option['option_text'].toString(),
                        ),
                      ),
                    ],
                  ),
                )),
            if (question['explanation'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('التفسير: ' + question['explanation'].toString()),
              ),
            Row(
              children: [
                const Spacer(),
                if (question['status'] == 'active' && _canManageBank(_selectedBank))
                  TextButton.icon(
                    onPressed: _busy ? null : () => _archiveQuestion(question),
                    icon: const Icon(Icons.archive_outlined),
                    label: const Text('أرشفة السؤال'),
                  )
                else
                  const Chip(label: Text('مؤرشف')),
              ],
            ),
            if (correctKey == null)
              const Text(
                'تحذير: مفتاح الإجابة غير موجود.',
                style: TextStyle(color: Colors.red),
              ),
          ],
        ),
      ),
    );
  }
}
