import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/seas_theme.dart';
import '../domain/user_management_permissions.dart';

class UserManagementScreen extends StatefulWidget {
  const UserManagementScreen({
    required this.institutionId,
    required this.roles,
    super.key,
  });

  final String institutionId;
  final Set<String> roles;

  @override
  State<UserManagementScreen> createState() => _UserManagementScreenState();
}

class _UserManagementScreenState extends State<UserManagementScreen> {
  SupabaseClient get _db => Supabase.instance.client;

  List<Map<String, dynamic>> _members = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  bool get _canManage => UserManagementPermissions.canManage(widget.roles);

  static const _assignableRoles = [
    'institution_admin',
    'school_admin',
    'registrar',
    'teacher',
    'finance',
    'exam_officer',
    'student',
    'guardian',
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_canManage) {
      setState(() {
        _loading = false;
        _error = 'إدارة عضويات المؤسسة متاحة لمدير المؤسسة فقط.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await _db.rpc<List<dynamic>>(
        'list_institution_members',
        params: {'p_institution_id': widget.institutionId},
      );
      final rows = List<Map<String, dynamic>>.from(response as List);
      if (!mounted) { return; }
      setState(() {
        _members = rows;
        _loading = false;
      });
    } on PostgrestException catch (error) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = error.message.contains('MEMBER_LIST_FORBIDDEN')
            ? 'لا تملك صلاحية عرض عضويات المؤسسة.'
            : 'تعذر تحميل أعضاء المؤسسة.';
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل أعضاء المؤسسة. تأكد من تطبيق ترحيلات قاعدة البيانات.';
      });
    }
  }

  Future<void> _inviteMember() async {
    if (!_canManage || _busy) { return; }
    final nameController = TextEditingController();
    final emailController = TextEditingController();
    var role = 'teacher';
    var validationMessage = '';

    final input = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('دعوة مستخدم جديد'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'الاسم الكامل'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'البريد الإلكتروني'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: role,
                  decoration: const InputDecoration(labelText: 'الدور داخل المؤسسة'),
                  items: _assignableRoles
                      .map(
                        (value) => DropdownMenuItem<String>(
                          value: value,
                          child: Text(_roleLabel(value)),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => role = value);
                    }
                  },
                ),
                if (validationMessage.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      validationMessage,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Text(
                    'ستُرسل دعوة إلى بريد جديد. لا تُدخل كلمة مرور المستخدم؛ يحددها بنفسه عند قبول الدعوة.',
                    style: TextStyle(color: SeasColors.muted),
                  ),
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
                final email = emailController.text.trim().toLowerCase();
                if (name.length < 2 || name.length > 160) {
                  setDialogState(() => validationMessage = 'أدخل اسماً من حرفين إلى 160 حرفاً.');
                  return;
                }
                if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
                  setDialogState(() => validationMessage = 'أدخل بريداً إلكترونياً صحيحاً.');
                  return;
                }
                Navigator.pop(dialogContext, {
                  'full_name': name,
                  'email': email,
                  'role': role,
                });
              },
              child: const Text('إرسال الدعوة'),
            ),
          ],
        ),
      ),
    );

    nameController.dispose();
    emailController.dispose();
    if (input == null) { return; }

    setState(() => _busy = true);
    try {
      await _db.functions.invoke(
        'invite_institution_member',
        body: {
          'institution_id': widget.institutionId,
          ...input,
        },
      );
      await _load();
      if (mounted) {
        _message('تم إرسال الدعوة وإضافة العضوية بدور ' + _roleLabel(input['role']!));
      }
    } on FunctionException catch (error) {
      if (mounted) {
        final details = error.details?.toString() ?? '';
        _message(
          details.contains('INVITATION_FAILED')
              ? 'تعذر إرسال الدعوة. تحقق من البريد وإعدادات إرسال البريد.'
              : 'تعذر إكمال الدعوة؛ قد يكون البريد مستخدماً مسبقاً أو لم تُنشر الدالة.',
        );
      }
    } catch (_) {
      if (mounted) {
        _message('تعذر إرسال الدعوة. تحقق من نشر invite_institution_member وإعداد أسرارها.');
      }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  Future<void> _updateMembership(
    Map<String, dynamic> member, {
    String? role,
    String? status,
  }) async {
    if (!_canManage || _busy) { return; }
    final membershipId = member['membership_id'] as String;
    setState(() => _busy = true);
    try {
      await _db
          .from('institution_memberships')
          .update({
            if (role != null) 'role': role,
            if (status != null) 'status': status,
          })
          .eq('institution_id', widget.institutionId)
          .eq('id', membershipId);
      await _load();
      if (mounted) { _message('تم تحديث عضوية المستخدم.'); }
    } on PostgrestException catch (error) {
      if (mounted) {
        _message(
          error.message.contains('LAST_INSTITUTION_ADMIN')
              ? 'لا يمكن تعطيل أو تغيير دور آخر مدير مؤسسة نشط.'
              : 'رفضت قاعدة البيانات تحديث العضوية؛ تحقق من الدور والبيانات.',
        );
      }
    } catch (_) {
      if (mounted) { _message('تعذر تحديث العضوية.'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  String _roleLabel(String value) => switch (value) {
        'institution_admin' => 'مدير المؤسسة',
        'school_admin' => 'مدير المدرسة',
        'registrar' => 'المسجل / شؤون الطلاب',
        'teacher' => 'معلم',
        'finance' => 'مسؤول المالية',
        'exam_officer' => 'مسؤول الامتحانات',
        'student' => 'طالب',
        'guardian' => 'ولي أمر',
        _ => value,
      };

  String _statusLabel(String value) => switch (value) {
        'active' => 'نشط',
        'inactive' => 'غير نشط',
        'suspended' => 'موقوف',
        _ => value,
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
                      'المستخدمون والصلاحيات',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: SeasColors.navy,
                      ),
                    ),
                    Text('دعوة الحسابات وإدارة أدوار المؤسسة وحالة العضوية.'),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'تحديث',
                onPressed: _loading || _busy ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _loading || _busy ? null : _inviteMember,
                icon: const Icon(Icons.person_add_alt_1_outlined),
                label: const Text('دعوة مستخدم'),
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
                          'عدد العضويات: ' + _members.length.toString(),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (_members.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('لا توجد عضويات في المؤسسة حتى الآن.'),
                          ),
                        ..._members.map(_memberCard),
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _memberCard(Map<String, dynamic> member) {
    final fullName = member['full_name']?.toString() ?? 'مستخدم';
    final email = member['email']?.toString() ?? '—';
    final currentRole = member['role'] as String;
    final currentStatus = member['status'] as String;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const CircleAvatar(
                  backgroundColor: Color(0xFFE9F5F5),
                  child: Icon(Icons.person_outline, color: SeasColors.navy),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(fullName, style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text(email, style: const TextStyle(color: SeasColors.muted)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 220,
                  child: DropdownButtonFormField<String>(
                    initialValue: currentRole,
                    decoration: const InputDecoration(
                      labelText: 'الدور',
                      isDense: true,
                    ),
                    items: _assignableRoles
                        .map(
                          (value) => DropdownMenuItem<String>(
                            value: value,
                            child: Text(_roleLabel(value)),
                          ),
                        )
                        .toList(),
                    onChanged: _busy
                        ? null
                        : (value) {
                            if (value != null && value != currentRole) {
                              _updateMembership(member, role: value);
                            }
                          },
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: DropdownButtonFormField<String>(
                    initialValue: currentStatus,
                    decoration: const InputDecoration(
                      labelText: 'حالة العضوية',
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(value: 'active', child: Text('نشط')),
                      DropdownMenuItem(value: 'inactive', child: Text('غير نشط')),
                      DropdownMenuItem(value: 'suspended', child: Text('موقوف')),
                    ],
                    onChanged: _busy
                        ? null
                        : (value) {
                            if (value != null && value != currentStatus) {
                              _updateMembership(member, status: value);
                            }
                          },
                  ),
                ),
                Chip(label: Text(_statusLabel(currentStatus))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
