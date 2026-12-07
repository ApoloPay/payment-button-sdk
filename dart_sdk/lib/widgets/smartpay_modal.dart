import 'dart:async';
import 'dart:math';
import 'package:nexora_smartpay_sdk/utils/amount_formatter.dart';
import 'package:nexora_smartpay_sdk/utils/build_rich_text.dart';
import 'package:nexora_smartpay_sdk/widgets/Info_modal.dart';
import 'package:nexora_smartpay_sdk/widgets/scrollbar.dart';
import 'package:flutter/material.dart';
import 'package:nexora_smartpay_sdk/utils/nexora_style.dart';
import 'package:flutter/services.dart';
import 'package:nexora_smartpay_sdk/i18n/i18n.dart';
import 'package:nexora_smartpay_sdk/models/client_response.dart';
import 'package:nexora_smartpay_sdk/models/asset.dart';
import 'package:nexora_smartpay_sdk/models/network.dart';
import 'package:nexora_smartpay_sdk/models/smartpay_models.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:nexora_smartpay_sdk/assets/nexora_mark.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/smartpay_service.dart';

enum ModalStep { selectAsset, selectNetwork, showQr, processing, result }

enum SandboxOutcome { success, partial, error, expired }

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

class _SmartPayModalState extends State<SmartPayModal>
    with SingleTickerProviderStateMixin {
  final scrollControllerAssets = ScrollController();
  final scrollControllerNetworks = ScrollController();
  final scrollControllerQr = ScrollController();

  late SmartPayService _service;
  ModalStep _currentStep = ModalStep.selectAsset;
  bool _isLoading = true;
  List<Asset> _assets = [];
  Asset? _selectedAsset;
  Network? _selectedNetwork;
  QrResponseData? _qrData;
  ClientResponseBase? _finalResult;
  Timer? _timer;
  bool _isCopied = false;

  /// Confirming the selected network failed: shown above the network list.
  String? _networkError;
  final StreamController<String> _timerController =
      StreamController<String>.broadcast();

  @override
  void initState() {
    super.initState();
    _initService();
    _loadAssets();
  }

  void _initService() {
    _service = SmartPayService(SmartPayOptions(
      client: widget.options.client,
      processId: widget.options.processId,
      onSuccess: (res) {
        _currentStep = ModalStep.processing;
        if (mounted) setState(() {});

        Future.delayed(const Duration(seconds: 2), () {
          _finalResult = res;
          _currentStep = ModalStep.result;
          if (mounted) setState(() {});
        });
      },
      onPartialPayment: (res) {
        _finalResult = res;
        _currentStep = ModalStep.showQr;
        if (mounted) setState(() {});
      },
      onError: (err) {
        _finalResult = err;
        _currentStep = ModalStep.result;
        if (mounted) setState(() {});
      },
    ));
  }

  @override
  void didUpdateWidget(covariant SmartPayModal oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new process means the previous QR/simulated result (e.g. a sandbox
    // partial payment) no longer applies — clear it before loading the next one.
    if (oldWidget.options.processId != widget.options.processId) {
      _timer?.cancel();
      _service.disconnectWebSocket();
      _currentStep = ModalStep.selectAsset;
      _isLoading = true;
      _selectedAsset = null;
      _selectedNetwork = null;
      _qrData = null;
      _finalResult = null;
      _isCopied = false;
      _initService();
      if (mounted) setState(() {});
      _loadAssets();
    }
  }

  /// A failure (timeout, host down) leaves [_assets] empty, and the first
  /// step then shows the error with a retry (see [_buildCatalogError]).
  Future<void> _loadAssets() async {
    if (mounted && !_isLoading) setState(() => _isLoading = true);
    try {
      final assets = await _service.getAssets();
      _assets = assets;
    } catch (err) {
      debugPrint('Error loading assets: $err');
    }
    _isLoading = false;
    if (mounted) setState(() {});
  }

  Widget _buildCatalogError() {
    return Column(
      children: [
        _buildStepTitleAndSubtitle(
          title: I18n.t.modal.titles.selectAsset,
          subtitle: I18n.t.errors.dataLoadError,
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: 350,
          child: ElevatedButton(
            onPressed: _loadAssets,
            style: ElevatedButton.styleFrom(
              backgroundColor: NexoraStyle.black,
              foregroundColor: Colors.white,
              shape: NexoraStyle.buttonShape,
              padding: const EdgeInsets.symmetric(horizontal: 24),
            ),
            child: Text(I18n.t.modal.actions.retry),
          ),
        ),
      ],
    );
  }

  void _startTimer(int expiresAtMs) {
    _timer?.cancel();

    _updateTimerStream(expiresAtMs);

    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      _updateTimerStream(expiresAtMs);
    });
  }

  void _updateTimerStream(int expiresAtMs) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final distance = expiresAtMs - now;

    if (distance <= 0) {
      _handleTimerExpired();
      return;
    }

    final minutes = distance ~/ 60000;
    final seconds = (distance % 60000) ~/ 1000;

    final minLabel = I18n.t.modal.labels.minutes;
    final secLabel = I18n.t.modal.labels.seconds;

    final m = minutes.toString().padLeft(2, '0');
    final s = seconds.toString().padLeft(2, '0');

    _timerController.add('$m $minLabel : $s $secLabel');
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timerController.close();
    _service.disconnectWebSocket();
    super.dispose();
  }

  void _handleTimerExpired() {
    final minLabel = I18n.t.modal.labels.minutes;
    final secLabel = I18n.t.modal.labels.seconds;

    _timer?.cancel();
    _timerController.add('00 $minLabel : 00 $secLabel');

    _currentStep = ModalStep.result;
    _finalResult = ClientError(
      code: ClientCode.paymentTimeout,
      message: I18n.t.errors.timeout,
    );
    if (mounted) setState(() {});
  }

  bool get _isSandbox => widget.options.client.isSandbox;

  void _simulateOutcome(SandboxOutcome outcome) {
    Navigator.pop(context); // close the sandbox picker sheet

    switch (outcome) {
      case SandboxOutcome.success:
        setState(() => _currentStep = ModalStep.processing);
        Future.delayed(const Duration(seconds: 2), () {
          _finalResult = ClientResponse<QrResponseData>(
            code: ClientCode.paymentSuccess,
            message: I18n.t.successes.success,
            result: _qrData,
          );
          _currentStep = ModalStep.result;
          if (mounted) setState(() {});
        });
        break;

      case SandboxOutcome.partial:
        final num total = _qrData?.amount ?? 0;
        _finalResult = ClientResponse<PartialPaymentResponseData>(
          code: ClientCode.paymentPartial,
          message: I18n.t.modal.sandbox.partialMessage,
          result: PartialPaymentResponseData(
            id: _qrData?.id ?? '',
            network: _selectedNetwork?.network ?? '',
            asset: _selectedAsset?.symbol ?? '',
            amount: total,
            amountPaid: total * 0.4,
            status: 'pending',
          ),
        );
        _currentStep = ModalStep.showQr;
        if (mounted) setState(() {});
        break;

      case SandboxOutcome.error:
        _finalResult = ClientError(
          code: ClientCode.paymentFailed,
          message: I18n.t.errors.sandboxSimulatedError,
        );
        _currentStep = ModalStep.result;
        if (mounted) setState(() {});
        break;

      case SandboxOutcome.expired:
        _handleTimerExpired();
        break;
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
        Widget buildOption(String label, SandboxOutcome outcome) {
          return ListTile(
            title: Text(
              label,
              style: const TextStyle(
                color: NexoraStyle.black,
                fontWeight: FontWeight.w600,
              ),
            ),
            onTap: () => _simulateOutcome(outcome),
          );
        }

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
              buildOption(
                  I18n.t.modal.sandbox.actions.success, SandboxOutcome.success),
              buildOption(
                  I18n.t.modal.sandbox.actions.partial, SandboxOutcome.partial),
              buildOption(
                  I18n.t.modal.sandbox.actions.error, SandboxOutcome.error),
              buildOption(
                  I18n.t.modal.sandbox.actions.expired, SandboxOutcome.expired),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSandboxBadge() {
    return Container(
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
    );
  }

  Widget _buildSandboxInfoBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NexoraStyle.cloud,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: NexoraStyle.black),
      ),
      child: _buildRichText(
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

  Widget _buildSimulatePaymentButton() {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      width: double.infinity,
      child: ElevatedButton(
        onPressed: _showSandboxSheet,
        style: ElevatedButton.styleFrom(
          backgroundColor: NexoraStyle.black,
          foregroundColor: Colors.white,
          shape: NexoraStyle.buttonShape,
          padding: const EdgeInsets.symmetric(horizontal: 24),
        ),
        child: Text(I18n.t.modal.sandbox.simulateButton),
      ),
    );
  }

  void onPopInvokedWithResult(bool didPop, dynamic result) {
    if (!didPop) return;

    if (_finalResult is ClientResponse) {
      switch (_finalResult?.code) {
        case ClientCode.paymentPartial:
          widget.options.onPartialPayment?.call(
            _finalResult as ClientResponse<PartialPaymentResponseData>,
          );
          break;

        default:
          widget.options.onSuccess?.call(
            _finalResult as ClientResponse<QrResponseData>,
          );
          break;
      }
    } else if (_finalResult is ClientError) {
      switch (_finalResult?.code) {
        case ClientCode.paymentTimeout:
          widget.onExpired?.call(_finalResult as ClientError);
          break;

        default:
          widget.options.onError?.call(_finalResult as ClientError);
          break;
      }
    } else {
      widget.onDismissed?.call();
    }
  }

  Future<void> handleSelectNetwork(Network network) async {
    if (!network.isApoloPay) {
      final response = await InfoModal.show(
        context,
        title: I18n.t.modal.info.disclaimerTitle,
        content: (context, style) {
          return buildRichText(
            I18n.t.modal.info.disclaimerConfirmation,
            baseStyle: style,
          );
        },
      );
      if (response != true) return;
    }

    setState(() {
      _isLoading = true;
      _networkError = null;
    });

    try {
      final qrData = await _service.fetchQrCodeDetails(
        assetId: _selectedAsset!.id,
        networkId: network.id,
      );
      _qrData = qrData;
      // A fresh QR means any previous simulated/socket result (e.g. a sandbox
      // partial payment) no longer applies to this process.
      _finalResult = null;
      _selectedNetwork = network;
      _currentStep = ModalStep.showQr;
      _isLoading = false;

      if (mounted) setState(() {});
      _startTimer(qrData.expiresAtMs);
    } on ClientError catch (err) {
      if (err.code == ClientCode.paymentProcessNotAvailable) {
        _finalResult = err;
        _currentStep = ModalStep.result;
        _isLoading = false;
        if (mounted) setState(() {});
        return;
      }

      debugPrint('Error fetching QR details: ${err.message}');

      _networkError =
          err.message.isNotEmpty ? err.message : I18n.t.errors.qrFetchError;
      _isLoading = false;
      if (mounted) setState(() {});
    } catch (err) {
      debugPrint('Error fetching QR details: $err');

      _networkError = I18n.t.errors.qrFetchError;
      _isLoading = false;
      if (mounted) setState(() {});
    }
  }

  /// Back from the QR to the network list, like the JS SDK: that QR is no
  /// longer being paid here, so stop its countdown and its socket (otherwise
  /// the timer could still expire the modal from the network list).
  void _leaveQr() {
    _timer?.cancel();
    _service.disconnectWebSocket();
    _qrData = null;
    _finalResult = null;
    _currentStep = ModalStep.selectNetwork;
  }

  Future<void> _handlePayFromDevice() async {
    final targetUrl = _qrData?.paymentUrl;

    if (targetUrl == null) return;

    final uri = Uri.parse(targetUrl);
    try {
      await launchUrl(uri);
    } catch (e) {
      debugPrint('Error launching URL: $e');
    }
  }

  Widget _buildRichText(String text,
      {TextStyle? baseStyle, TextAlign textAlign = TextAlign.start}) {
    final List<TextSpan> spans = [];
    final RegExp regExp = RegExp(r'(<[^>]+>|[^<]+)');
    final Iterable<Match> matches = regExp.allMatches(text);

    bool isHighlight = false;
    bool isBold = false;

    for (final match in matches) {
      final String part = match.group(0)!;
      if (part.startsWith('<')) {
        final tag = part.toLowerCase();
        if (tag.contains('highlight')) {
          isHighlight = true;
        } else if (tag == '</span>') {
          isHighlight = false;
        } else if (tag == '<strong>') {
          isBold = true;
        } else if (tag == '</strong>') {
          isBold = false;
        } else if (tag.startsWith('<br')) {
          spans.add(const TextSpan(text: '\n'));
        }
      } else {
        spans.add(TextSpan(
          text: part,
          style: TextStyle(
            // Monochrome: highlights are bold in the surrounding color, so
            // they also read on the dark banners.
            fontWeight: isBold || isHighlight ? FontWeight.bold : null,
          ),
        ));
      }
    }

    return RichText(
      textAlign: textAlign,
      text: TextSpan(
        style: baseStyle ??
            const TextStyle(color: NexoraStyle.black, fontSize: 14),
        children: spans,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isDesktop = MediaQuery.of(context).size.width > 880;

    return PopScope(
      onPopInvokedWithResult: onPopInvokedWithResult,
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
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: _buildCurrentStep(),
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _currentStep != ModalStep.selectAsset &&
                  _currentStep != ModalStep.result
              ? IconButton(
                  icon: const Icon(Icons.arrow_back, color: NexoraStyle.gray),
                  onPressed: () {
                    setState(() {
                      _networkError = null;
                      if (_currentStep == ModalStep.selectNetwork) {
                        _currentStep = ModalStep.selectAsset;
                      } else if (_currentStep == ModalStep.showQr) {
                        _leaveQr();
                      }
                    });
                  },
                )
              : const SizedBox(width: 48),
          IconButton(
            icon: const Icon(Icons.close, color: NexoraStyle.gray),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }

  Widget _buildStepTitleAndSubtitle({required String title, String? subtitle}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SizedBox(height: 8),
        _buildRichText(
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

  Widget _buildProcessingStep() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SizedBox(height: 20),
        _DotsLoader(),
        const SizedBox(height: 24),
        _buildRichText(
          I18n.t.modal.titles.processing,
          baseStyle: const TextStyle(
            color: NexoraStyle.black,
            fontSize: 24,
            fontWeight: FontWeight.bold,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: NexoraStyle.carbon,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(children: [
            _buildRichText(
              I18n.t.modal.info.noReloadPageTitle,
              textAlign: TextAlign.center,
              baseStyle: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 16),
            ),
            const SizedBox(height: 4),
            Text(
              I18n.t.modal.info.noReloadPageSubTitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.normal,
                  fontSize: 14),
            ),
          ]),
        ),
        const SizedBox(height: 24),
        _buildInfoField(
          label:
              "${I18n.t.modal.labels.amountSent} (${_selectedAsset?.symbol})",
          value: amountFormatter(
            _qrData?.amount,
            symbol: _selectedAsset?.symbol,
            locale: widget.locale,
          ),
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _buildCurrentStep() {
    if (_isLoading) return const Center(child: CircularProgressIndicator());

    switch (_currentStep) {
      case ModalStep.selectAsset when _assets.isEmpty:
        return _buildCatalogError();
      case ModalStep.selectAsset:
        return Column(
          children: [
            _buildStepTitleAndSubtitle(
              title: I18n.t.modal.titles.selectAsset,
              subtitle: I18n.t.modal.subTitles.selectAsset,
            ),
            Expanded(child: _buildAssetList()),
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 24),
              child: Text(
                I18n.t.modal.info.selectNetworkLater,
                style: const TextStyle(
                  color: NexoraStyle.black,
                  fontSize: 16,
                  fontWeight: FontWeight.normal,
                ),
              ),
            ),
          ],
        );
      case ModalStep.selectNetwork:
        return Column(
          children: [
            _buildStepTitleAndSubtitle(
              title: I18n.t.modal.titles.selectNetwork,
              subtitle: I18n.t.modal.subTitles.selectNetwork,
            ),
            if (_networkError case final error?)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: NexoraStyle.error.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: NexoraStyle.error,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            Expanded(child: _buildNetworkList()),
          ],
        );
      case ModalStep.showQr:
        return Column(
          children: [
            _buildStepTitleAndSubtitle(
              title: I18n.interpolate(
                I18n.t.modal.titles.scanQr,
                {'symbol': _selectedAsset?.symbol ?? ''},
              ),
              subtitle:
                  widget.productTitle.isNotEmpty ? widget.productTitle : null,
            ),
            Expanded(child: _buildQrView()),
          ],
        );
      case ModalStep.processing:
        return _buildProcessingStep();
      case ModalStep.result:
        return _buildResult();
    }
  }

  Widget _buildAssetList() {
    return CustomScrollbar(
      controller: scrollControllerAssets,
      child: ListView.builder(
        controller: scrollControllerAssets,
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: _assets.length,
        itemBuilder: (context, index) {
          final asset = _assets[index];
          return _buildSelectionCard(
            title: asset.symbol,
            subtitle: asset.name,
            imageUrl: asset.image,
            onTap: () {
              setState(() {
                _selectedAsset = asset;
                _currentStep = ModalStep.selectNetwork;
              });
            },
          );
        },
      ),
    );
  }

  Widget _buildSelectionCard({
    required String title,
    required String subtitle,
    required String imageUrl,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: NexoraStyle.silver),
            boxShadow: [
              BoxShadow(
                color: NexoraStyle.black.withValues(alpha: 0.04),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              imageUrl.isNotEmpty
                  ? Image.network(
                      imageUrl,
                      width: 40,
                      height: 40,
                      filterQuality: FilterQuality.high,
                      errorBuilder: (ctx, _, __) => const Icon(
                          Icons.monetization_on,
                          size: 40,
                          color: NexoraStyle.black),
                    )
                  : const NexoraMark(size: 40),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: NexoraStyle.black,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: NexoraStyle.gray,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNetworkList() {
    final networks = _selectedAsset?.networks ?? [];
    return CustomScrollbar(
      controller: scrollControllerNetworks,
      child: ListView.builder(
        controller: scrollControllerNetworks,
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: networks.length,
        itemBuilder: (context, index) {
          final network = networks[index];
          return _buildSelectionCard(
            title: network.name,
            subtitle: '',
            imageUrl: network.isApoloPay
                ? ''
                : network
                    .image, // Empty: the card falls back to the Nexora mark
            onTap: () => handleSelectNetwork(network),
          );
        },
      ),
    );
  }

  Widget _buildQrView() {
    if (_qrData == null) {
      return Center(
        child: Text(I18n.t.modal.titles.error,
            style: const TextStyle(color: NexoraStyle.black)),
      );
    }

    final partialPaymentResponseData = _finalResult
            is ClientResponse<PartialPaymentResponseData>
        ? (_finalResult as ClientResponse<PartialPaymentResponseData>).result
        : null;

    final String symbol = _selectedAsset?.symbol ?? '';

    final double currentAmountPaid =
        (partialPaymentResponseData?.amountPaid ?? _qrData?.amountPaid ?? 0)
            .toDouble();
    final double remainingAmount =
        (partialPaymentResponseData?.amount ?? _qrData?.amount ?? 0).toDouble();
    final double remainingAmountForPay = remainingAmount - currentAmountPaid;

    final warningToken =
        I18n.interpolate(I18n.t.modal.warnings.onlyToken, {'symbol': symbol});

    final int diffMs =
        _qrData!.expiresAtMs - DateTime.now().millisecondsSinceEpoch;
    final int minutesLeft = (diffMs / (1000 * 60)).ceil();
    final String timeWindow = '${minutesLeft > 0 ? minutesLeft : 0} min';

    final warningTimer =
        I18n.interpolate(I18n.t.modal.warnings.timer, {'time': timeWindow});

    final bool isApoloPay = _selectedNetwork?.isApoloPay ?? false;

    // Widget auxiliar para las filas de balance
    Widget buildBalanceRow(String label, String value,
        {required bool isHighlight}) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(color: NexoraStyle.gray, fontSize: 13),
          ),
          Text(
            value,
            style: TextStyle(
              color: isHighlight ? NexoraStyle.black : NexoraStyle.black,
              fontWeight: FontWeight.bold,
              fontSize: isHighlight ? 14 : 13,
            ),
          ),
        ],
      );
    }

    return CustomScrollbar(
      controller: scrollControllerQr,
      child: SingleChildScrollView(
        controller: scrollControllerQr,
        child: Column(children: [
          StreamBuilder<String>(
            stream: _timerController.stream,
            initialData: '-- min : -- seg',
            builder: (context, snapshot) {
              return Text(
                snapshot.data!,
                style: const TextStyle(
                  color: NexoraStyle.black,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  letterSpacing: 1.0,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              );
            },
          ),

          // --- BALANCE CARD (PAGO PARCIAL) ---
          if (currentAmountPaid > 0) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: NexoraStyle.cloud, // Fondo naranja muy suave
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: NexoraStyle.silver,
                  width: 1,
                ),
              ),
              child: Column(children: [
                buildBalanceRow(
                  "${I18n.t.modal.labels.paid}:",
                  amountFormatter(
                    currentAmountPaid,
                    symbol: symbol,
                    locale: widget.locale,
                  ),
                  isHighlight: false,
                ),
                const SizedBox(height: 4),
                buildBalanceRow(
                  "${I18n.t.modal.labels.remainingToPay}:",
                  amountFormatter(
                    remainingAmount,
                    symbol: symbol,
                    locale: widget.locale,
                  ),
                  isHighlight: true,
                ),
              ]),
            ),
          ],

          const SizedBox(height: 16),
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: NexoraStyle.silver),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 15,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    QrImageView(
                      data: _isSandbox
                          ? I18n.t.modal.sandbox.qrPlaceholder
                          : _qrData!.address,
                      size: 180,
                      // H: the center logo overlay hides part of the code.
                      errorCorrectionLevel: QrErrorCorrectLevel.H,
                    ),
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      padding: const EdgeInsets.all(4),
                      child: isApoloPay
                          ? const NexoraMark(size: 32)
                          // Sandbox fallback networks have no image (empty).
                          : ((_selectedNetwork?.image.isNotEmpty ?? false)
                              ? Image.network(_selectedNetwork!.image,
                                  filterQuality: FilterQuality.high)
                              : const Icon(Icons.qr_code,
                                  color: NexoraStyle.black)),
                    ),
                  ],
                ),
              ),
              Positioned(
                bottom: -12,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.1),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Text(
                    amountFormatter(
                      remainingAmountForPay,
                      symbol: symbol,
                      locale: widget.locale,
                    ),
                    style: const TextStyle(
                        color: NexoraStyle.black,
                        fontSize: 16,
                        fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 32),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: NexoraStyle.carbon,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(children: [
              _buildRichText(
                I18n.t.modal.info.noReloadPageTitle,
                textAlign: TextAlign.center,
                baseStyle: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16),
              ),
              const SizedBox(height: 4),
              Text(
                I18n.t.modal.info.noReloadPageSubTitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.normal,
                    fontSize: 14),
              ),
            ]),
          ),
          SizedBox(height: isApoloPay ? 12 : 24),
          if (!isApoloPay) ...[
            _buildInfoField(
                label: I18n.t.modal.labels.network,
                value: _selectedNetwork?.name ?? ''),
            _buildInfoField(
                label: I18n.t.modal.labels.address,
                value: _qrData!.address,
                hasCopy: true),
            const SizedBox(height: 12),
          ],
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!isApoloPay && !_isSandbox) ...[
                _buildWarningItem(I18n.t.modal.warnings.networkMatch),
                _buildWarningItem(I18n.t.modal.warnings.noNFT),
                _buildWarningItem(warningToken),
              ],
              const SizedBox(height: 12),
              _buildRichText(warningTimer,
                  baseStyle:
                      const TextStyle(color: NexoraStyle.black, fontSize: 12)),
            ],
          ),
          const SizedBox(height: 24),
          if (_isSandbox)
            _buildSandboxInfoBanner()
          else if (isApoloPay)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: NexoraStyle.carbon,
                borderRadius: BorderRadius.circular(12),
              ),
              child: _buildRichText(
                I18n.t.modal.actions.scanApp,
                textAlign: TextAlign.center,
                baseStyle: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.normal,
                    fontSize: 14),
              ),
            ),
          if (_isSandbox) ...[
            const SizedBox(height: 16),
            _buildSimulatePaymentButton(),
          ] else if (_qrData?.paymentUrl != null) ...[
            const SizedBox(height: 16),
            _buildPayFromDeviceButton(),
          ],
        ]),
      ),
    );
  }

  Widget _buildPayFromDeviceButton() {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      width: double.infinity,
      child: ElevatedButton(
        onPressed: _handlePayFromDevice,
        style: ElevatedButton.styleFrom(
          backgroundColor: NexoraStyle.black,
          foregroundColor: Colors.white,
          shape: NexoraStyle.buttonShape,
          padding: const EdgeInsets.symmetric(horizontal: 24),
        ),
        child: Text(I18n.t.modal.actions.payFromDevice),
      ),
    );
  }

  Widget _buildWarningItem(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: CircleAvatar(radius: 2, backgroundColor: NexoraStyle.black),
          ),
          const SizedBox(width: 8),
          Expanded(
              child: _buildRichText(text,
                  baseStyle:
                      const TextStyle(color: NexoraStyle.black, fontSize: 12))),
        ],
      ),
    );
  }

  Widget _buildResult() {
    final bool isSuccess = _finalResult is ClientResponse;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (isSuccess)
          const Icon(Icons.check_circle_outline,
              color: NexoraStyle.success, size: 80)
        else
          const Icon(Icons.error_outline, color: NexoraStyle.error, size: 80),
        const SizedBox(height: 24),
        _buildRichText(
          isSuccess ? I18n.t.modal.titles.success : I18n.t.modal.titles.error,
          baseStyle: const TextStyle(
              color: NexoraStyle.black,
              fontSize: 24,
              fontWeight: FontWeight.bold),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        _buildRichText(
          isSuccess
              ? '${I18n.t.modal.success.message} ${I18n.t.modal.success.message2}'
              : (_finalResult?.message ?? I18n.t.errors.generic),
          textAlign: TextAlign.center,
          baseStyle: const TextStyle(color: NexoraStyle.black, fontSize: 15),
        ),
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
                label: I18n.t.modal.labels.product, value: widget.productTitle),
          _buildInfoField(
            label: I18n.t.modal.labels.amount,
            value: amountFormatter(
              _qrData?.amount,
              symbol: _selectedAsset?.symbol,
              locale: widget.locale,
            ),
          ),
        ],
        const SizedBox(height: 32),
        if (!isSuccess)
          SizedBox(
            width: 350,
            child: ElevatedButton(
              onPressed: () => Navigator.pop(context),
              style: ElevatedButton.styleFrom(
                backgroundColor: NexoraStyle.black,
                foregroundColor: Colors.white,
                shape: NexoraStyle.buttonShape,
                padding: const EdgeInsets.symmetric(horizontal: 24),
              ),
              child: Text(I18n.t.modal.actions.close),
            ),
          ),
      ],
    );
  }

  Widget _buildInfoField(
      {required String label, required String value, bool hasCopy = false}) {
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
                  child: Text(
                    value,
                    style: const TextStyle(
                        color: NexoraStyle.carbon, fontSize: 14),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (hasCopy)
                  Material(
                    color: NexoraStyle.carbon,
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () async {
                        if (_isCopied) return;
                        await Clipboard.setData(ClipboardData(text: value));
                        if (mounted) {
                          setState(() => _isCopied = true);
                        }
                        Future.delayed(const Duration(seconds: 2), () {
                          if (mounted) setState(() => _isCopied = false);
                        });
                      },
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 70),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        alignment: Alignment.center,
                        child: Text(
                          _isCopied
                              ? I18n.t.modal.actions.copied
                              : I18n.t.modal.actions.copy,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold),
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

class _DotsLoader extends StatefulWidget {
  @override
  State<_DotsLoader> createState() => _DotsLoaderState();
}

class _DotsLoaderState extends State<_DotsLoader>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1500))
      ..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(5, (index) {
        // Tamaños: 12, 16, 20, 16, 12 como en la imagen
        final baseSizes = [12.0, 16.0, 20.0, 16.0, 12.0];

        return AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            // Creamos un desfase basado en el índice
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
