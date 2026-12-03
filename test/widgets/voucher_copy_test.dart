import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/widgets/voucher_copy.dart';

/// Copying a voucher code shows no toast or snackbar of its own: the caller
/// shows an inline COPIED state, only after a copy that worked.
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

  Future<bool?> tapCopy(WidgetTester tester) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await copyVoucherCode(context, 'SAVE10');
              },
              child: const Text('copy'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('copy'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return result;
  }

  testWidgets('a successful copy reports true and shows no toast', (
    tester,
  ) async {
    expect(await tapCopy(tester), isTrue);
    expect(copied, ['SAVE10']);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.textContaining('copied'), findsNothing);
  });

  testWidgets('a failed copy reports false, with no message at all', (
    tester,
  ) async {
    failCopy = true;
    expect(await tapCopy(tester), isFalse);
    expect(copied, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });
}
