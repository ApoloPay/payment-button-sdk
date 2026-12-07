import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nexora_smartpay_sdk/assets/nexora_mark.dart';
import 'package:nexora_smartpay_sdk/i18n/i18n.dart';
import 'package:nexora_smartpay_sdk/models/asset.dart';
import 'package:nexora_smartpay_sdk/models/client_response.dart';
import 'package:nexora_smartpay_sdk/models/network.dart';
import 'package:nexora_smartpay_sdk/models/smartpay_models.dart';
import 'package:nexora_smartpay_sdk/utils/amount_formatter.dart';
import 'package:nexora_smartpay_sdk/utils/build_rich_text.dart';
import 'package:nexora_smartpay_sdk/utils/nexora_style.dart';
import 'package:nexora_smartpay_sdk/widgets/info_modal.dart';
import 'package:nexora_smartpay_sdk/widgets/checkout/binance_mark.dart';
import 'package:nexora_smartpay_sdk/widgets/checkout/catalog_icon.dart';
import 'package:nexora_smartpay_sdk/widgets/checkout/payment_method.dart';
import 'package:nexora_smartpay_sdk/widgets/scrollbar.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/smartpay_service.dart';

/// Where the modal is (docs/CHECKOUT_FLOW.md): preparing the first QR (the
/// catalog, the notice, the deposit address), paying it, and the result.
enum _Step { preparing, qr, result }

enum SandboxOutcome { success, partial, error, expired }

enum _QrFormat { anyWallet, binance }

/// The SmartPay payment modal, following the common QR checkout shared with
/// Nexora POS (nexora_smartpay_sdk docs/CHECKOUT_FLOW.md): straight to the QR
/// with USDT on Ethereum, the asset and network changed from the QR screen,
/// one blocking notice before the deposit address is requested (the backend
/// starts the countdown then), and a confirmation before leaving a payment in
/// progress.
class SmartPayModal extends StatefulWidget {
  final SmartPayOptions options;
  final I18nLocale? locale;
  final String productTitle;
  final Function(ClientError)? onExpired;
  final VoidCallback? onDismissed;

  const SmartPayModal({
    super.key,
    required this.options,
    this.locale,
    this.productTitle = '',
    this.onExpired,
    this.onDismissed,
  });

  /// How long the modal keeps listening for the payment after the countdown
  /// ends, with the QR hidden, before calling it expired: a payment sent in
  /// the last seconds may still be confirming (section 4).
  static const expiryGrace = Duration(seconds: 30);

  static Future<void> show(
    BuildContext context,
    SmartPayOptions options, {
    I18nLocale? locale,
    String productTitle = '',
    Function(ClientError)? onExpired,
    Function()? onDismissed,
  }) {
    final bool isDesktop = MediaQuery.of(context).size.width > 880;

    final child = SmartPayModal(
      options: options,
      locale: locale,
      productTitle: productTitle,
      onExpired: onExpired,
      onDismissed: onDismissed,
    );

    if (isDesktop) {
      return showDialog(
        context: context,
        builder: (context) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 800),
            child: child,
          ),
        ),
      );
    }

    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => child,
    );
  }

  @override
  State<SmartPayModal> createState() => _SmartPayModalState();
}

class _SmartPayModalState extends State<SmartPayModal> {
  final _scrollController = ScrollController();

  late SmartPayService _service;
  _Step _step = _Step.preparing;

  bool _loadingCatalog = true;
  List<Asset> _assets = [];
  Asset? _asset;
  Network? _network;

  QrResponseData? _qrData;
  PaymentAmounts? _amounts;

  /// The latest partial payment, reported as `onPartialPayment` on close if
  /// the payment didn't finish.
  ClientResponse<PartialPaymentResponseData>? _lastPartial;

  /// Success or error: the payment is over, later events are ignored.
  ClientResponseBase? _finalResult;

  /// The first deposit address couldn't be requested: shown with a retry.
  String? _prepareError;

  /// Changing the asset or network failed: the previous QR stays.
  String? _methodError;
  bool _changingMethod = false;

  /// The countdown ended and the modal waits [SmartPayModal.expiryGrace]
  /// for a last-second payment, with the QR hidden.
  bool _checkingExpiry = false;

  _QrFormat _qrFormat = _QrFormat.anyWallet;
  String? _copied;

  Timer? _timer;
  Timer? _expiryTimer;
  final _remaining = StreamController<Duration>.broadcast();

  bool get _isSandbox => widget.options.client.isSandbox;

  /// Expired after part of the payment arrived: the result shows the code
  /// the buyer gives support.
  bool get _expiredWithPayment =>
      _finalResult is ClientError &&
      _finalResult!.code == ClientCode.paymentTimeout &&
      (_amounts?.hasPayment ?? false);
  bool get _isFinal => _finalResult != null;

