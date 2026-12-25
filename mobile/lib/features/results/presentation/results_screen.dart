import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/seas_theme.dart';
import '../domain/results_permissions.dart';

class ResultsScreen extends StatefulWidget {
  const ResultsScreen({
    required this.institutionId,
    required this.roles,
    super.key,
  });

  final String institutionId;
  final Set<String> roles;

  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen> {
  SupabaseClient get _db => Supabase.instance.client;
  List<Map<String, dynamic>> _results = [];
  bool _loading = true;
  String? _error;

  bool get _canView => ResultsPermissions.canView(widget.roles);
  bool get _isPortal => widget.roles.contains('student') || widget.roles.contains('guardian');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_canView) {
      setState(() {
        _loading = false;
        _error = 'هذه الوحدة غير متاحة لدور حسابك.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      var query = _db
          .from('exam_results')
          .select(
            'id,exam_id,student_id,raw_score,final_score,status,grading_version,published_at,created_at',
          )
          .eq('institution_id', widget.institutionId);
      if (_isPortal) {
        query = query.eq('status', 'published');
      }
      final rawResults = List<Map<String, dynamic>>.from(
        await query.order('created_at', ascending: false).limit(500),
      );
      final examIds = rawResults.map((row) => row['exam_id'] as String).toSet().toList();
      final studentIds = rawResults.map((row) => row['student_id'] as String).toSet().toList();

      final exams = examIds.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('exams')
                  .select('id,title,subject_id')
                  .eq('institution_id', widget.institutionId)
                  .inFilter('id', examIds),
            );
      final students = studentIds.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('student_profiles')
                  .select('id,full_name,student_number')
                  .eq('institution_id', widget.institutionId)
                  .inFilter('id', studentIds),
            );
      final subjectIds = exams.map((row) => row['subject_id'] as String).toSet().toList();
      final subjects = subjectIds.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await _db
                  .from('subjects')
                  .select('id,name')
                  .eq('institution_id', widget.institutionId)
                  .inFilter('id', subjectIds),
            );

      final examIndex = {for (final row in exams) row['id']: row};
      final studentIndex = {for (final row in students) row['id']: row};
      final subjectIndex = {for (final row in subjects) row['id']: row};
      final results = rawResults.map((row) {
        final exam = examIndex[row['exam_id']];
        final student = studentIndex[row['student_id']];
        return {
          ...row,
          'exam_title': exam?['title'] ?? 'امتحان',
          'subject_name': subjectIndex[exam?['subject_id']]?['name'] ?? '—',
          'student_name': student?['full_name'] ?? 'طالب',
          'student_number': student?['student_number'] ?? '—',
        };
      }).toList();

      if (!mounted) { return; }
      setState(() {
        _results = results;
        _loading = false;
      });
    } on PostgrestException catch (error) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = error.code == '42501'
            ? 'لا تملك صلاحية عرض هذه النتائج.'
            : 'تعذر تحميل النتائج من قاعدة البيانات.';
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل النتائج. تحقق من الاتصال والصلاحيات.';
      });
    }
  }

  String _statusLabel(String status) => switch (status) {
        'pending' => 'بانتظار المراجعة',
        'review_required' => 'تحتاج مراجعة',
        'approved' => 'معتمدة',
        'published' => 'منشورة',
        'excluded' => 'مستبعدة',
        _ => status,
      };

  String _scoreLabel(Map<String, dynamic> result) {
    final finalScore = result['final_score'] as num?;
    if (result['status'] == 'excluded') { return 'مستبعدة'; }
    if (finalScore == null) { return 'لم تعتمد بعد'; }
    return finalScore.toString() + ' / ' + (result['raw_score'] as num).toString();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isPortal ? 'نتائجي' : 'النتائج والدرجات',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: SeasColors.navy,
                      ),
                    ),
                    Text(
                      _isPortal
                          ? 'تعرض هذه الصفحة النتائج التي اعتمدتها المؤسسة ونشرتها فقط.'
                          : 'متابعة الدرجات وحالة اعتمادها قبل النشر.',
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'تحديث',
                onPressed: _loading ? null : _load,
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
                  : _results.isEmpty
                      ? const Center(
                          child: Text('لا توجد نتائج منشورة أو سجلات ضمن صلاحيات الحساب.'),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(24),
                          itemCount: _results.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final result = _results[index];
                            final name = result['student_name'].toString();
                            return Card(
                              child: ListTile(
                                leading: const CircleAvatar(
                                  backgroundColor: Color(0xFFE9F5F5),
                                  child: Icon(
                                    Icons.assessment_outlined,
                                    color: SeasColors.navy,
                                  ),
                                ),
                                title: Text(
                                  result['exam_title'].toString(),
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                                subtitle: Text(
                                  (result['subject_name'] as String) +
                                      (_isPortal ? '' : ' • ' + name) +
                                      ' • ' + _statusLabel(result['status'] as String),
                                ),
                                trailing: Text(
                                  _scoreLabel(result),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: SeasColors.navy,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
        ),
      ],
    );
  }
}
