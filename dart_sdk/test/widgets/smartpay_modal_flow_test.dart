import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexora_smartpay_sdk/i18n/i18n.dart';
import 'package:nexora_smartpay_sdk/models/smartpay_models.dart';
import 'package:nexora_smartpay_sdk/services/smart_pay_client.dart';
import 'package:nexora_smartpay_sdk/widgets/smartpay_modal.dart';
import 'package:qr_flutter/qr_flutter.dart';

// The common QR checkout (docs/CHECKOUT_FLOW.md) in sandbox, offline: the
// catalog falls back to USDT on NEAR and Ethereum, and the QR is simulated.
// No pumpAndSettle once the QR is up: its countdown keeps scheduling frames.
void main() {
  final checkout = I18n.t.modal.checkout;

  late List<String> calls;

  Finder paymentCode() => find.byWidgetPredicate(
      (widget) => widget is SelectableText && widget.data == 'proc-1');

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    calls = [];

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => SmartPayModal.show(
                context,
                SmartPayOptions(
                  client: SmartPayClient(publicKey: 'pk_test_unit_flow'),
                  processId: 'proc-1',
                  onSuccess: (_) => calls.add('success'),
                  onPartialPayment: (_) => calls.add('partial'),
                  onError: (_) => calls.add('error'),
                ),
                onExpired: (_) => calls.add('expired'),
                onDismissed: () => calls.add('dismissed'),
              ),
              child: const Text('Pagar'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Pagar'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> accept(WidgetTester tester) async {
    await tester.tap(find.text(I18n.t.modal.actions.understood));
    await settle(tester);
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tapVisible(tester, find.byTooltip(I18n.t.modal.actions.close));
  }

  Future<void> simulate(WidgetTester tester, String action) async {
    await tapVisible(tester, find.text(I18n.t.modal.sandbox.simulateButton));
    await tester.tap(find.text(action));
    await settle(tester);
  }

  void runWithOffline(
      String description, Future<void> Function(WidgetTester) body) {
    testWidgets(description, (tester) async {
      await http.runWithClient(
        () async {
          await body(tester);
          // Ends the countdown's periodic timer before the test ends.
          await tester.pumpWidget(const SizedBox());
        },
        () => MockClient((request) async =>
            throw http.ClientException('offline', request.url)),
      );
    });
  }

  runWithOffline(
      'opens straight to the QR with USDT on Ethereum, after the one notice',
      (tester) async {
    await open(tester);

    // The one blocking notice names the network, before any QR exists.
    expect(find.textContaining('Ethereum', findRichText: true), findsWidgets);
    expect(find.byType(QrImageView), findsNothing);

    await accept(tester);

    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('USDT'), findsOneWidget, reason: 'asset selector');
    expect(find.text('Ethereum'), findsOneWidget, reason: 'network selector');
    expect(find.text(checkout.sendExactly), findsOneWidget);
    expect(find.textContaining('Expira en'), findsOneWidget);
  });

  runWithOffline('declining the notice closes the modal and reports dismissed',
      (tester) async {
    await open(tester);

    await tester.tap(find.byIcon(Icons.close).last); // the notice's own X
    await settle(tester);

    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Pagar'), findsOneWidget);
    expect(calls, ['dismissed']);
  });

  runWithOffline('changing the network confirms it and opens its QR',
      (tester) async {
    await open(tester);
    await accept(tester);

    await tapVisible(tester, find.text('Ethereum'));
    expect(find.text(checkout.networkHint), findsOneWidget);
    await tester.tap(find.text('NEAR'));
    await settle(tester);

    // A different network: confirmed before the new address is requested.
    expect(find.text(checkout.networkConfirmTitle, findRichText: true),
        findsOneWidget);
    await accept(tester);

    expect(find.text('NEAR'), findsOneWidget, reason: 'network selector');
    expect(find.byType(QrImageView), findsOneWidget);
  });

  runWithOffline('a partial payment locks the method; leaving asks first',
      (tester) async {
    await open(tester);
    await accept(tester);

    await simulate(tester, I18n.t.modal.sandbox.actions.partial);
    expect(find.text(checkout.partialNotice), findsOneWidget);

    // The method can't change once money arrived.
    await tapVisible(tester, find.text('Ethereum'));
    expect(find.text(checkout.networkHint), findsNothing);

    await close(tester);
    // The payment code for support, in its own box with "Copiar".
    expect(paymentCode(), findsOneWidget);
    expect(
        find.descendant(
          of: find.byType(Dialog).last,
          matching: find.text(I18n.t.modal.actions.copy),
        ),
        findsOneWidget);
    await tester.tap(find.text(checkout.leaveStay));
    await settle(tester);
    expect(find.byType(QrImageView), findsOneWidget, reason: 'still paying');

    await close(tester);
    await tester.tap(find.text(checkout.leaveConfirm));
    await settle(tester);
    expect(find.byType(QrImageView), findsNothing);
    expect(calls, ['partial']);
  });

  runWithOffline('leaving a QR with nothing paid also asks', (tester) async {
    await open(tester);
    await accept(tester);

    await close(tester);
    expect(find.text(checkout.leaveBody), findsOneWidget);
    await tester.tap(find.text(checkout.leaveConfirm));
    await settle(tester);

    expect(calls, ['dismissed']);
  });

  runWithOffline(
      'a completed payment goes straight to the result and closes without asking',
      (tester) async {
    await open(tester);
    await accept(tester);

    await simulate(tester, I18n.t.modal.sandbox.actions.success);
    // The title has highlight markup: match its plain part.
    expect(find.textContaining('Gracias', findRichText: true), findsOneWidget);

    await close(tester);
    expect(find.text(checkout.leaveTitle), findsNothing);
    expect(calls, ['success']);
  });

  runWithOffline(
      'expired after a partial payment shows the code to give support',
      (tester) async {
    await open(tester);
    await accept(tester);

    await simulate(tester, I18n.t.modal.sandbox.actions.partial);
    await simulate(tester, I18n.t.modal.sandbox.actions.expired);

    expect(find.textContaining('soporte', findRichText: true), findsOneWidget);
    expect(paymentCode(), findsOneWidget);
  });

  runWithOffline('an expired payment shows the result and reports expired',
      (tester) async {
    await open(tester);
    await accept(tester);

    await simulate(tester, I18n.t.modal.sandbox.actions.expired);
    expect(find.text(I18n.t.modal.checkout.expiredTitle, findRichText: true),
        findsOneWidget);
    expect(
        find.text(I18n.t.errors.timeout, findRichText: true), findsOneWidget);

    await tapVisible(tester, find.text(I18n.t.modal.actions.close));
    expect(calls, ['expired']);
  });
}
