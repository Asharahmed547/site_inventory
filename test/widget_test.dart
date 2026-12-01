import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:site_inventory/main.dart';
import 'package:site_inventory/theme.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: supabaseUrl,
      anonKey: supabaseKey,
    );
  });

  testWidgets('MemonSiteApp renders smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const MemonSiteApp());
    await tester.pump();

    expect(find.byType(MaterialApp), findsOneWidget);
  });
}