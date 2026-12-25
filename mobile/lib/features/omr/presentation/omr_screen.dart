import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/seas_theme.dart';
import '../domain/omr_permissions.dart';

class OmrScreen extends StatefulWidget {
  const OmrScreen({
    required this.institutionId,
    required this.roles,
    super.key,
  });

  final String institutionId;
  final Set<String> roles;

  @override
  State<OmrScreen> createState() => _OmrScreenState();
}

class _OmrScreenState extends State<OmrScreen> {
  SupabaseClient get _db => Supabase.instance.client;

  final _sheetIdentifierController = TextEditingController();
  final _imagePicker = ImagePicker();

  List<Map<String, dynamic>> _exams = [];
  List<Map<String, dynamic>> _students = [];
  List<Map<String, dynamic>> _submissions = [];
  String? _examId;
  String? _studentId;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  bool get _canUpload => OmrPermissions.canUpload(widget.roles);
  bool get _canReview => OmrPermissions.canReview(widget.roles);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _sheetIdentifierController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final exams = List<Map<String, dynamic>>.from(
        await _db
            .from('exams')
            .select('id,title,academic_year_id,academic_unit_id,subject_id,status,starts_at,ends_at')
            .eq('institution_id', widget.institutionId)
            .eq('exam_type', 'omr')
            .inFilter('status', ['scheduled', 'in_progress'])
            .order('created_at', ascending: false),
      );
      final selectedExamId = exams.any((row) => row['id'] == _examId)
          ? _examId
          : (exams.isEmpty ? null : exams.first['id'] as String);

      final students = await _loadStudents(
        exams.firstWhere(
          (row) => row['id'] == selectedExamId,
          orElse: () => <String, dynamic>{},
        ),
      );
      final selectedStudentId = students.any((row) => row['id'] == _studentId)
          ? _studentId
          : (students.isEmpty ? null : students.first['id'] as String);
      final submissions = await _loadSubmissions(selectedExamId);

