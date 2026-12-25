import 'package:flutter_test/flutter_test.dart';
import 'package:seas_mobile/features/omr/domain/omr_permissions.dart';

void main() {
  group('OmrPermissions', () {
    test('authorized institution staff and assigned teachers can upload', () {
      expect(OmrPermissions.canUpload({'institution_admin'}), isTrue);
      expect(OmrPermissions.canUpload({'school_admin'}), isTrue);
      expect(OmrPermissions.canUpload({'registrar'}), isTrue);
      expect(OmrPermissions.canUpload({'teacher'}), isTrue);
      expect(OmrPermissions.canUpload({'exam_officer'}), isTrue);
    });

    test('only institution managers and exam officers can approve OMR reviews', () {
      expect(OmrPermissions.canReview({'institution_admin'}), isTrue);
      expect(OmrPermissions.canReview({'school_admin'}), isTrue);
      expect(OmrPermissions.canReview({'exam_officer'}), isTrue);
      expect(OmrPermissions.canReview({'teacher'}), isFalse);
      expect(OmrPermissions.canReview({'registrar'}), isFalse);
    });

    test('finance, students, guardians and platform roles cannot upload', () {
      expect(OmrPermissions.canUpload({'finance'}), isFalse);
      expect(OmrPermissions.canUpload({'student'}), isFalse);
      expect(OmrPermissions.canUpload({'guardian'}), isFalse);
      expect(OmrPermissions.canUpload({'platform_super_admin'}), isFalse);
    });
  });
}
