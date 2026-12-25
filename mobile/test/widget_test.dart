import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seas_mobile/app/seas_app.dart';

void main() {
  testWidgets('login screen renders without backend secrets', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: SeasApp()));
    await tester.pumpAndSettle();

    expect(find.text('SEAS SCHOOL'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsOneWidget);
    expect(find.text('دخول'), findsOneWidget);
  });
}
