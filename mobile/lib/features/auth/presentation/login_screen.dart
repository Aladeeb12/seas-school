import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/seas_theme.dart';
import '../data/auth_repository.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _busy = false;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (!_formKey.currentState!.validate()) return;
    if (!AppConfig.cloudConfigured) {
      _showMessage('إعداد الاتصال السحابي غير مكتمل في هذه النسخة.');
      return;
    }

    setState(() => _busy = true);
    try {
      await AuthRepository().signIn(
        email: _emailController.text,
        password: _passwordController.text,
      );
      if (mounted) context.go('/app');
    } on AuthException {
      _showMessage('تعذر تسجيل الدخول. تحقق من بيانات الحساب أو تواصل مع مسؤول المؤسسة.');
    } catch (_) {
      _showMessage('تعذر الاتصال بالخدمة. تحقق من الاتصال ثم حاول مجدداً.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _BrandMark(),
                        const SizedBox(height: 28),
                        Text(
                          'تسجيل الدخول',
                          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                color: SeasColors.navy,
                                fontWeight: FontWeight.w800,
                              ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'أدخل بيانات حسابك للوصول إلى مؤسستك التعليمية.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: SeasColors.muted),
                        ),
                        const SizedBox(height: 28),
                        TextFormField(
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.username, AutofillHints.email],
                          decoration: const InputDecoration(
                            labelText: 'البريد الإلكتروني',
                            prefixIcon: Icon(Icons.person_outline),
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return 'أدخل البريد الإلكتروني';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          autofillHints: const [AutofillHints.password],
                          decoration: InputDecoration(
                            labelText: 'كلمة المرور',
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              tooltip: _obscurePassword ? 'إظهار كلمة المرور' : 'إخفاء كلمة المرور',
                              onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                              icon: Icon(
                                _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                          validator: (value) =>
                              value == null || value.isEmpty ? 'أدخل كلمة المرور' : null,
                          onFieldSubmitted: (_) => _signIn(),
                        ),
                        const SizedBox(height: 22),
                        ElevatedButton(
                          onPressed: _busy ? null : _signIn,
                          child: _busy
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text('دخول'),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          AppConfig.cloudConfigured
                              ? 'الاتصال السحابي مهيأ.'
                              : 'هذه نسخة تأسيسية. يلزم ضبط SUPABASE_URL وSUPABASE_ANON_KEY لتفعيل الدخول السحابي.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: SeasColors.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(
            color: SeasColors.navy,
            borderRadius: BorderRadius.circular(22),
          ),
          alignment: Alignment.center,
          child: const Text(
            'S',
            style: TextStyle(
              color: SeasColors.gold,
              fontSize: 42,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'SEAS SCHOOL',
          style: TextStyle(
            color: SeasColors.navy,
            fontWeight: FontWeight.w900,
            fontSize: 20,
            letterSpacing: 1.5,
          ),
        ),
        const Text(
          'نظام الإدارة التعليمية المتكامل',
          style: TextStyle(color: SeasColors.teal, fontSize: 12),
        ),
      ],
    );
  }
}
