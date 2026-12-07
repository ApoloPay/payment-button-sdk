import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexora_smartpay_sdk/models/smartpay_models.dart';
import 'package:nexora_smartpay_sdk/services/smart_pay_client.dart';
import 'package:nexora_smartpay_sdk/widgets/smartpay_modal.dart';

// docs/CHECKOUT_FLOW.md, phase 1: when confirming the network fails the
// buyer sees why on the network list (before, it silently stayed there), and
// the message goes away with that attempt.
void main() {
  testWidgets('a failed network confirmation is shown above the networks',
      (tester) async {
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/process/confirm')) {
        throw http.ClientException('offline', request.url);
      }
      return http.Response(
        jsonEncode({
          'result': [
            {
              'id': 'usdt',
              'name': 'Tether USD',
              'symbol': 'USDT',
              'image': '',
              'networks': [
                {
                  'id': 'usdt-eth',
                  'name': 'Ethereum',
                  'network': 'ethereum',
                  'image': '',
                  'isNative': false,
                },
              ],
            },
          ],
        }),
        200,
      );
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SmartPayModal(
            options: SmartPayOptions(
              client: SmartPayClient(
                publicKey: 'pk_live_00000000000000000000000000',
              ),
              processId: 'proc-1',
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump();

      Future<void> pickEthereum() async {
        await tester.tap(find.text('Ethereum'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Entendido'));
        await tester.pump();
        await tester.pump();
      }

      await tester.tap(find.text('USDT'));
      await tester.pumpAndSettle();
      await pickEthereum();

      const message = 'No pudimos preparar el pago. Revisa tu conexión e '
          'intenta de nuevo, o elige otra red.';
      expect(find.text(message), findsOneWidget);
      expect(find.text('Ethereum'), findsOneWidget,
          reason: 'still on the list');

      // Back to the assets: the error belonged to that attempt.
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text(message), findsNothing);
      expect(find.text('USDT'), findsOneWidget);
    }, () => client);
  });
}
