import 'package:flutter_test/flutter_test.dart';
import 'package:seas_mobile/features/assignments/domain/assignment_permissions.dart';

void main() {
  group('AssignmentPermissions', () {
    test('institution and school administrators can manage all assignments', () {
      expect(AssignmentPermissions.canManageAll({'institution_admin'}), isTrue);
      expect(AssignmentPermissions.canManageAll({'school_admin'}), isTrue);
    });

    test('teachers can work only within their assigned teaching scopes', () {
      expect(AssignmentPermissions.canWork({'teacher'}), isTrue);
      expect(AssignmentPermissions.canManageAll({'teacher'}), isFalse);
    });

    test('registrars, finance and platform roles cannot manage assignments', () {
      expect(AssignmentPermissions.canWork({'registrar'}), isFalse);
      expect(AssignmentPermissions.canWork({'finance'}), isFalse);
      expect(AssignmentPermissions.canWork({'platform_super_admin'}), isFalse);
    });
  });
}
