import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_application/app.dart';
import 'package:mobile_application/screens/login_screen.dart';

void main() {
  testWidgets('NotesPrivacyApp mounts and renders login screen safely', (WidgetTester tester) async {
    // Tests have no platform secure storage: start with an empty one (no saved token),
    // so AuthGate finishes its check and shows the login screen instead of spinning.
    FlutterSecureStorage.setMockInitialValues({});

    await tester.pumpWidget(const NotesPrivacyApp());
    await tester.pumpAndSettle();

    // Verify the app starts safely and shows the login interface
    expect(find.byType(NotesPrivacyApp), findsOneWidget);
    expect(find.byType(LoginScreen), findsOneWidget);
  });
}
