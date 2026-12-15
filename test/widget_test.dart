import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:file_manager/main.dart';
import 'package:file_manager/providers/file_manager_provider.dart';
import 'package:file_manager/providers/media_provider.dart';

void main() {
  testWidgets('FileManagerApp initialization smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => FileManagerProvider()),
          ChangeNotifierProvider(create: (_) => MediaProvider()),
        ],
        child: const FileManagerApp(),
      ),
    );

    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
