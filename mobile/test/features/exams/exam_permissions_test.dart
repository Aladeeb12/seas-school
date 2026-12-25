import 'package:flutter_test/flutter_test.dart';
import 'package:seas_mobile/features/exams/domain/exam_permissions.dart';

void main() {
  group('ExamPermissions', () {
    test('institution staff, teachers and exam officers can create exams', () {
      expect(ExamPermissions.canCreate({'institution_admin'}), isTrue);
      expect(ExamPermissions.canCreate({'school_admin'}), isTrue);
      expect(ExamPermissions.canCreate({'teacher'}), isTrue);
      expect(ExamPermissions.canCreate({'exam_officer'}), isTrue);
    });

    test('only institution managers and exam officers approve and publish', () {
      expect(ExamPermissions.canApproveAndPublish({'institution_admin'}), isTrue);
      expect(ExamPermissions.canApproveAndPublish({'school_admin'}), isTrue);
      expect(ExamPermissions.canApproveAndPublish({'exam_officer'}), isTrue);
      expect(ExamPermissions.canApproveAndPublish({'teacher'}), isFalse);
    });

    test('finance, registrars and platform roles cannot create exams', () {
      expect(ExamPermissions.canCreate({'finance'}), isFalse);
      expect(ExamPermissions.canCreate({'registrar'}), isFalse);
      expect(ExamPermissions.canCreate({'platform_super_admin'}), isFalse);
    });
  });
}
