import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';

class AuthRepository {
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    if (!AppConfig.cloudConfigured) {
      throw const AuthException(
        'Cloud sign-in is not configured for this build.',
      );
    }

    await Supabase.instance.client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
  }

  Future<void> signOut() async {
    if (AppConfig.cloudConfigured) {
      await Supabase.instance.client.auth.signOut();
    }
  }
}
