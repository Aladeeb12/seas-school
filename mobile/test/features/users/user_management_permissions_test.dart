import 'package:flutter_test/flutter_test.dart';
import 'package:seas_mobile/features/users/domain/user_management_permissions.dart';

void main() {
  group('UserManagementPermissions', () {
    test('only institution administrator can manage memberships', () {
      expect(UserManagementPermissions.canManage({'institution_admin'}), isTrue);
      expect(UserManagementPermissions.canManage({'school_admin'}), isFalse);
      expect(UserManagementPermissions.canManage({'registrar'}), isFalse);
      expect(UserManagementPermissions.canManage({'platform_super_admin'}), isFalse);
    });
  });
}