  /// The buyer may be sending funds: leaving asks first.
  bool get _paymentInProgress => _step == _Step.qr && !_isFinal;

  bool get _canChangeMethod =>
      _step == _Step.qr &&
      !_isFinal &&
      !_checkingExpiry &&
      !_changingMethod &&
      !(_amounts?.hasPayment ?? false);

  @override
  void initState() {
    super.initState();
    _initService();
    _start();
  }

  @override
  void didUpdateWidget(covariant SmartPayModal oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new process starts over: nothing of the previous QR or result
    // (e.g. a sandbox partial payment) applies to it.
    if (oldWidget.options.processId != widget.options.processId) {
      _stopTimers();
      _service.disconnectWebSocket();
      _step = _Step.preparing;
      _asset = null;
      _network = null;
      _qrData = null;
      _amounts = null;
      _lastPartial = null;
      _finalResult = null;
      _prepareError = null;
      _methodError = null;
      _checkingExpiry = false;
      _qrFormat = _QrFormat.anyWallet;
      _initService();
      if (mounted) setState(() {});
      _start();
    }
  }

  @override
  void dispose() {
    _stopTimers();
    _remaining.close();
    _service.disconnectWebSocket();
    _scrollController.dispose();
    super.dispose();
  }

  void _initService() {
    _service = SmartPayService(SmartPayOptions(
      client: widget.options.client,
      processId: widget.options.processId,
      onSuccess: _finish,
      onPartialPayment: _onPartialPayment,
      onError: _finish,
    ));
  }

  // --- Flow --------------------------------------------------------------

  /// Catalog → default method → notice → first deposit address.
  Future<void> _start() async {
    await _loadAssets();
    if (!mounted || _assets.isEmpty) return;

    final asset = PaymentMethods.defaultAsset(_assets);
    final network = asset == null ? null : PaymentMethods.networkFor(asset);
    if (asset == null || network == null) return;
    setState(() {
      _asset = asset;
      _network = network;
    });

    if (!await _acknowledge(asset, network)) {
      if (mounted) Navigator.pop(context); // reported as dismissed
      return;
    }
    await _openDeposit(changing: false);
  }

  /// A failure (timeout, host down) leaves [_assets] empty, and the
  /// preparing step then shows the error with a retry.
  Future<void> _loadAssets() async {
    setState(() => _loadingCatalog = true);
    try {
      _assets = await _service.getAssets();
    } catch (err) {
      debugPrint('Error loading assets: $err');
      _assets = [];
    }
    if (mounted) setState(() => _loadingCatalog = false);
  }

