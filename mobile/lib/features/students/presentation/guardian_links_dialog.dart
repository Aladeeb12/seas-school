import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/seas_theme.dart';

class GuardianLinksDialog extends StatefulWidget {
  const GuardianLinksDialog({
    required this.institutionId,
    required this.student,
    super.key,
  });

  final String institutionId;
  final Map<String, dynamic> student;

  @override
  State<GuardianLinksDialog> createState() => _GuardianLinksDialogState();
}

class _GuardianLinksDialogState extends State<GuardianLinksDialog> {
  SupabaseClient get _db => Supabase.instance.client;
  List<Map<String, dynamic>> _guardians = [];
  List<Map<String, dynamic>> _links = [];
  String? _guardianUserId;
  String _relationship = 'father';
  bool _primary = false;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_load);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rawGuardians = await _db.rpc<List<dynamic>>(
        'list_linkable_guardians',
        params: {'p_institution_id': widget.institutionId},
      );
      final guardians = rawGuardians
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      final rawLinks = List<Map<String, dynamic>>.from(
        await _db
            .from('student_guardians')
            .select('id,guardian_id,relationship,is_primary')
            .eq('institution_id', widget.institutionId)
            .eq('student_id', widget.student['id'] as String)
            .eq('is_active', true)
            .order('is_primary', ascending: false),
      );
      final index = {
        for (final guardian in guardians)
          guardian['guardian_id'] as String: guardian,
      };
      final links = rawLinks.map((link) {
        final guardian = index[link['guardian_id']];
        return {
          ...link,
          'full_name': guardian?['full_name'] ?? 'ولي أمر',
          'phone': guardian?['phone'],
          'email': guardian?['email'],
        };
      }).toList();

      if (!mounted) { return; }
      setState(() {
        _guardians = guardians;
        _links = links;
        if (_guardianUserId == null ||
            !guardians.any((row) => row['user_id'] == _guardianUserId)) {
          _guardianUserId = guardians.isEmpty
              ? null
              : guardians.first['user_id'] as String;
        }
        _loading = false;
      });
    } on PostgrestException catch (error) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = error.message.contains('GUARDIAN_LIST_FORBIDDEN')
            ? 'لا تملك صلاحية إدارة روابط أولياء الأمور.'
            : 'تعذر تحميل أولياء الأمور المرتبطين.';
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل البيانات. تحقق من تطبيق ترحيلات أولياء الأمور.';
      });
    }
  }

  Future<void> _link() async {
    final userId = _guardianUserId;
    if (_saving) { return; }
    if (userId == null) {
      _show('ادعُ حساب ولي الأمر أولاً من وحدة المستخدمين والصلاحيات.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _db.rpc<Map<String, dynamic>>(
        'link_student_guardian',
        params: {
          'p_institution_id': widget.institutionId,
          'p_student_id': widget.student['id'] as String,
          'p_guardian_user_id': userId,
          'p_relationship': _relationship,
          'p_is_primary': _primary,
        },
      );
      if (!mounted) { return; }
      setState(() => _saving = false);
      await _load();
      if (mounted) { _show('تم حفظ علاقة ولي الأمر.'); }
    } on PostgrestException catch (error) {
      if (!mounted) { return; }
      setState(() {
        _saving = false;
        _error = error.message.contains('GUARDIAN_MEMBERSHIP_REQUIRED')
            ? 'الحساب المحدد ليس ولي أمر نشطاً في هذه المؤسسة.'
            : 'رفضت قاعدة البيانات عملية الربط؛ تحقق من الحساب والطالب والصلاحيات.';
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _saving = false;
        _error = 'تعذر ربط ولي الأمر.';
      });
    }
  }

  Future<void> _unlink(Map<String, dynamic> link) async {
    if (_saving) { return; }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('فك ارتباط ولي الأمر'),
        content: Text(
          'سيُوقف وصول ' + link['full_name'].toString() +
              ' إلى بيانات هذا الطالب مع الاحتفاظ بسجل العلاقة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('فك الارتباط'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) { return; }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _db.rpc<Map<String, dynamic>>(
        'unlink_student_guardian',
        params: {
          'p_institution_id': widget.institutionId,
          'p_student_guardian_id': link['id'] as String,
        },
      );
      if (!mounted) { return; }
      setState(() => _saving = false);
      await _load();
      if (mounted) { _show('تم فك الارتباط مع الاحتفاظ بالسجل.'); }
    } on PostgrestException catch (_) {
      if (!mounted) { return; }
      setState(() {
        _saving = false;
        _error = 'تعذر فك الارتباط؛ قد تكون العلاقة أوقفت بالفعل.';
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _saving = false;
        _error = 'تعذر فك الارتباط.';
      });
    }
  }

  String _relationshipLabel(String? value) => switch (value) {
        'father' => 'الأب',
        'mother' => 'الأم',
        'legal_guardian' => 'وصي قانوني',
        'other' => 'صلة أخرى',
        _ => 'غير محدد',
      };

  void _show(String value) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(value), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final studentName = widget.student['full_name']?.toString() ?? 'الطالب';
    return AlertDialog(
      title: Text('أولياء أمور ' + studentName),
      content: SizedBox(
        width: 560,
        child: _loading
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: CircularProgressIndicator(),
                ),
              )
            : ListView(
                shrinkWrap: true,
                children: [
                  const Text(
                    'الأولياء المرتبطون حالياً',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  if (_links.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 14),
                      child: Text('لا يوجد ولي أمر مرتبط بهذا الطالب.'),
                    ),
                  ..._links.map((link) {
                    final phone = link['phone']?.toString();
                    final email = link['email']?.toString();
                    final details = [
                      _relationshipLabel(link['relationship']?.toString()),
                      if (phone != null && phone.isNotEmpty) phone,
                      if (email != null && email.isNotEmpty) email,
                    ].join(' • ');
                    return Card(
                      child: ListTile(
                        leading: Icon(
                          link['is_primary'] == true
                              ? Icons.star
                              : Icons.family_restroom_outlined,
                          color: link['is_primary'] == true
                              ? SeasColors.teal
                              : SeasColors.navy,
                        ),
                        title: Text(link['full_name'] as String),
                        subtitle: Text(
                          details +
                              (link['is_primary'] == true
                                  ? ' • ولي الأمر الأساسي'
                                  : ''),
                        ),
                        trailing: IconButton(
                          tooltip: 'فك الارتباط',
                          onPressed: _saving ? null : () => _unlink(link),
                          icon: const Icon(Icons.link_off_outlined),
                        ),
                      ),
                    );
                  }),
                  const Divider(height: 24),
                  const Text(
                    'ربط حساب ولي أمر',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  if (_guardians.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'لا توجد حسابات أولياء أمور نشطة. ادعُ ولي الأمر من وحدة المستخدمين والصلاحيات أولاً.',
                      ),
                    )
                  else ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: _guardianUserId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'حساب ولي الأمر'),
                      items: _guardians.map((guardian) {
                        final name = guardian['full_name']?.toString() ?? 'ولي أمر';
                        final email = guardian['email']?.toString() ?? '';
                        return DropdownMenuItem<String>(
                          value: guardian['user_id'] as String,
                          child: Text(
                            email.isEmpty ? name : '$name • $email',
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }).toList(),
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _guardianUserId = value),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: _relationship,
                      decoration: const InputDecoration(labelText: 'صلة القرابة'),
                      items: const [
                        DropdownMenuItem(value: 'father', child: Text('الأب')),
                        DropdownMenuItem(value: 'mother', child: Text('الأم')),
                        DropdownMenuItem(
                          value: 'legal_guardian',
                          child: Text('وصي قانوني'),
                        ),
                        DropdownMenuItem(value: 'other', child: Text('صلة أخرى')),
                      ],
                      onChanged: _saving
                          ? null
                          : (value) {
                              if (value != null) {
                                setState(() => _relationship = value);
                              }
                            },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('ولي الأمر الأساسي'),
                      subtitle: const Text(
                        'يسمح النظام بولي أمر أساسي نشط واحد لكل طالب.',
                      ),
                      value: _primary,
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _primary = value),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: ElevatedButton.icon(
                        onPressed: _saving ? null : _link,
                        icon: const Icon(Icons.link),
                        label: const Text('حفظ الربط'),
                      ),
                    ),
                  ],
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        _error!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('إغلاق'),
        ),
        if (_saving)
          const Padding(
            padding: EdgeInsetsDirectional.only(end: 12),
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
      ],
    );
  }
}
