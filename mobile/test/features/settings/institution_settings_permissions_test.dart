import 'package:flutter_test/flutter_test.dart';
import 'package:seas_mobile/features/settings/domain/institution_settings_permissions.dart';

void main() {
  group('InstitutionSettingsPermissions', () {
    test('institution and school administrators can manage settings', () {
      expect(
        InstitutionSettingsPermissions.canManage({'institution_admin'}),
        isTrue,
      );
      expect(
        InstitutionSettingsPermissions.canManage({'school_admin'}),
        isTrue,
      );
    });

    test('other roles cannot change institution branding', () {
      expect(
        InstitutionSettingsPermissions.canManage({'registrar'}),
        isFalse,
      );
      expect(
        InstitutionSettingsPermissions.canManage({'teacher'}),
        isFalse,
      );
      expect(
        InstitutionSettingsPermissions.canManage({'finance'}),
        isFalse,
      );
      expect(
        InstitutionSettingsPermissions.canManage({'platform_super_admin'}),
        isFalse,
      );
    });
  });
}
