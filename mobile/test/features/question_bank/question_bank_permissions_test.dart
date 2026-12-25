import 'package:flutter_test/flutter_test.dart';
import 'package:seas_mobile/features/question_bank/domain/question_bank_permissions.dart';

void main() {
  group('QuestionBankPermissions', () {
    test('institution staff and teachers can create question banks', () {
      expect(QuestionBankPermissions.canCreate({'institution_admin'}), isTrue);
      expect(QuestionBankPermissions.canCreate({'school_admin'}), isTrue);
      expect(QuestionBankPermissions.canCreate({'teacher'}), isTrue);
      expect(QuestionBankPermissions.canCreate({'exam_officer'}), isTrue);
    });

    test('only owners or shared managers may manage shared bank records', () {
      expect(QuestionBankPermissions.canManageShared({'institution_admin'}), isTrue);
      expect(QuestionBankPermissions.canManageShared({'school_admin'}), isTrue);
      expect(QuestionBankPermissions.canManageShared({'exam_officer'}), isTrue);
      expect(QuestionBankPermissions.canManageShared({'teacher'}), isFalse);
    });

    test('finance, registrar and platform roles cannot create question banks', () {
      expect(QuestionBankPermissions.canCreate({'finance'}), isFalse);
      expect(QuestionBankPermissions.canCreate({'registrar'}), isFalse);
      expect(QuestionBankPermissions.canCreate({'platform_super_admin'}), isFalse);
    });
  });
}
