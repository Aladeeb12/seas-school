import 'package:flutter_test/flutter_test.dart';
import 'package:seas_mobile/features/attendance/domain/attendance_permissions.dart';

void main() {
  group('AttendancePermissions', () {
    test('institution administrators, school admins and registrars can record', () {
      expect(AttendancePermissions.canRecord({'institution_admin'}), isTrue);
      expect(AttendancePermissions.canRecord({'school_admin'}), isTrue);
      expect(AttendancePermissions.canRecord({'registrar'}), isTrue);
    });

    test('teachers can record only within their assigned class scope', () {
      expect(AttendancePermissions.canRecord({'teacher'}), isTrue);
      expect(AttendancePermissions.canManageAllUnits({'teacher'}), isFalse);
    });

    test('finance, exam and platform roles cannot record attendance', () {
      expect(AttendancePermissions.canRecord({'finance'}), isFalse);
      expect(AttendancePermissions.canRecord({'exam_officer'}), isFalse);
      expect(AttendancePermissions.canRecord({'platform_super_admin'}), isFalse);
    });

    test('combined roles use the institution role union', () {
      expect(
        AttendancePermissions.canManageAllUnits({'teacher', 'registrar'}),
        isTrue,
      );
    });
  });
}
