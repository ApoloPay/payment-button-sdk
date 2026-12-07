import 'package:flutter_test/flutter_test.dart';
import 'package:nexora_smartpay_sdk/models/asset.dart';
import 'package:nexora_smartpay_sdk/models/network.dart';
import 'package:nexora_smartpay_sdk/models/smartpay_models.dart';
import 'package:nexora_smartpay_sdk/widgets/checkout/payment_method.dart';

Network _network(String code) => Network(
    id: '$code-id', name: code, network: code, image: '', isNative: false);

Asset _asset(String symbol, List<String> networks) => Asset(
      id: symbol.toLowerCase(),
      name: symbol,
      symbol: symbol,
      image: '',
      networks: [for (final code in networks) _network(code)],
    );

QrResponseData _qr({num amount = 100, num amountPaid = 0}) => QrResponseData(
      id: 'proc-1',
      network: 'ethereum',
      asset: 'USDT',
      amount: amount,
      amountPaid: amountPaid,
      address: '0xabc',
      qrCodeUrl: '',
      expiresAtMs: 0,
    );

void main() {
  group('PaymentMethods (docs/CHECKOUT_FLOW.md, section 2)', () {
    test('opens with USDT on Ethereum', () {
      final assets = [
        _asset('USDC', ['polygon']),
        _asset('USDT', ['near', 'ethereum'])
      ];
      final asset = PaymentMethods.defaultAsset(assets)!;
      expect(asset.symbol, 'USDT');
      expect(PaymentMethods.networkFor(asset)!.network, 'ethereum');
    });

    test('falls back to the first payable asset and its first network', () {
      final assets = [
        _asset('DAI', []),
        _asset('USDC', ['polygon', 'near'])
      ];
      final asset = PaymentMethods.defaultAsset(assets)!;
      expect(asset.symbol, 'USDC');
      expect(PaymentMethods.networkFor(asset)!.network, 'polygon');
      expect(PaymentMethods.defaultAsset([_asset('DAI', [])]), isNull);
    });

    test(
        'Binance QR: EIP-681 with the chain id on EVM networks, the address elsewhere',
        () {
      expect(PaymentMethods.binanceQrData('0xabc', _network('ethereum')),
          'ethereum:0xabc@1');
      expect(PaymentMethods.binanceQrData('0xabc', _network('bsc')),
          'ethereum:0xabc@56');
      expect(PaymentMethods.binanceQrData('acct.near', _network('near')),
          'acct.near');
    });
  });

  group('PaymentAmounts', () {
    test('remaining is total minus paid, never negative', () {
      final amounts = PaymentAmounts.from(_qr(amount: 100, amountPaid: 40));
      expect(amounts.remaining, 60);
      expect(amounts.hasPayment, isTrue);
      expect(const PaymentAmounts(total: 10, paid: 12).remaining, 0);
    });

    test('a partial-payment event updates paid, which never goes down', () {
      final qr = _qr();
      final first = PaymentAmounts.from(qr, partial: _partial(paid: 40));
      final stale = PaymentAmounts.from(qr, partial: _partial(paid: 30));
      expect(stale.atLeast(first).paid, 40);
      expect(PaymentAmounts.from(qr).hasPayment, isFalse);
    });
  });
}

PartialPaymentResponseData _partial({required num paid}) =>
    PartialPaymentResponseData(
      id: 'proc-1',
      network: 'ethereum',
      asset: 'USDT',
      amount: 100,
      amountPaid: paid,
      status: 'pending',
    );
