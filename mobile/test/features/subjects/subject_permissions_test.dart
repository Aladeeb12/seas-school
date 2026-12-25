import 'package:flutter_test/flutter_test.dart';
import 'package:seas_mobile/features/subjects/domain/subject_permissions.dart';

void main() {
  group('SubjectPermissions', () {
    test('only institution and school administrators manage subjects', () {
      expect(SubjectPermissions.canManage({'institution_admin'}), isTrue);
      expect(SubjectPermissions.canManage({'school_admin'}), isTrue);
      expect(SubjectPermissions.canManage({'registrar'}), isFalse);
      expect(SubjectPermissions.canManage({'teacher'}), isFalse);
      expect(SubjectPermissions.canManage({'finance'}), isFalse);
      expect(SubjectPermissions.canManage({'exam_officer'}), isFalse);
      expect(SubjectPermissions.canManage({'platform_super_admin'}), isFalse);
    });
  });
}
