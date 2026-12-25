import 'package:flutter_test/flutter_test.dart';
import 'package:seas_mobile/features/fees/domain/fee_permissions.dart';

void main() {
  group('FeePermissions', () {
    test('only institution administrators manage the fee policy', () {
      expect(FeePermissions.canManagePolicy({'institution_admin'}), isTrue);
      expect(FeePermissions.canManagePolicy({'school_admin'}), isTrue);
      expect(FeePermissions.canManagePolicy({'finance'}), isFalse);
      expect(FeePermissions.canManagePolicy({'platform_super_admin'}), isFalse);
    });

    test('finance and institution administrators can operate the ledger', () {
      expect(FeePermissions.canOperateLedger({'institution_admin'}), isTrue);
      expect(FeePermissions.canOperateLedger({'school_admin'}), isTrue);
      expect(FeePermissions.canOperateLedger({'finance'}), isTrue);
      expect(FeePermissions.canOperateLedger({'teacher'}), isFalse);
      expect(FeePermissions.canOperateLedger({'registrar'}), isFalse);
      expect(FeePermissions.canOperateLedger({'platform_ops_admin'}), isFalse);
    });
  });
}
