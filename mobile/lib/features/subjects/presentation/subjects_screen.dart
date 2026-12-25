import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/seas_theme.dart';
import '../domain/subject_permissions.dart';

class SubjectsScreen extends StatefulWidget {
  const SubjectsScreen({
    required this.institutionId,
    required this.roles,
    super.key,
  });

  final String institutionId;
  final Set<String> roles;

  @override
  State<SubjectsScreen> createState() => _SubjectsScreenState();
}

class _SubjectsScreenState extends State<SubjectsScreen> {
  SupabaseClient get _db => Supabase.instance.client;
  List<Map<String, dynamic>> _subjects = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  bool get _canManage => SubjectPermissions.canManage(widget.roles);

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
      final rows = await _db
          .from('subjects')
          .select('id,name,code,is_active')
          .eq('institution_id', widget.institutionId)
          .order('name');
      if (!mounted) { return; }
      setState(() {
        _subjects = List<Map<String, dynamic>>.from(rows);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل المواد الدراسية. تحقق من الاتصال والصلاحيات.';
      });
    }
  }

  Future<void> _addSubject() async {
    if (!_canManage || _busy) { return; }
    final nameController = TextEditingController();
    final codeController = TextEditingController();
    var validation = '';

    final input = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('إضافة مادة دراسية'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'اسم المادة',
                    hintText: 'مثال: الرياضيات',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: codeController,
                  decoration: const InputDecoration(
                    labelText: 'رمز المادة (اختياري)',
                    hintText: 'مثال: MATH',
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
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () {
                final name = nameController.text.trim();
                final code = codeController.text.trim().toUpperCase();
                if (name.isEmpty || name.length > 120) {
                  setDialogState(() => validation = 'أدخل اسماً من حرف إلى 120 حرفاً.');
                  return;
                }
                if (code.length > 24) {
                  setDialogState(() => validation = 'رمز المادة لا يتجاوز 24 حرفاً.');
                  return;
                }
                Navigator.pop(dialogContext, {'name': name, 'code': code});
              },
              child: const Text('حفظ المادة'),
            ),
          ],
        ),
      ),
    );
    nameController.dispose();
    codeController.dispose();
    if (input == null) { return; }

    setState(() => _busy = true);
    try {
      await _db.from('subjects').insert({
        'institution_id': widget.institutionId,
        'name': input['name'],
        'code': input['code']!.isEmpty ? null : input['code'],
        'is_active': true,
      });
      await _load();
      if (mounted) { _message('تمت إضافة المادة الدراسية.'); }
    } on PostgrestException catch (error) {
      if (mounted) {
        _message(
          error.code == '23505'
              ? 'اسم أو رمز المادة مستخدم مسبقاً.'
              : error.code == '42501'
                  ? 'لا تملك صلاحية إضافة المواد.'
                  : 'رفضت قاعدة البيانات إضافة المادة.',
        );
      }
    } catch (_) {
      if (mounted) { _message('تعذر إضافة المادة.'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  Future<void> _setActive(Map<String, dynamic> subject, bool active) async {
    if (!_canManage || _busy || subject['is_active'] == active) { return; }
    setState(() => _busy = true);
    try {
      await _db
          .from('subjects')
          .update({'is_active': active})
          .eq('institution_id', widget.institutionId)
          .eq('id', subject['id'] as String);
      await _load();
      if (mounted) {
        _message(
          active
              ? 'تم تفعيل المادة.'
              : 'تم إيقاف المادة الجديدة مع الاحتفاظ بالسجلات والتكليفات السابقة.',
        );
      }
    } on PostgrestException catch (_) {
      if (mounted) { _message('لا تملك صلاحية تغيير حالة المادة.'); }
    } catch (_) {
      if (mounted) { _message('تعذر تحديث المادة.'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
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
                      'المواد الدراسية',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: SeasColors.navy,
                      ),
                    ),
                    Text('إدارة المواد المستخدمة في التكليفات والواجبات والامتحانات.'),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'تحديث',
                onPressed: _loading || _busy ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
              if (_canManage)
                ElevatedButton.icon(
                  onPressed: _loading || _busy ? null : _addSubject,
                  icon: const Icon(Icons.add),
                  label: const Text('مادة جديدة'),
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
                          'المواد: ' + _subjects.length.toString(),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (_subjects.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('لا توجد مواد. أضف المواد أولاً قبل تكليف المعلمين.'),
                          ),
                        ..._subjects.map(_subjectCard),
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _subjectCard(Map<String, dynamic> subject) {
    final active = subject['is_active'] == true;
    final code = subject['code']?.toString();
    return Card(
      child: ListTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFE9F5F5),
          child: Icon(Icons.menu_book_outlined, color: SeasColors.navy),
        ),
        title: Text(subject['name'] as String),
        subtitle: Text(
          code == null || code.isEmpty ? 'بدون رمز' : 'الرمز: ' + code,
        ),
        trailing: _canManage
            ? Switch(
                value: active,
                onChanged: _busy ? null : (value) => _setActive(subject, value),
              )
            : Chip(label: Text(active ? 'نشطة' : 'متوقفة')),
      ),
    );
  }
}
