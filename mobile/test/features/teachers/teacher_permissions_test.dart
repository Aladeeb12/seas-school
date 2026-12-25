import 'package:flutter_test/flutter_test.dart';
import 'package:seas_mobile/features/teachers/domain/teacher_permissions.dart';

void main() {
  group('TeacherPermissions', () {
    test('institution and school administrators manage assignments', () {
      expect(TeacherPermissions.canManageProfiles({'institution_admin'}), isTrue);
      expect(TeacherPermissions.canManageProfiles({'school_admin'}), isTrue);
      expect(TeacherPermissions.canManageAssignments({'institution_admin'}), isTrue);
      expect(TeacherPermissions.canManageAssignments({'school_admin'}), isTrue);
    });

    test('registrars manage teacher profiles but not assignments', () {
      expect(TeacherPermissions.canManageProfiles({'registrar'}), isTrue);
      expect(TeacherPermissions.canManageAssignments({'registrar'}), isFalse);
    });

    test('teachers and finance cannot manage staff records', () {
      expect(TeacherPermissions.canManageProfiles({'teacher'}), isFalse);
      expect(TeacherPermissions.canManageAssignments({'teacher'}), isFalse);
      expect(TeacherPermissions.canManageProfiles({'finance'}), isFalse);
    });
  });
}
