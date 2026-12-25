import 'package:flutter_test/flutter_test.dart';
import 'package:seas_mobile/features/results/domain/results_permissions.dart';

void main() {
  group('ResultsPermissions', () {
    test('academic roles, students and guardians can open the results module', () {
      expect(ResultsPermissions.canView({'institution_admin'}), isTrue);
      expect(ResultsPermissions.canView({'school_admin'}), isTrue);
      expect(ResultsPermissions.canView({'teacher'}), isTrue);
      expect(ResultsPermissions.canView({'exam_officer'}), isTrue);
      expect(ResultsPermissions.canView({'student'}), isTrue);
      expect(ResultsPermissions.canView({'guardian'}), isTrue);
    });

    test('finance, registrar and platform roles cannot open results', () {
      expect(ResultsPermissions.canView({'finance'}), isFalse);
      expect(ResultsPermissions.canView({'registrar'}), isFalse);
      expect(ResultsPermissions.canView({'platform_super_admin'}), isFalse);
    });
  });
}
