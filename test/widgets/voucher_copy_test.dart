import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_delegates.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/widgets/voucher_copy.dart';

void main() {
  final copied = <String>[];
  var failCopy = false;

  setUp(() {
    copied.clear();
    failCopy = false;
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            if (failCopy) throw PlatformException(code: 'denied');
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        });
  });

  Future<void> pumpButton(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => copyVoucherCode(context, 'SAVE10'),
            child: const Text('copy'),
          ),
        ),
      ),
    ),
  );

  testWidgets('copies, then shows the success message once', (tester) async {
    await pumpButton(tester);
    expect(find.text('Voucher code copied successfully.'), findsNothing);

    await tester.tap(find.text('copy'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(copied, ['SAVE10']);
    expect(find.text('Voucher code copied successfully.'), findsOneWidget);
  });

  testWidgets('a second tap replaces the message instead of stacking', (
    tester,
  ) async {
    await pumpButton(tester);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('copy'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Voucher code copied successfully.'), findsOneWidget);
  });

  testWidgets('no success message when the copy fails', (tester) async {
    failCopy = true;
    await pumpButton(tester);
    await tester.tap(find.text('copy'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(copied, isEmpty);
    expect(find.text('Voucher code copied successfully.'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });
}
