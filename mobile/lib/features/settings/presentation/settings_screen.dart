import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/seas_theme.dart';
import '../domain/institution_settings_permissions.dart';

class InstitutionSettingsScreen extends StatefulWidget {
  const InstitutionSettingsScreen({
    required this.institutionId,
    required this.roles,
    super.key,
  });

  final String institutionId;
  final Set<String> roles;

  @override
  State<InstitutionSettingsScreen> createState() =>
      _InstitutionSettingsScreenState();
}

class _InstitutionSettingsScreenState extends State<InstitutionSettingsScreen> {
  SupabaseClient get _db => Supabase.instance.client;

  final _name = TextEditingController();
  final _slug = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _website = TextEditingController();
  final _address = TextEditingController();

  static const _timezones = [
    'Asia/Aden',
    'Asia/Riyadh',
    'Asia/Dubai',
    'Africa/Cairo',
    'UTC',
  ];

  String _country = 'YE';
  String _timezone = 'Asia/Aden';
  String? _logoPath;
  bool _loading = true;
  bool _saving = false;
  bool _uploading = false;
  String? _error;
  String? _notice;

  bool get _canManage =>
      InstitutionSettingsPermissions.canManage(widget.roles);

  String? get _logoUrl {
    final path = _logoPath;
    return path == null || path.isEmpty
        ? null
        : _db.storage.from('institution-logos').getPublicUrl(path);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _slug.dispose();
    _phone.dispose();
    _email.dispose();
    _website.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final row = await _db
          .from('institutions')
          .select(
            'name,slug,country_code,timezone,logo_path,contact_phone,contact_email,website_url,address',
          )
          .eq('id', widget.institutionId)
          .single();
      if (!mounted) { return; }
      setState(() {
        _name.text = row['name']?.toString() ?? '';
        _slug.text = row['slug']?.toString() ?? '';
        _country = row['country_code']?.toString() ?? 'YE';
        _timezone = row['timezone']?.toString() ?? 'Asia/Aden';
        _logoPath = row['logo_path']?.toString();
        _phone.text = row['contact_phone']?.toString() ?? '';
        _email.text = row['contact_email']?.toString() ?? '';
        _website.text = row['website_url']?.toString() ?? '';
        _address.text = row['address']?.toString() ?? '';
        _loading = false;
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل إعدادات المؤسسة أو لم تُطبق ترحيلات الإعدادات.';
      });
    }
  }

  Future<void> _save() async {
    if (!_canManage || _saving || _uploading) { return; }
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    final email = _email.text.trim().toLowerCase();
    final website = _website.text.trim();
    final address = _address.text.trim();

    if (name.length < 2 || name.length > 160) {
      _message('اسم المؤسسة يجب أن يكون بين حرفين و160 حرفاً.');
      return;
    }
    if (phone.length > 40 ||
        email.length > 254 ||
        website.length > 300 ||
        address.length > 500) {
      _message('أحد حقول الاتصال تجاوز الحد المسموح به.');
      return;
    }
    if (email.isNotEmpty &&
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      _message('أدخل بريداً إلكترونياً صحيحاً.');
      return;
    }
    if (website.isNotEmpty) {
      final uri = Uri.tryParse(website);
      if (uri == null ||
          !uri.hasAuthority ||
          !['http', 'https'].contains(uri.scheme)) {
        _message('أدخل رابطاً يبدأ بـ http:// أو https://.');
        return;
      }
    }

    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      await _db
          .from('institutions')
          .update({
            'name': name,
            'country_code': _country,
            'timezone': _timezone,
            'contact_phone': phone.isEmpty ? null : phone,
            'contact_email': email.isEmpty ? null : email,
            'website_url': website.isEmpty ? null : website,
            'address': address.isEmpty ? null : address,
          })
          .eq('id', widget.institutionId);
      if (!mounted) { return; }
      setState(() {
        _saving = false;
        _notice = 'تم حفظ إعدادات المؤسسة.';
      });
    } on PostgrestException catch (error) {
      if (!mounted) { return; }
      setState(() {
        _saving = false;
        _error = error.code == '42501'
            ? 'لا تملك صلاحية تعديل إعدادات المؤسسة.'
            : 'رفضت قاعدة البيانات حفظ الإعدادات.';
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _saving = false;
        _error = 'تعذر حفظ إعدادات المؤسسة.';
      });
    }
  }

  Future<void> _uploadLogo() async {
    if (!_canManage || _saving || _uploading) { return; }
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
        withData: true,
      );
      if (result == null || result.files.isEmpty) { return; }
      final file = result.files.single;
      final bytes = file.bytes;
      final extension = file.extension?.toLowerCase();
      if (bytes == null || bytes.isEmpty || bytes.length > 3 * 1024 * 1024) {
        _message('تعذر قراءة الصورة أو تجاوزت 3 ميجابايت.');
        return;
      }
      final mime = switch (extension) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => null,
      };
      if (mime == null || !_validImage(bytes, extension!)) {
        _message('استخدم صورة JPG أو PNG أو WEBP صحيحة.');
        return;
      }

      final previous = _logoPath;
      final ext = extension == 'jpeg' ? 'jpg' : extension;
      final path = widget.institutionId + '/logo.' + ext;
      setState(() {
        _uploading = true;
        _error = null;
        _notice = null;
      });
      await _db.storage.from('institution-logos').uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(contentType: mime, upsert: true),
      );
      try {
        await _db
            .from('institutions')
            .update({'logo_path': path})
            .eq('id', widget.institutionId);
      } catch (_) {
        await _db.storage.from('institution-logos').remove([path]);
        rethrow;
      }
      if (previous != null && previous != path) {
        try {
          await _db.storage.from('institution-logos').remove([previous]);
        } catch (_) {
          // The new logo is already referenced by the institution.
        }
      }
      if (!mounted) { return; }
      setState(() {
        _logoPath = path;
        _uploading = false;
        _notice = 'تم تحديث شعار المؤسسة.';
      });
    } on StorageException catch (_) {
      if (!mounted) { return; }
      setState(() {
        _uploading = false;
        _error = 'رفض مخزن الملفات رفع الشعار.';
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _uploading = false;
        _error = 'تعذر رفع شعار المؤسسة.';
      });
    }
  }

  Future<void> _removeLogo() async {
    final path = _logoPath;
    if (!_canManage || path == null || _saving || _uploading) { return; }
    setState(() => _uploading = true);
    try {
      await _db
          .from('institutions')
          .update({'logo_path': null})
          .eq('id', widget.institutionId);
      try {
        await _db.storage.from('institution-logos').remove([path]);
      } catch (_) {
        // Removing the database reference is the important operation.
      }
      if (!mounted) { return; }
      setState(() {
        _logoPath = null;
        _uploading = false;
        _notice = 'تمت إزالة شعار المؤسسة.';
      });
    } catch (_) {
      if (!mounted) { return; }
      setState(() {
        _uploading = false;
        _error = 'تعذر إزالة شعار المؤسسة.';
      });
    }
  }

  bool _validImage(List<int> bytes, String extension) {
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
    return bytes.length >= 12 &&
        String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP';
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    String? hint,
    TextInputType? keyboardType,
    int maxLines = 1,
    bool readOnly = false,
  }) {
    return TextField(
      controller: controller,
      readOnly: readOnly,
      enabled: readOnly || (_canManage && !_saving),
      keyboardType: keyboardType,
      maxLines: maxLines,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
      ),
    );
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(value), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final path = _logoPath;
    final logoUrl = path == null
        ? null
        : _db.storage.from('institution-logos').getPublicUrl(path);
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
                      'إعدادات المؤسسة',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: SeasColors.navy,
                      ),
                    ),
                    Text('الهوية البصرية وبيانات الاتصال والوقت المحلي.'),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'تحديث',
                onPressed: _loading || _saving || _uploading ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null && _name.text.isEmpty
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
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Row(
                              children: [
                                Container(
                                  width: 104,
                                  height: 104,
                                  decoration: BoxDecoration(
                                    color: SeasColors.canvas,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: SeasColors.border),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: logoUrl == null
                                      ? const Icon(
                                          Icons.account_balance_outlined,
                                          size: 42,
                                          color: SeasColors.navy,
                                        )
                                      : Image.network(
                                          logoUrl,
                                          fit: BoxFit.contain,
                                          errorBuilder: (_, _, _) => const Icon(
                                            Icons.broken_image_outlined,
                                            color: SeasColors.muted,
                                          ),
                                        ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'شعار المؤسسة',
                                        style: TextStyle(fontWeight: FontWeight.bold),
                                      ),
                                      const SizedBox(height: 6),
                                      const Text(
                                        'PNG أو JPG أو WEBP، حتى 3 ميجابايت.',
                                        style: TextStyle(color: SeasColors.muted),
                                      ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 8,
                                        children: [
                                          OutlinedButton.icon(
                                            onPressed: !_canManage ||
                                                    _saving ||
                                                    _uploading
                                                ? null
                                                : _uploadLogo,
                                            icon: const Icon(Icons.upload_outlined),
                                            label: Text(
                                              _uploading ? 'جارٍ الرفع...' : 'رفع شعار',
                                            ),
                                          ),
                                          if (logoUrl != null)
                                            TextButton(
                                              onPressed: !_canManage ||
                                                      _saving ||
                                                      _uploading
                                                  ? null
                                                  : _removeLogo,
                                              child: const Text('إزالة'),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Text(
                                  'البيانات الأساسية',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                    color: SeasColors.navy,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                _field('اسم المؤسسة', _name),
                                const SizedBox(height: 12),
                                _field('رمز النطاق (للقراءة فقط)', _slug, readOnly: true),
                                const SizedBox(height: 12),
                                DropdownButtonFormField<String>(
                                  initialValue: _country,
                                  decoration: const InputDecoration(
                                    labelText: 'الدولة',
                                    border: OutlineInputBorder(),
                                  ),
                                  items: const [
                                    DropdownMenuItem(value: 'YE', child: Text('اليمن')),
                                    DropdownMenuItem(value: 'SA', child: Text('السعودية')),
                                    DropdownMenuItem(value: 'AE', child: Text('الإمارات')),
                                    DropdownMenuItem(value: 'EG', child: Text('مصر')),
                                  ],
                                  onChanged: _canManage && !_saving
                                      ? (value) {
                                          if (value != null) {
                                            setState(() => _country = value);
                                          }
                                        }
                                      : null,
                                ),
                                const SizedBox(height: 12),
                                DropdownButtonFormField<String>(
                                  initialValue: _timezone,
                                  decoration: const InputDecoration(
                                    labelText: 'المنطقة الزمنية',
                                    border: OutlineInputBorder(),
                                  ),
                                  items: _timezones
                                      .map((value) => DropdownMenuItem<String>(
                                            value: value,
                                            child: Text(value),
                                          ))
                                      .toList(),
                                  onChanged: _canManage && !_saving
                                      ? (value) {
                                          if (value != null) {
                                            setState(() => _timezone = value);
                                          }
                                        }
                                      : null,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Text(
                                  'بيانات الاتصال',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                    color: SeasColors.navy,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                _field('رقم الهاتف', _phone, keyboardType: TextInputType.phone),
                                const SizedBox(height: 12),
                                _field('البريد الإلكتروني', _email, keyboardType: TextInputType.emailAddress),
                                const SizedBox(height: 12),
                                _field(
                                  'الموقع الإلكتروني',
                                  _website,
                                  keyboardType: TextInputType.url,
                                  hint: 'https://example.edu',
                                ),
                                const SizedBox(height: 12),
                                _field('العنوان', _address, maxLines: 3),
                              ],
                            ),
                          ),
                        ),
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 14),
                            child: Text(
                              _error!,
                              style: const TextStyle(color: Color(0xFFB42318)),
                            ),
                          ),
                        if (_notice != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 14),
                            child: Text(
                              _notice!,
                              style: const TextStyle(color: SeasColors.teal),
                            ),
                          ),
                        if (_canManage)
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 16, bottom: 24),
                              child: ElevatedButton.icon(
                                onPressed: _saving || _uploading ? null : _save,
                                icon: _saving
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.save_outlined),
                                label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ الإعدادات'),
                              ),
                            ),
                          ),
                      ],
                    ),
        ),
      ],
    );
  }
}
