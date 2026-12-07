import 'dart:math' as math;

import 'package:nexora_smartpay_sdk/models/asset.dart';
import 'package:nexora_smartpay_sdk/models/network.dart';
import 'package:nexora_smartpay_sdk/models/smartpay_models.dart';

/// The payment method the modal opens with and how it changes
/// (docs/CHECKOUT_FLOW.md, section 2). Same rules as Nexora POS
/// (`PaymentMethods` in nexora_app).
abstract final class PaymentMethods {
  static const preferredAsset = 'USDT';
  static const preferredNetwork = 'ethereum';

  /// USDT if the catalog has it, otherwise the first asset with networks.
  /// `null` when no asset can be paid with.
  static Asset? defaultAsset(List<Asset> assets) {
    final payable = assets.where((asset) => asset.networks.isNotEmpty);
    return payable
            .where((asset) => asset.symbol.toUpperCase() == preferredAsset)
            .firstOrNull ??
        payable.firstOrNull;
  }

  /// Ethereum if [asset] has it, otherwise its first network.
  static Network? networkFor(Asset asset) =>
      asset.networks
          .where((network) => network.network.toLowerCase() == preferredNetwork)
          .firstOrNull ??
      asset.networks.firstOrNull;

  /// EVM chain ids by network code. SmartPay's catalog doesn't send them and
  /// its contract doesn't change, so the SDK knows the common ones; any other
  /// network gets the plain address in the Binance QR.
  static const _chainIds = {
    'ethereum': 1,
    'bsc': 56,
    'binance-smart-chain': 56,
    'polygon': 137,
    'arbitrum': 42161,
    'optimism': 10,
    'base': 8453,
    'avalanche': 43114,
  };

  static int? chainIdFor(Network network) =>
      _chainIds[network.network.toLowerCase()];

  /// What the "Binance" QR encodes: EIP-681 with the chain id on EVM
  /// networks (`ethereum:<address>@<chainId>`), the plain address elsewhere.
  /// No amount on purpose, like Nexora POS (`binanceQrData`): the token
  /// transfer form would put the token contract first, and the buyer checks
  /// the amount in Binance before sending.
  static String binanceQrData(String address, Network network) {
    final chainId = chainIdFor(network);
    return chainId == null ? address : 'ethereum:$address@$chainId';
  }
}

/// Total, paid and remaining of the QR being paid, read in one place.
///
/// Which SmartPay field means what is still open (docs/CHECKOUT_FLOW.md,
/// section 9): this reads the names literally (`amount` = total,
/// `amountPaid` = paid), like the sandbox. If the backend's real examples
/// say otherwise, only [PaymentAmounts.from] changes.
class PaymentAmounts {
  const PaymentAmounts({required this.total, required this.paid});

  /// From the QR returned by `process/confirm` and, once one arrives, the
  /// latest partial-payment event.
  factory PaymentAmounts.from(
    QrResponseData qr, {
    PartialPaymentResponseData? partial,
  }) {
    final total = (partial?.amount ?? qr.amount).toDouble();
    final paid = (partial?.amountPaid ?? qr.amountPaid).toDouble();
    return PaymentAmounts(total: total, paid: paid);
  }

  final double total;
  final double paid;

  double get remaining => math.max(total - paid, 0);

  bool get hasPayment => paid > 0;

  /// Paid can only grow: an event with a smaller amount doesn't lower it.
  PaymentAmounts atLeast(PaymentAmounts? previous) => previous == null
      ? this
      : PaymentAmounts(total: total, paid: math.max(paid, previous.paid));
}
