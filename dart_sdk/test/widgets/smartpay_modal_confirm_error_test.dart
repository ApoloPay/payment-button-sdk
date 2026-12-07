import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexora_smartpay_sdk/models/smartpay_models.dart';
import 'package:nexora_smartpay_sdk/services/smart_pay_client.dart';
import 'package:nexora_smartpay_sdk/widgets/smartpay_modal.dart';

// docs/CHECKOUT_FLOW.md: when the first deposit address can't be requested
// (after the notice), the buyer sees why and can retry, instead of a modal
// stuck loading.
void main() {
  testWidgets('a failed deposit request shows the error and a retry',
      (tester) async {
    var confirmRequests = 0;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/process/confirm')) {
        confirmRequests++;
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

      await tester.tap(find.text('Entendido'));
      await tester.pump();
      await tester.pump();

      const message = 'No pudimos preparar el pago. Revisa tu conexión e '
          'intenta de nuevo, o elige otra red.';
      expect(find.text(message), findsOneWidget);
      expect(confirmRequests, 1);

      // Retrying asks again (the notice was already accepted).
      await tester.tap(find.text('Reintentar'));
      await tester.pump();
      await tester.pump();
      expect(confirmRequests, 2);
      expect(find.text(message), findsOneWidget);
    }, () => client);
  });
}