  /// The one blocking notice: the terms and the network about to be used,
  /// before requesting the address (the countdown starts then).
  Future<bool> _acknowledge(Asset asset, Network network) async {
    final accepted = await InfoModal.show(
      context,
      title: I18n.t.modal.info.disclaimerTitle,
      subtitle: I18n.t.modal.info.disclaimerSubtitle,
      content: (context, style) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          buildRichText(I18n.t.modal.info.disclaimerBody, baseStyle: style),
          const SizedBox(height: 16),
          buildRichText(
            I18n.interpolate(I18n.t.modal.checkout.networkConfirmBody, {
              'symbol': asset.symbol,
              'network': network.name,
            }),
            baseStyle: style,
          ),
        ],
      ),
    );
    return accepted == true;
  }

  /// Requests the deposit address of the current method. [changing]: from
  /// the QR screen, where a failure keeps the previous QR.
  Future<void> _openDeposit({
    required bool changing,
    Asset? previousAsset,
    Network? previousNetwork,
  }) async {
    final asset = _asset, network = _network;
    if (asset == null || network == null) return;

    setState(() {
      if (changing) {
        _changingMethod = true;
        _methodError = null;
      } else {
        _step = _Step.preparing;
        _prepareError = null;
      }
    });

    try {
      final qrData = await _service.fetchQrCodeDetails(
        assetId: asset.id,
        networkId: network.id,
      );
      if (!mounted || _isFinal) return;
      setState(() {
        _qrData = qrData;
        _amounts = PaymentAmounts.from(qrData);
        _step = _Step.qr;
        _changingMethod = false;
        _checkingExpiry = false;
      });
      _startTimer(qrData.expiresAtMs);
    } catch (err) {
      debugPrint('Error fetching QR details: $err');
      if (!mounted) return;

      if (err is ClientError &&
          err.code == ClientCode.paymentProcessNotAvailable) {
        _finish(err);
        return;
      }

      final message = err is ClientError && err.message.isNotEmpty
          ? err.message
          : I18n.t.errors.qrFetchError;
      setState(() {
        if (changing) {
          // The previous address is still valid: keep paying it.
          _asset = previousAsset ?? _asset;
          _network = previousNetwork ?? _network;
          _changingMethod = false;
          _methodError = I18n.t.modal.checkout.changeMethodError;
        } else {
          _prepareError = message;
        }
      });
    }
  }

  Future<void> _changeMethod(Asset asset, Network network) async {
    final previousAsset = _asset, previousNetwork = _network;
    if (asset.id == previousAsset?.id && network.id == previousNetwork?.id) {
      return;
    }

    // Only a different network can lose funds: confirm it before the new
    // address (and its countdown) is requested.
    final sameNetwork =
        network.network.toLowerCase() == previousNetwork?.network.toLowerCase();
    if (!sameNetwork) {
      final accepted = await InfoModal.show(
        context,
        title: I18n.t.modal.checkout.networkConfirmTitle,
        content: (context, style) => buildRichText(
          I18n.interpolate(I18n.t.modal.checkout.networkConfirmBody, {
            'symbol': asset.symbol,
            'network': network.name,
          }),
          baseStyle: style,
        ),
      );
      if (accepted != true || !mounted) return;
    }

    setState(() {
      _asset = asset;
      _network = network;
    });
    await _openDeposit(
      changing: true,
      previousAsset: previousAsset,
      previousNetwork: previousNetwork,
    );
  }

  void _onPartialPayment(ClientResponse<PartialPaymentResponseData> res) {
    final qrData = _qrData;
    if (_isFinal || qrData == null) return;
    _lastPartial = res;
    final amounts = PaymentAmounts.from(qrData, partial: res.result);
    if (mounted) setState(() => _amounts = amounts.atLeast(_amounts));
  }

  /// Success or error (socket, payment not available, simulated or
  /// expired): the payment is over.
  void _finish(ClientResponseBase result) {
    if (_isFinal) return;
    _stopTimers();
    _finalResult = result;
    _step = _Step.result;
    if (mounted) setState(() {});
  }

  // --- Countdown and expiry ----------------------------------------------

  void _startTimer(int expiresAtMs) {
    _stopTimers();
    void tick() {
      final left = Duration(
        milliseconds: expiresAtMs - DateTime.now().millisecondsSinceEpoch,
      );
      if (left <= Duration.zero) {
        _remaining.add(Duration.zero);
        _onCountdownFinished();
        return;
      }
      _remaining.add(left);
    }

    tick();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  void _stopTimers() {
    _timer?.cancel();
    _timer = null;
    _expiryTimer?.cancel();
    _expiryTimer = null;
  }

  void _onCountdownFinished() {
    _timer?.cancel();
    if (_isFinal || _checkingExpiry) return;
    setState(() => _checkingExpiry = true);
    _expiryTimer = Timer(SmartPayModal.expiryGrace, _expire);
  }

  void _expire() {
    if (_isFinal) return;
    final amounts = _amounts;
    _finish(ClientError(
      code: ClientCode.paymentTimeout,
      message: amounts != null && amounts.hasPayment
          ? I18n.interpolate(I18n.t.modal.checkout.expiredPartial, {
              'paid': _formatAmount(amounts.paid),
              'due': _formatAmount(amounts.total),
            })
          : I18n.t.errors.timeout,
    ));
  }

  // --- Leaving ------------------------------------------------------------

  void _onPopInvoked(bool didPop, dynamic _) {
    if (!didPop) {
      _confirmLeave();
      return;
    }

    final result = _finalResult;
    if (result is ClientResponse) {
      widget.options.onSuccess?.call(result as ClientResponse<QrResponseData>);
    } else if (result is ClientError) {
      if (result.code == ClientCode.paymentTimeout) {
        widget.onExpired?.call(result);
      } else {
        widget.options.onError?.call(result);
      }
    } else if (_lastPartial case final partial?) {
      widget.options.onPartialPayment?.call(partial);
    } else {
      widget.onDismissed?.call();
    }
  }

  /// Leaving a payment in progress asks first (section 6). No PIN: this is
  /// the buyer.
  Future<void> _confirmLeave() async {
    final hasPayment = _amounts?.hasPayment ?? false;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => _LeaveDialog(
        body: hasPayment
            ? I18n.t.modal.checkout.leavePartialBody
            : I18n.t.modal.checkout.leaveBody,
        // With money received, the buyer needs the code to ask support.
        paymentCode: hasPayment ? widget.options.processId : null,
      ),
    );
    if (leave == true && mounted) {
      setState(() => _leaving = true);
      Navigator.pop(context);
    }
  }

  /// Set once the buyer confirmed leaving, so that pop goes through.
  bool _leaving = false;

  // --- Sandbox ------------------------------------------------------------

  void _simulateOutcome(SandboxOutcome outcome) {
    Navigator.pop(context); // close the sandbox picker sheet

    switch (outcome) {
      case SandboxOutcome.success:
        _finish(ClientResponse<QrResponseData>(
          code: ClientCode.paymentSuccess,
          message: I18n.t.successes.success,
          result: _qrData,
        ));
      case SandboxOutcome.partial:
        final num total = _qrData?.amount ?? 0;
        // 40% more on every tap, never the whole amount.
        final paid = min((_amounts?.paid ?? 0) + total * 0.4, total * 0.8);
        _onPartialPayment(ClientResponse<PartialPaymentResponseData>(
          code: ClientCode.paymentPartial,
          message: I18n.t.modal.sandbox.partialMessage,
          result: PartialPaymentResponseData(
            id: _qrData?.id ?? '',
            network: _network?.network ?? '',
            asset: _asset?.symbol ?? '',
            amount: total,
            amountPaid: paid,
            status: 'pending',
          ),
        ));
      case SandboxOutcome.error:
        _finish(ClientError(
          code: ClientCode.paymentFailed,
          message: I18n.t.errors.sandboxSimulatedError,
        ));
      case SandboxOutcome.expired:
        _expire();
    }
  }

  void _showSandboxSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        Widget option(String label, SandboxOutcome outcome) => ListTile(
              title: Text(
                label,
                style: const TextStyle(
                  color: NexoraStyle.black,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onTap: () => _simulateOutcome(outcome),
            );

        final actions = I18n.t.modal.sandbox.actions;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                child: Text(
                  I18n.t.modal.sandbox.title,
                  style: const TextStyle(
                    color: NexoraStyle.black,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              option(actions.success, SandboxOutcome.success),
              option(actions.partial, SandboxOutcome.partial),
              option(actions.error, SandboxOutcome.error),
              option(actions.expired, SandboxOutcome.expired),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  // --- Helpers ------------------------------------------------------------

  String _formatAmount(num value) => amountFormatter(
        value,
        symbol: _asset?.symbol,
        locale: widget.locale,
      );

  /// The amount as a wallet expects it when pasted: plain decimals, no
  /// symbol or thousands separator.
  static String _plainAmount(double value) {
    final fixed = value.toStringAsFixed(8);
    return fixed.contains('.')
        ? fixed.replaceFirst(RegExp(r'\.?0+$'), '')
        : fixed;
  }

  Future<void> _copy(String key, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    setState(() => _copied = key);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted && _copied == key) setState(() => _copied = null);
    });
  }

  Future<void> _handlePayFromDevice() async {
    final targetUrl = _qrData?.paymentUrl;
    if (targetUrl == null) return;
    try {
      await launchUrl(Uri.parse(targetUrl));
    } catch (e) {
      debugPrint('Error launching URL: $e');
    }
  }

  // --- Build --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final bool isDesktop = MediaQuery.of(context).size.width > 880;

    return PopScope(
      canPop: !_paymentInProgress || _leaving,
      onPopInvokedWithResult: _onPopInvoked,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Container(
            height: isDesktop ? null : MediaQuery.of(context).size.height * 0.9,
            decoration: BoxDecoration(
              color: NexoraStyle.white,
              borderRadius: isDesktop
                  ? BorderRadius.circular(18)
                  : const BorderRadius.vertical(top: Radius.circular(18)),
            ),
            child: Column(children: [
              _buildHeader(),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: Padding(
                    key: ValueKey(_step),
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: switch (_step) {
                      _Step.preparing => _buildPreparing(),
                      _Step.qr => _buildQrStep(),
                      _Step.result => _buildResult(),
                    },
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ]),
          ),
          if (_isSandbox) Positioned(top: 10, child: _buildSandboxBadge()),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: Align(
        alignment: Alignment.centerRight,
        child: IconButton(
          tooltip: I18n.t.modal.actions.close,
          icon: const Icon(Icons.close, color: NexoraStyle.gray),
          // maybePop: a payment in progress asks before leaving.
          onPressed: () => Navigator.maybePop(context),
        ),
      ),
    );
  }

  Widget _buildTitle({required String title, String? subtitle}) {
    return Column(
      children: [
        buildRichText(
          title,
          baseStyle: const TextStyle(
            color: NexoraStyle.black,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
          textAlign: TextAlign.center,
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 8),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(color: NexoraStyle.gray, fontSize: 14),
          ),
        ],
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _primaryButton(String label, VoidCallback onPressed) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: NexoraStyle.black,
          foregroundColor: Colors.white,
          shape: NexoraStyle.buttonShape,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        ),
        child: Text(label),
      ),
    );
  }

  Widget _buildPreparing() {
    if (_loadingCatalog) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_assets.isEmpty) {
      return Column(children: [
        _buildTitle(
          title: I18n.t.modal.titles.selectAsset,
          subtitle: I18n.t.errors.dataLoadError,
        ),
        _primaryButton(I18n.t.modal.actions.retry, _start),
      ]);
    }

    if (_prepareError case final error?) {
      return Column(children: [
        _buildTitle(title: I18n.t.modal.titles.error, subtitle: error),
        _primaryButton(
          I18n.t.modal.actions.retry,
          () => _openDeposit(changing: false),
        ),
      ]);
    }

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(
            I18n.t.modal.checkout.preparing,
            style: const TextStyle(color: NexoraStyle.gray, fontSize: 14),
          ),
        ],
      ),
    );
  }

  Widget _buildQrStep() {
    final qrData = _qrData!;
    final amounts = _amounts ?? PaymentAmounts.from(qrData);
    final asset = _asset, network = _network;
    final symbol = asset?.symbol ?? '';
    final networkName = network?.name ?? '';
    final checkout = I18n.t.modal.checkout;

    return CustomScrollbar(
      controller: _scrollController,
      child: SingleChildScrollView(
        controller: _scrollController,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildTitle(
              title: I18n.interpolate(
                  I18n.t.modal.titles.scanQr, {'symbol': symbol}),
              subtitle:
                  widget.productTitle.isNotEmpty ? widget.productTitle : null,
            ),
            Center(child: _Countdown(remaining: _remaining.stream)),
            const SizedBox(height: 16),
            if (_checkingExpiry)
              _buildCheckingExpiry()
            else ...[
              // Also in sandbox, so integrators see the real screen (the
              // QR itself stays a placeholder there).
              _buildQrFormatSwitch(),
              const SizedBox(height: 12),
              _buildQr(qrData, network, amounts, symbol, networkName),
              if (_qrFormat == _QrFormat.binance) ...[
                const SizedBox(height: 8),
                Text(
                  checkout.binanceHint,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: NexoraStyle.gray, fontSize: 12),
                ),
              ],
              const SizedBox(height: 24),
              _buildMethodBar(asset, network),
              const SizedBox(height: 16),
              _buildInfoField(
                label: checkout.sendExactly,
                value: _formatAmount(amounts.remaining),
                copyKey: 'amount',
                copyValue: _plainAmount(amounts.remaining),
              ),
              if (amounts.hasPayment) ...[
                _buildPartialPayment(amounts),
                const SizedBox(height: 16),
              ],
              _buildInfoField(
                label: I18n.t.modal.labels.address,
                value: qrData.address,
                copyKey: 'address',
                copyValue: qrData.address,
              ),
              _buildNetworkWarning(symbol, networkName),
              const SizedBox(height: 12),
              _buildWarningItem(I18n.t.modal.warnings.noNFT),
            ],
            const SizedBox(height: 16),
            _buildNoReloadBanner(),
            const SizedBox(height: 16),
            if (_isSandbox) ...[
              _buildSandboxInfoBanner(),
              const SizedBox(height: 16),
              if (!_checkingExpiry)
                _primaryButton(
                  I18n.t.modal.sandbox.simulateButton,
                  _showSandboxSheet,
                ),
            ] else if (qrData.paymentUrl != null && !_checkingExpiry)
              _primaryButton(
                I18n.t.modal.actions.payFromDevice,
                _handlePayFromDevice,
              ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildCheckingExpiry() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
      decoration: BoxDecoration(
        color: NexoraStyle.cloud,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(children: [
        _DotsLoader(),
        const SizedBox(height: 16),
        Text(
          I18n.t.modal.checkout.checkingExpiry,
          textAlign: TextAlign.center,
          style: const TextStyle(color: NexoraStyle.black, fontSize: 15),
        ),
      ]),
    );
  }

  Widget _buildQrFormatSwitch() {
    Widget option(String label, _QrFormat format, Widget icon) {
      final selected = _qrFormat == format;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          child: InkWell(
            borderRadius: BorderRadius.circular(NexoraStyle.buttonRadius),
            onTap: () => setState(() => _qrFormat = format),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? NexoraStyle.black : Colors.white,
                borderRadius: BorderRadius.circular(NexoraStyle.buttonRadius),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  icon,
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: selected ? Colors.white : NexoraStyle.black,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        border: Border.all(color: NexoraStyle.silver),
        borderRadius: BorderRadius.circular(NexoraStyle.buttonRadius + 4),
      ),
      child: Row(children: [
        option(
          I18n.t.modal.checkout.qrAnyWallet,
          _QrFormat.anyWallet,
          Icon(
            Icons.qr_code_2,
            size: 18,
            color: _qrFormat == _QrFormat.anyWallet
                ? Colors.white
                : NexoraStyle.black,
          ),
        ),
        option(
          I18n.t.modal.checkout.qrBinance,
          _QrFormat.binance,
          const BinanceMark(),
        ),
      ]),
    );
  }

  Widget _buildQr(
    QrResponseData qrData,
    Network? network,
    PaymentAmounts amounts,
    String symbol,
    String networkName,
  ) {
    final String data;
    if (_isSandbox) {
      data = I18n.t.modal.sandbox.qrPlaceholder;
    } else if (_qrFormat == _QrFormat.binance && network != null) {
      data = PaymentMethods.binanceQrData(qrData.address, network);
    } else {
      data = qrData.address;
    }

    return Column(children: [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: NexoraStyle.silver),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            QrImageView(
              data: data,
              size: 180,
              // H: the center logo overlay hides part of the code.
              errorCorrectionLevel: QrErrorCorrectLevel.H,
            ),
            Container(
              width: 40,
              height: 40,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
              ),
              child: CatalogIcon(
                network?.image,
                size: 32,
                fallback: const NexoraMark(size: 32),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Text(
        I18n.interpolate(I18n.t.modal.checkout.qrCaption, {
          'amount': _formatAmount(amounts.remaining),
          'network': networkName,
        }),
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: NexoraStyle.black,
          fontSize: 16,
          fontWeight: FontWeight.bold,
        ),
      ),
    ]);
  }

  Widget _buildMethodBar(Asset? asset, Network? network) {
    final enabled = _canChangeMethod;
    final hasNetworkChoice = (asset?.networks.length ?? 0) > 1;

    Widget selector({
      required String label,
      required String value,
      required String? image,
      required bool canTap,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: Semantics(
          button: canTap,
          label: label,
          child: InkWell(
            onTap: canTap ? onTap : null,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: NexoraStyle.silver),
              ),
              child: Row(children: [
                if (image != null && image.isNotEmpty) ...[
                  CatalogIcon(image),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: const TextStyle(
                            color: NexoraStyle.gray, fontSize: 12),
                      ),
                      Text(
                        value,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: NexoraStyle.black,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
                if (canTap)
                  const Icon(Icons.expand_more, color: NexoraStyle.gray),
              ]),
            ),
          ),
        ),
      );
    }

    return Column(children: [
      Row(children: [
        selector(
          label: I18n.t.modal.checkout.assetLabel,
          value: asset?.symbol ?? '',
          image: asset?.image,
          canTap: enabled && _assets.length > 1,
          onTap: _pickAsset,
        ),
        const SizedBox(width: 12),
        selector(
          label: I18n.t.modal.labels.network,
          value: network?.name ?? '',
          image: network?.image,
          canTap: enabled && hasNetworkChoice,
          onTap: _pickNetwork,
        ),
      ]),
      if (_changingMethod) ...[
        const SizedBox(height: 12),
        const LinearProgressIndicator(color: NexoraStyle.black),
      ],
      if (_methodError case final error?) ...[
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: Text(
            error,
            textAlign: TextAlign.center,
            style: const TextStyle(color: NexoraStyle.error, fontSize: 13),
          ),
        ),
      ],
    ]);
  }

  Future<T?> _showOptionSheet<T>({
    required String title,
    String? hint,
    required List<T> options,
    required String Function(T) labelOf,
    required String Function(T) imageOf,
    required bool Function(T) isSelected,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
              child: Text(
                title,
                style: const TextStyle(
                  color: NexoraStyle.black,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (hint != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  hint,
                  style: const TextStyle(color: NexoraStyle.gray, fontSize: 13),
                ),
              ),
            for (final option in options)
              ListTile(
                leading: imageOf(option).isEmpty
                    ? null
                    : CatalogIcon(imageOf(option), size: 28),
                title: Text(
                  labelOf(option),
                  style: const TextStyle(
                    color: NexoraStyle.black,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                trailing: isSelected(option)
                    ? const Icon(Icons.check, color: NexoraStyle.black)
                    : null,
                onTap: () => Navigator.pop(context, option),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAsset() async {
    final picked = await _showOptionSheet<Asset>(
      title: I18n.t.modal.checkout.selectAssetSheet,
      options: _assets.where((a) => a.networks.isNotEmpty).toList(),
      labelOf: (asset) => '${asset.symbol} · ${asset.name}',
      imageOf: (asset) => asset.image,
      isSelected: (asset) => asset.id == _asset?.id,
    );
    if (picked == null || !mounted) return;
    final network = PaymentMethods.networkFor(picked);
    if (network != null) await _changeMethod(picked, network);
  }

  Future<void> _pickNetwork() async {
    final asset = _asset;
    if (asset == null) return;
    final picked = await _showOptionSheet<Network>(
      title: I18n.interpolate(
          I18n.t.modal.checkout.selectNetworkSheet, {'symbol': asset.symbol}),
      hint: I18n.t.modal.checkout.networkHint,
      options: asset.networks,
      labelOf: (network) => network.name,
      imageOf: (network) => network.image,
      isSelected: (network) => network.id == _network?.id,
    );
    if (picked == null || !mounted) return;
    await _changeMethod(asset, picked);
  }

  Widget _buildPartialPayment(PaymentAmounts amounts) {
    Widget row(String label, String value) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label,
                style: const TextStyle(color: NexoraStyle.gray, fontSize: 13)),
            Text(
              value,
              style: const TextStyle(
                color: NexoraStyle.black,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ],
        );

    final progress = amounts.total > 0
        ? (amounts.paid / amounts.total).clamp(0.0, 1.0)
        : 0.0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NexoraStyle.cloud,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: NexoraStyle.silver),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            I18n.t.modal.checkout.partialNotice,
            style: const TextStyle(color: NexoraStyle.black, fontSize: 13),
          ),
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: progress,
            color: NexoraStyle.black,
            backgroundColor: NexoraStyle.silver,
          ),
          const SizedBox(height: 12),
          row('${I18n.t.modal.checkout.paidLabel}:',
              _formatAmount(amounts.paid)),
          const SizedBox(height: 4),
          row('${I18n.t.modal.checkout.remainingLabel}:',
              _formatAmount(amounts.remaining)),
        ],
      ),
    );
  }

  Widget _buildNetworkWarning(String symbol, String networkName) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: NexoraStyle.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.warning_amber_rounded,
              color: NexoraStyle.error, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: buildRichText(
              I18n.interpolate(I18n.t.modal.checkout.onlyNetworkWarning, {
                'symbol': symbol,
                'network': networkName,
              }),
              baseStyle:
                  const TextStyle(color: NexoraStyle.black, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWarningItem(String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: CircleAvatar(radius: 2, backgroundColor: NexoraStyle.black),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: buildRichText(
            text,
            baseStyle: const TextStyle(color: NexoraStyle.black, fontSize: 12),
          ),
        ),
      ],
    );
  }

  Widget _buildNoReloadBanner() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NexoraStyle.carbon,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(children: [
        buildRichText(
          I18n.t.modal.info.noReloadPageTitle,
          textAlign: TextAlign.center,
          baseStyle: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 16,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          I18n.t.modal.info.noReloadPageSubTitle,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontSize: 14),
        ),
      ]),
    );
  }

  Widget _buildSandboxBadge() {
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: NexoraStyle.cloud,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: NexoraStyle.black),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Text(
          I18n.t.modal.sandbox.badge,
          style: const TextStyle(
            color: NexoraStyle.black,
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
        ),
      ),
    );
  }

  Widget _buildSandboxInfoBanner() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NexoraStyle.cloud,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: NexoraStyle.black),
      ),
      child: buildRichText(
        I18n.t.modal.sandbox.qrInfo,
        textAlign: TextAlign.center,
        baseStyle: const TextStyle(
          color: NexoraStyle.carbon,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildResult() {
    final bool isSuccess = _finalResult is ClientResponse;
    final result = _finalResult;
    final bool isExpired =
        result is ClientError && result.code == ClientCode.paymentTimeout;
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isSuccess
                  ? Icons.check_circle_outline
                  : isExpired
                      ? Icons.timer_off_outlined
                      : Icons.error_outline,
              color: isSuccess ? NexoraStyle.success : NexoraStyle.error,
              size: 80,
            ),
            const SizedBox(height: 24),
            buildRichText(
              isSuccess
                  ? I18n.t.modal.titles.success
                  : isExpired
                      ? I18n.t.modal.checkout.expiredTitle
                      : I18n.t.modal.titles.error,
              baseStyle: const TextStyle(
                color: NexoraStyle.black,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            buildRichText(
              isSuccess
                  ? '${I18n.t.modal.success.message} ${I18n.t.modal.success.message2}'
                  : (_finalResult?.message ?? I18n.t.errors.generic),
              textAlign: TextAlign.center,
              baseStyle:
                  const TextStyle(color: NexoraStyle.black, fontSize: 15),
            ),
            if (_expiredWithPayment) ...[
              const SizedBox(height: 16),
              _CopyableCode(code: widget.options.processId),
            ],
            if (isSuccess) ...[
              const SizedBox(height: 32),
              Text(
                I18n.t.modal.success.details,
                style: const TextStyle(
                  color: NexoraStyle.black,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  decoration: TextDecoration.underline,
                ),
              ),
              const SizedBox(height: 24),
              if (widget.productTitle.isNotEmpty)
                _buildInfoField(
                  label: I18n.t.modal.labels.product,
                  value: widget.productTitle,
                ),
              _buildInfoField(
                label: I18n.t.modal.labels.amount,
                value: _formatAmount(_amounts?.total ?? _qrData?.amount ?? 0),
              ),
            ] else ...[
              const SizedBox(height: 32),
              _primaryButton(
                I18n.t.modal.actions.close,
                () => Navigator.pop(context),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildInfoField({
    required String label,
    required String value,
    String? copyKey,
    String? copyValue,
  }) {
    final copied = copyKey != null && _copied == copyKey;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: NexoraStyle.silver),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SelectableText(
                    value,
                    maxLines: 1,
                    style: const TextStyle(
                        color: NexoraStyle.carbon, fontSize: 14),
                  ),
                ),
                if (copyKey != null)
                  Material(
                    color: NexoraStyle.carbon,
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: copied
                          ? null
                          : () => _copy(copyKey, copyValue ?? value),
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 70),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        alignment: Alignment.center,
                        child: Text(
                          copied
                              ? I18n.t.modal.actions.copied
                              : I18n.t.modal.actions.copy,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Positioned(
            top: -10,
            left: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              color: Colors.white,
              child: Text(
                label,
                style: const TextStyle(color: NexoraStyle.gray, fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Expira en mm:ss", in the alert color for the last 2 minutes.
class _Countdown extends StatelessWidget {
  const _Countdown({required this.remaining});

  final Stream<Duration> remaining;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration>(
      stream: remaining,
      builder: (context, snapshot) {
        final left = snapshot.data;
        final urgent = left != null && left < const Duration(minutes: 2);
        final time = left == null
            ? '--:--'
            : '${left.inMinutes.toString().padLeft(2, '0')}:'
                '${(left.inSeconds % 60).toString().padLeft(2, '0')}';
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: urgent
                ? NexoraStyle.error.withValues(alpha: 0.1)
                : NexoraStyle.cloud,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            I18n.interpolate(I18n.t.modal.checkout.expiresIn, {'time': time}),
            style: TextStyle(
              color: urgent ? NexoraStyle.error : NexoraStyle.black,
              fontWeight: FontWeight.bold,
              fontSize: 14,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        );
      },
    );
  }
}

/// "¿Salir del pago?" with "Salir" / "Seguir pagando". `true` leaves.
class _LeaveDialog extends StatelessWidget {
  const _LeaveDialog({required this.body, this.paymentCode});

  final String body;

  /// Shown under [body], copyable, when part of the payment arrived.
  final String? paymentCode;

  @override
  Widget build(BuildContext context) {
    final checkout = I18n.t.modal.checkout;
    return Dialog(
      backgroundColor: NexoraStyle.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                checkout.leaveTitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: NexoraStyle.black,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                body,
                textAlign: TextAlign.center,
                style: const TextStyle(color: NexoraStyle.black, fontSize: 14),
              ),
              if (paymentCode case final code?) ...[
                const SizedBox(height: 12),
                _CopyableCode(code: code),
              ],
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context, false),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: NexoraStyle.black,
                    foregroundColor: Colors.white,
                    shape: NexoraStyle.buttonShape,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Text(checkout.leaveStay),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  style: TextButton.styleFrom(
                    foregroundColor: NexoraStyle.error,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Text(checkout.leaveConfirm),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The payment code in a box with "Copiar": the buyer gives it to support.
class _CopyableCode extends StatefulWidget {
  const _CopyableCode({required this.code});

  final String code;

  @override
  State<_CopyableCode> createState() => _CopyableCodeState();
}

class _CopyableCodeState extends State<_CopyableCode> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    setState(() => _copied = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: NexoraStyle.cloud,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: NexoraStyle.silver),
      ),
      child: Row(children: [
        Expanded(
          child: SelectableText(
            widget.code,
            style: const TextStyle(
              color: NexoraStyle.black,
              fontSize: 13,
              fontFamily: 'monospace',
            ),
          ),
        ),
        const SizedBox(width: 8),
        Material(
          color: NexoraStyle.carbon,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: _copied ? null : _copy,
            child: Container(
              constraints: const BoxConstraints(minWidth: 70),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              alignment: Alignment.center,
              child: Text(
                _copied
                    ? I18n.t.modal.actions.copied
                    : I18n.t.modal.actions.copy,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _DotsLoader extends StatefulWidget {
  @override
  State<_DotsLoader> createState() => _DotsLoaderState();
}

class _DotsLoaderState extends State<_DotsLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const baseSizes = [12.0, 16.0, 20.0, 16.0, 12.0];
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(baseSizes.length, (index) {
        return AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final delay = index * 0.15;
            final progress = (_controller.value - delay).clamp(0.0, 1.0);
            final double scale = 0.8 +
                (0.4 *
                    Curves.easeInOut.transform(
                        (1.0 - (progress - 0.5).abs() * 2).clamp(0.0, 1.0)));
            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 4),
              width: baseSizes[index] * scale,
              height: baseSizes.reduce(max),
              decoration: const BoxDecoration(
                color: NexoraStyle.black,
                shape: BoxShape.circle,
              ),
            );
          },
        );
      }),
    );
  }
}
