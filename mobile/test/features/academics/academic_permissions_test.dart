import 'package:flutter_test/flutter_test.dart';
import 'package:seas_mobile/features/academics/domain/academic_permissions.dart';

void main() {
  group('AcademicPermissions', () {
    test('institution administrators can manage academic years and units', () {
      expect(
        AcademicPermissions.canManageYears({'institution_admin'}),
        isTrue,
      );
      expect(
        AcademicPermissions.canManageUnits({'institution_admin'}),
        isTrue,
      );
    });

    test('school administrators can manage academic years and units', () {
      expect(
        AcademicPermissions.canManageYears({'school_admin'}),
        isTrue,
      );
      expect(
        AcademicPermissions.canManageUnits({'school_admin'}),
        isTrue,
      );
    });

    test('registrars can manage units but cannot create academic years', () {
      expect(AcademicPermissions.canManageYears({'registrar'}), isFalse);
      expect(AcademicPermissions.canManageUnits({'registrar'}), isTrue);
    });

    test('teachers and finance roles cannot manage academic structure', () {
      expect(AcademicPermissions.canManageYears({'teacher'}), isFalse);
      expect(AcademicPermissions.canManageUnits({'teacher'}), isFalse);
      expect(AcademicPermissions.canManageYears({'finance'}), isFalse);
      expect(AcademicPermissions.canManageUnits({'finance'}), isFalse);
    });

    test('platform roles do not inherit institution academic permissions', () {
      expect(
        AcademicPermissions.canManageYears({'platform_super_admin'}),
        isFalse,
      );
      expect(
        AcademicPermissions.canManageUnits({'platform_ops_admin'}),
        isFalse,
      );
    });

    test('a user with mixed institution roles gets the union of permissions', () {
      expect(
        AcademicPermissions.canManageYears({'teacher', 'school_admin'}),
        isTrue,
      );
      expect(
        AcademicPermissions.canManageUnits({'teacher', 'registrar'}),
        isTrue,
      );
    });
  });
}