      if (!mounted) { return; }
      setState(() {
        _exams = exams;
        _examId = selectedExamId;
        _students = students;
        _studentId = selectedStudentId;
        _submissions = submissions;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل أوراق الإجابة. تحقق من الامتحانات والتكليفات وصلاحيات المؤسسة.';
      });
    }
  }

  Future<List<Map<String, dynamic>>> _loadStudents(
    Map<String, dynamic> exam,
  ) async {
    if (exam['id'] == null) { return <Map<String, dynamic>>[]; }

    final enrollments = List<Map<String, dynamic>>.from(
      await _db
          .from('student_enrollments')
          .select('student_id,roll_number')
          .eq('institution_id', widget.institutionId)
          .eq('academic_year_id', exam['academic_year_id'] as String)
          .eq('academic_unit_id', exam['academic_unit_id'] as String)
          .eq('status', 'enrolled')
          .order('roll_number'),
    );
    final ids = enrollments.map((row) => row['student_id'] as String).toList();
    if (ids.isEmpty) { return <Map<String, dynamic>>[]; }

    final profiles = List<Map<String, dynamic>>.from(
      await _db
          .from('student_profiles')
          .select('id,student_number,full_name')
          .eq('institution_id', widget.institutionId)
          .inFilter('id', ids),
    );
    final byId = {for (final row in profiles) row['id'] as String: row};

    return enrollments
        .where((row) => byId.containsKey(row['student_id']))
        .map((row) => {
              ...byId[row['student_id']]!,
              'roll_number': row['roll_number'],
            })
        .toList();
  }

  Future<List<Map<String, dynamic>>> _loadSubmissions(String? examId) async {
    if (examId == null) { return <Map<String, dynamic>>[]; }

    final rows = List<Map<String, dynamic>>.from(
      await _db
          .from('omr_submissions')
          .select('id,student_id,sheet_identifier,source,processing_status,detected_score,captured_at,storage_path')
          .eq('institution_id', widget.institutionId)
          .eq('exam_id', examId)
          .order('captured_at', ascending: false),
    );
    final studentIds = rows.map((row) => row['student_id'] as String).toSet().toList();
    final students = studentIds.isEmpty
        ? <Map<String, dynamic>>[]
        : List<Map<String, dynamic>>.from(
            await _db
                .from('student_profiles')
                .select('id,student_number,full_name')
                .eq('institution_id', widget.institutionId)
                .inFilter('id', studentIds),
          );
    final byId = {for (final row in students) row['id'] as String: row};

    return rows.map((row) => {
          ...row,
          'student_name': byId[row['student_id']]?['full_name'] ?? 'طالب',
          'student_number': byId[row['student_id']]?['student_number'] ?? '—',
        }).toList();
  }

  Future<void> _selectExam(String? value) async {
    if (value == null || _busy) { return; }
    setState(() {
      _examId = value;
      _studentId = null;
      _students = [];
      _submissions = [];
      _loading = true;
      _error = null;
    });

    try {
      final exam = _exams.firstWhere((row) => row['id'] == value);
      final students = await _loadStudents(exam);
      final submissions = await _loadSubmissions(value);
      if (!mounted) { return; }
      setState(() {
        _students = students;
        _studentId = students.isEmpty ? null : students.first['id'] as String;
        _submissions = submissions;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل طلاب الامتحان أو أوراق الإجابة.';
      });
    }
  }

  Future<void> _selectFileAndUpload({required bool useCamera}) async {
    if (!_canUpload || _busy || _examId == null || _studentId == null) {
      _message('اختر امتحاناً وطالباً قبل رفع ورقة الإجابة.');
      return;
    }

    final sheetIdentifier = _sheetIdentifierController.text.trim();
    if (sheetIdentifier.isEmpty || sheetIdentifier.length > 120) {
      _message('أدخل رقم ورقة الإجابة أو رقم الجلوس المطبوع عليها.');
      return;
    }

    Uint8List bytes;
    String fileName;
    String source;

    try {
      if (useCamera) {
        if (!Platform.isAndroid) {
          _message('التقاط الكاميرا متاح من تطبيق Android؛ استخدم استيراد ملف الماسح في Windows.');
          return;
        }
        final image = await _imagePicker.pickImage(
          source: ImageSource.camera,
          imageQuality: 95,
          maxWidth: 3200,
        );
        if (image == null) { return; }
        bytes = await image.readAsBytes();
        fileName = image.name;
        source = 'android_camera';
      } else {
        final image = await FilePicker.pickFile(type: FileType.image);
        if (image == null) { return; }
        bytes = await image.readAsBytes();
        fileName = image.name;
        source = Platform.isWindows ? 'windows_scanner' : 'manual_import';
      }
    } catch (_) {
      _message('تعذر الحصول على الصورة من الجهاز.');
      return;
    }

    final extension = fileName.contains('.')
        ? fileName.split('.').last.toLowerCase()
        : '';
    final mimeType = switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => null,
    };
    if (mimeType == null) {
      _message('نوع الصورة غير مدعوم. استخدم JPG أو PNG أو WEBP.');
      return;
    }
    if (bytes.isEmpty || bytes.length > 12 * 1024 * 1024) {
      _message('حجم الصورة يجب أن يكون أكبر من صفر ولا يتجاوز 12 ميجابايت.');
      return;
    }
    if (!_looksLikeImage(bytes, extension)) {
      _message('محتوى الملف لا يطابق امتداد الصورة المحدد.');
      return;
    }

    await _uploadSubmission(
      bytes: bytes,
      extension: extension == 'jpeg' ? 'jpg' : extension,
      mimeType: mimeType,
      fileName: fileName,
      source: source,
      sheetIdentifier: sheetIdentifier,
    );
  }

  bool _looksLikeImage(Uint8List bytes, String extension) {
    if (extension == 'jpg' || extension == 'jpeg') {
      return bytes.length >= 3 &&
          bytes[0] == 0xFF &&
          bytes[1] == 0xD8 &&
          bytes[2] == 0xFF;
    }
    if (extension == 'png') {
      return bytes.length >= 8 &&
          bytes[0] == 0x89 &&
          bytes[1] == 0x50 &&
          bytes[2] == 0x4E &&
          bytes[3] == 0x47 &&
          bytes[4] == 0x0D &&
          bytes[5] == 0x0A &&
          bytes[6] == 0x1A &&
          bytes[7] == 0x0A;
    }
    if (extension == 'webp') {
      return bytes.length >= 12 &&
          String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
          String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP';
    }
    return false;
  }

  Future<void> _uploadSubmission({
    required Uint8List bytes,
    required String extension,
    required String mimeType,
    required String fileName,
    required String source,
    required String sheetIdentifier,
  }) async {
    final examId = _examId;
    final studentId = _studentId;
    if (examId == null || studentId == null) { return; }

    final key = _newIdempotencyKey();
    final path = widget.institutionId + '/' + examId + '/' + key + '.' + extension;

    setState(() => _busy = true);
    try {
      await _db.storage.from('omr-sheets').uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(
          contentType: mimeType,
          upsert: false,
        ),
      );

      await _db.rpc<Map<String, dynamic>>(
        'enqueue_omr_submission',
        params: {
          'p_institution_id': widget.institutionId,
          'p_exam_id': examId,
          'p_student_id': studentId,
          'p_template_id': null,
          'p_sheet_identifier': sheetIdentifier,
          'p_source': source,
          'p_storage_path': path,
          'p_idempotency_key': key,
          'p_scan_metadata': {
            'original_file_name': fileName.length > 180 ? fileName.substring(0, 180) : fileName,
            'mime_type': mimeType,
            'size_bytes': bytes.length,
          },
        },
      );
      _sheetIdentifierController.clear();
      await _load();
      if (mounted) {
        _message('تم رفع ورقة الطالب وتسجيلها في قائمة المعالجة.');
      }
    } on StorageException catch (_) {
      if (mounted) {
        _message('رفض تخزين الصورة. تحقق من حالة الامتحان ودورك وحجم الملف.');
      }
    } on PostgrestException catch (error) {
      if (mounted) {
        _message(
          error.message.contains('OMR_STUDENT_SHEET_EXISTS')
              ? 'لدى الطالب ورقة نشطة مسجلة لهذا الامتحان.'
              : error.message.contains('OMR_STUDENT_NOT_ENROLLED')
                  ? 'الطالب غير مسجل في صف الامتحان.'
                  : error.message.contains('OMR_EXAM_NOT_OPEN')
                      ? 'الامتحان غير مفتوح لاستقبال الأوراق.'
                      : 'تم تخزين الصورة لكن رفض تسجيلها. راجع رقم الورقة والعضوية والصلاحيات.',
        );
      }
    } catch (_) {
      if (mounted) {
        _message('تعذر إكمال تسجيل الورقة. قد تبقى الصورة مرفوعة دون سجل؛ راجع قائمة التخزين قبل إعادة الرفع.');
      }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  Future<void> _reviewSubmission(Map<String, dynamic> submission) async {
    if (!_canReview || _busy) { return; }

    try {
      final exam = _exams.firstWhere((row) => row['id'] == _examId);
      final questions = List<Map<String, dynamic>>.from(
        await _db
            .from('exam_questions')
            .select('id,sequence_number,points,answer_key,question_snapshot')
            .eq('institution_id', widget.institutionId)
            .eq('exam_id', exam['id'] as String)
            .order('sequence_number'),
      );
      final marks = List<Map<String, dynamic>>.from(
        await _db
            .from('omr_answer_marks')
            .select('exam_question_id,detected_answer,confidence,is_correct,review_status')
            .eq('institution_id', widget.institutionId)
            .eq('submission_id', submission['id'] as String),
      );
      final marksByQuestion = {
        for (final mark in marks) mark['exam_question_id'] as String: mark,
      };
      final selectedByQuestion = <String, String?>{};
      for (final question in questions) {
        final questionId = question['id'] as String;
        final mark = marksByQuestion[questionId];
        final detection = mark?['detected_answer'] as Map<String, dynamic>? ?? {};
        selectedByQuestion[questionId] =
            detection['selected_option_key']?.toString();
      }

      final reviewedAnswers = await showDialog<List<Map<String, dynamic>>>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text('مراجعة ورقة ' + submission['sheet_identifier'].toString()),
            content: SizedBox(
              width: 620,
              height: 540,
              child: ListView(
                children: questions.map((question) {
                  final questionId = question['id'] as String;
                  final snapshot = question['question_snapshot'] as Map<String, dynamic>? ?? {};
                  final options = snapshot['options'] is List
                      ? List<Map<String, dynamic>>.from(snapshot['options'] as List)
                      : <Map<String, dynamic>>[];
                  final selected = selectedByQuestion[questionId];
                  final mark = marksByQuestion[questionId];
                  final confidence = (mark?['confidence'] as num?)?.toDouble();
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            question['sequence_number'].toString() + '. ' +
                                (snapshot['prompt']?.toString() ?? 'سؤال'),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'ثقة القراءة: ' +
                                (confidence == null
                                    ? 'غير متاحة'
                                    : (confidence * 100).toStringAsFixed(1) + '%'),
                          ),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<String?>(
                            initialValue: selected,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'الإجابة بعد المراجعة',
                            ),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('إجابة فارغة / لم يختر الطالب'),
                              ),
                              ...options.map((option) => DropdownMenuItem<String?>(
                                    value: option['option_key'] as String,
                                    child: Text(
                                      option['option_key'].toString() + '. ' +
                                          option['option_text'].toString(),
                                    ),
                                  )),
                            ],
                            onChanged: (value) {
                              setDialogState(() {
                                selectedByQuestion[questionId] = value;
                              });
                            },
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(
                  dialogContext,
                  questions.map((question) => {
                        'exam_question_id': question['id'],
                        'selected_option_key': selectedByQuestion[question['id']],
                      }).toList(),
                ),
                child: const Text('اعتماد التصحيح'),
              ),
            ],
          ),
        ),
      );
      if (reviewedAnswers == null) { return; }

      setState(() => _busy = true);
      await _db.rpc<Map<String, dynamic>>(
        'review_omr_submission',
        params: {
          'p_institution_id': widget.institutionId,
          'p_submission_id': submission['id'],
          'p_answers': reviewedAnswers,
          'p_decision': 'approve',
        },
      );
      await _load();
      if (mounted) {
        _message('تم اعتماد درجة الطالب بعد المراجعة البشرية.');
      }
    } on PostgrestException catch (error) {
      if (mounted) {
        _message(
          error.message.contains('OMR_REVIEW_FORBIDDEN')
              ? 'صلاحية اعتماد التصحيح متاحة للإدارة ومسؤول الامتحانات فقط.'
              : 'تعذر اعتماد المراجعة. تحقق من كل إجابة وحالة النتيجة.',
        );
      }
    } catch (_) {
      if (mounted) { _message('تعذر فتح مراجعة ورقة الإجابة.'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  Future<void> _rejectSubmission(Map<String, dynamic> submission) async {
    if (!_canReview || _busy) { return; }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('رفض ورقة الإجابة'),
        content: Text(
          'سيتم رفض الورقة ' + submission['sheet_identifier'].toString() +
              ' وعدم اعتماد نتيجتها. هل تريد المتابعة؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('رفض الورقة'),
          ),
        ],
      ),
    );
    if (confirmed != true) { return; }

    setState(() => _busy = true);
    try {
      await _db.rpc<Map<String, dynamic>>(
        'review_omr_submission',
        params: {
          'p_institution_id': widget.institutionId,
          'p_submission_id': submission['id'],
          'p_answers': <Map<String, dynamic>>[],
          'p_decision': 'reject',
        },
      );
      await _load();
      if (mounted) { _message('تم رفض ورقة الإجابة.'); }
    } on PostgrestException catch (_) {
      if (mounted) { _message('تعذر رفض الورقة أو أن حالتها نهائية بالفعل.'); }
    } catch (_) {
      if (mounted) { _message('تعذر رفض الورقة.'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  String _sourceLabel(String source) => switch (source) {
        'android_camera' => 'كاميرا Android',
        'windows_scanner' => 'ماسح Windows',
        'manual_import' => 'استيراد يدوي',
        _ => source,
      };

  String _statusLabel(String status) => switch (status) {
        'queued' => 'في انتظار المعالجة',
        'processing' => 'قيد المعالجة',
        'review_required' => 'تحتاج مراجعة',
        'graded' => 'تم التصحيح الآلي',
        'approved' => 'معتمدة',
        'rejected' => 'مرفوضة',
        'duplicate' => 'مكررة',
        _ => status,
      };

  String _newIdempotencyKey() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    final suffix = bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
    return 'omr-' + DateTime.now().microsecondsSinceEpoch.toString() + '-' + suffix;
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) {
    final selectedExam = _exams.where((row) => row['id'] == _examId).toList();
    final exam = selectedExam.isEmpty ? null : selectedExam.first;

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
                      'التصحيح الآلي OMR',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: SeasColors.navy,
                      ),
                    ),
                    Text('رفع أوراق الإجابة وتتبع المعالجة ومراجعة الدرجات.'),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'تحديث',
                onPressed: _loading || _busy ? null : _load,
                icon: const Icon(Icons.refresh),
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
                        if (_exams.isEmpty)
                          const Card(
                            child: Padding(
                              padding: EdgeInsets.all(18),
                              child: Text(
                                'لا توجد امتحانات OMR مجدولة أو قيد التنفيذ. أنشئ امتحاناً من وحدة الامتحانات ثم افتحه لاستقبال الأوراق.',
                              ),
                            ),
                          )
                        else
                          DropdownButtonFormField<String>(
                            initialValue: _examId,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'الامتحان'),
                            items: _exams.map((row) => DropdownMenuItem<String>(
                              value: row['id'] as String,
                              child: Text(
                                row['title'].toString() + ' • ' +
                                    (row['status'] == 'in_progress' ? 'جارٍ' : 'مجدول'),
                              ),
                            )).toList(),
                            onChanged: _busy ? null : _selectExam,
                          ),
                        if (exam != null && _canUpload) ...[
                          const SizedBox(height: 14),
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const Text(
                                    'استقبال ورقة إجابة',
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  DropdownButtonFormField<String>(
                                    initialValue: _studentId,
                                    isExpanded: true,
                                    decoration: const InputDecoration(
                                      labelText: 'الطالب المسجل في صف الامتحان',
                                    ),
                                    items: _students.map((row) => DropdownMenuItem<String>(
                                      value: row['id'] as String,
                                      child: Text(
                                        row['full_name'].toString() + ' • ' +
                                            row['student_number'].toString(),
                                      ),
                                    )).toList(),
                                    onChanged: _busy
                                        ? null
                                        : (value) => setState(() => _studentId = value),
                                  ),
                                  const SizedBox(height: 10),
                                  TextField(
                                    controller: _sheetIdentifierController,
                                    enabled: !_busy,
                                    decoration: const InputDecoration(
                                      labelText: 'رقم ورقة الإجابة / رقم الجلوس',
                                      hintText: 'مثال: 10425',
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 10,
                                    children: [
                                      if (Platform.isAndroid)
                                        ElevatedButton.icon(
                                          onPressed: _busy || _students.isEmpty
                                              ? null
                                              : () => _selectFileAndUpload(useCamera: true),
                                          icon: const Icon(Icons.photo_camera_outlined),
                                          label: const Text('التقاط بالكاميرا'),
                                        ),
                                      OutlinedButton.icon(
                                        onPressed: _busy || _students.isEmpty
                                            ? null
                                            : () => _selectFileAndUpload(useCamera: false),
                                        icon: Icon(
                                          Platform.isWindows
                                              ? Icons.document_scanner_outlined
                                              : Icons.image_outlined,
                                        ),
                                        label: Text(
                                          Platform.isWindows
                                              ? 'استيراد صورة الماسح'
                                              : 'اختيار صورة',
                                        ),
                                      ),
                                    ],
                                  ),
                                  const Padding(
                                    padding: EdgeInsets.only(top: 10),
                                    child: Text(
                                      'الصور المدعومة JPG وPNG وWEBP، بحد أقصى 12 ميجابايت. لا تستخدم رقم الورقة نفسه لطالب آخر في الامتحان.',
                                      style: TextStyle(color: SeasColors.muted),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        Text(
                          'أوراق الامتحان: ' + _submissions.length.toString(),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (_submissions.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('لم تُسجل أوراق إجابة لهذا الامتحان بعد.'),
                          ),
                        ..._submissions.map(_submissionCard),
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _submissionCard(Map<String, dynamic> submission) {
    final status = submission['processing_status'] as String;
    final score = submission['detected_score'] as num?;
    final isFinal = status == 'approved' || status == 'rejected' || status == 'duplicate';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.description_outlined, color: SeasColors.teal),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    submission['student_name'].toString(),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Chip(label: Text(_statusLabel(status))),
              ],
            ),
            Text(
              'رقم الورقة: ' + submission['sheet_identifier'].toString() +
                  ' • الرقم الأكاديمي: ' + submission['student_number'].toString(),
            ),
            Text(
              _sourceLabel(submission['source'] as String) +
                  ' • ' + submission['captured_at'].toString(),
              style: const TextStyle(color: SeasColors.muted),
            ),
            if (score != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'الدرجة المكتشفة: ' + score.toString(),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            if (_canReview && !isFinal && (status == 'review_required' || status == 'graded'))
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  ElevatedButton(
                    onPressed: _busy ? null : () => _reviewSubmission(submission),
                    child: const Text('مراجعة واعتماد'),
                  ),
                  TextButton(
                    onPressed: _busy ? null : () => _rejectSubmission(submission),
                    child: const Text('رفض الورقة'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
