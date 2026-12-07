import 'package:flutter_test/flutter_test.dart';
import 'package:meshalert/main.dart';

void main() {
  testWidgets('App shows MeshAlert title', (WidgetTester tester) async {
    await tester.pumpWidget(const MeshAlertApp());
    expect(find.text('MeshAlert'), findsOneWidget);
  });
}