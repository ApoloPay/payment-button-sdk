class Dictionary {
  const Dictionary({
    required this.trigger,
    required this.modal,
    required this.successes,
    required this.errors,
  });
  final DictionaryTrigger trigger;
  final DictionaryModal modal;
  final DictionarySuccesses successes;
  final DictionaryErrors errors;
}

class DictionaryTrigger {
  const DictionaryTrigger({
    required this.loading,
  });
  final String loading;
}

class DictionaryModal {
  const DictionaryModal({
    required this.titles,
    required this.subTitles,
    required this.actions,
    required this.labels,
    required this.info,
    required this.warnings,
    required this.success,
    required this.sandbox,
    required this.checkout,
  });
  final DictionaryModalTitles titles;
  final DictionaryModalSubTitles subTitles;
  final DictionaryModalActions actions;
  final DictionaryModalLabels labels;
  final DictionaryModalInfo info;
  final DictionaryModalWarnings warnings;
  final DictionaryModalSuccess success;
  final DictionaryModalSandbox sandbox;
  final DictionaryModalCheckout checkout;
}

class DictionaryModalTitles {
  const DictionaryModalTitles({
    required this.selectAsset,
    required this.selectNetwork,
    required this.scanQr,
    required this.success,
    required this.error,
    required this.idle,
    required this.processing,
  });
  final String selectAsset;
  final String selectNetwork;
  final String scanQr;
  final String success;
  final String error;
  final String idle;
  final String processing;
}

class DictionaryModalSubTitles {
  const DictionaryModalSubTitles({
    required this.selectAsset,
    required this.selectNetwork,
    required this.idle,
  });
  final String selectAsset;
  final String selectNetwork;
  final String idle;
}

class DictionaryModalActions {
  const DictionaryModalActions({
    required this.back,
    required this.close,
    required this.support,
    required this.scanApp,
    required this.copy,
    required this.copied,
    required this.payFromDevice,
    required this.understood,
    required this.retry,
  });
  final String back;
  final String close;
  final String support;
  final String scanApp;
  final String copy;
  final String copied;
  final String payFromDevice;
  final String understood;
  final String retry;
}

class DictionaryModalLabels {
  const DictionaryModalLabels({
    required this.network,
    required this.address,
    required this.amount,
    required this.product,
    required this.minutes,
    required this.seconds,
    required this.amountSent,
    required this.paid,
    required this.remainingToPay,
  });
  final String network;
  final String address;
  final String amount;
  final String product;
  final String minutes;
  final String seconds;
  final String amountSent;
  final String paid;
  final String remainingToPay;
}

class DictionaryModalInfo {
  const DictionaryModalInfo({
    required this.noReloadPageTitle,
    required this.noReloadPageSubTitle,
    required this.selectNetworkLater,
    required this.disclaimerTitle,
    required this.disclaimerSubtitle,
    required this.disclaimerBody,
    required this.disclaimerConfirmation,
  });
  final String noReloadPageTitle;
  final String noReloadPageSubTitle;
  final String selectNetworkLater;
  final String disclaimerTitle;
  final String disclaimerSubtitle;
  final String disclaimerBody;
  final String disclaimerConfirmation;
}

class DictionaryModalWarnings {
  const DictionaryModalWarnings({
    required this.networkMatch,
    required this.noNFT,
    required this.onlyToken,
    required this.timer,
  });
  final String networkMatch;
  final String noNFT;
  final String onlyToken;
  final String timer;
}

class DictionaryModalSuccess {
  const DictionaryModalSuccess({
    required this.message,
    required this.message2,
    required this.details,
    required this.support,
  });
  final String message;
  final String message2;
  final String details;
  final String support;
}

class DictionaryModalSandbox {
  const DictionaryModalSandbox({
    required this.badge,
    required this.title,
    required this.actions,
    required this.partialMessage,
    required this.qrInfo,
    required this.qrPlaceholder,
    required this.simulateButton,
  });
  final String badge;
  final String title;
  final DictionaryModalSandboxActions actions;
  final String partialMessage;
  final String qrInfo;
  final String qrPlaceholder;
  final String simulateButton;
}

/// The common QR checkout (nexora_smartpay_sdk docs/CHECKOUT_FLOW.md): the
/// QR screen with its payment-method bar, the notices and leaving.
class DictionaryModalCheckout {
  const DictionaryModalCheckout({
    required this.networkConfirmTitle,
    required this.networkConfirmBody,
    required this.preparing,
    required this.expiresIn,
    required this.qrAnyWallet,
    required this.qrBinance,
    required this.binanceHint,
    required this.qrCaption,
    required this.assetLabel,
    required this.selectAssetSheet,
    required this.selectNetworkSheet,
    required this.networkHint,
    required this.sendExactly,
    required this.partialNotice,
    required this.onlyNetworkWarning,
    required this.checkingExpiry,
    required this.expiredPartial,
    required this.leaveTitle,
    required this.leaveBody,
    required this.leavePartialBody,
    required this.leaveConfirm,
    required this.leaveStay,
    required this.changeMethodError,
    required this.paidLabel,
    required this.remainingLabel,
    required this.expiredTitle,
  });
  final String networkConfirmTitle;
  final String networkConfirmBody;
  final String preparing;
  final String expiresIn;
  final String qrAnyWallet;
  final String qrBinance;
  final String binanceHint;
  final String qrCaption;
  final String assetLabel;
  final String selectAssetSheet;
  final String selectNetworkSheet;
  final String networkHint;
  final String sendExactly;
  final String partialNotice;
  final String onlyNetworkWarning;
  final String checkingExpiry;
  final String expiredPartial;
  final String leaveTitle;
  final String leaveBody;
  final String leavePartialBody;
  final String leaveConfirm;
  final String leaveStay;
  final String changeMethodError;
  final String paidLabel;
  final String remainingLabel;
  final String expiredTitle;
}

class DictionaryModalSandboxActions {
  const DictionaryModalSandboxActions({
    required this.success,
    required this.partial,
    required this.error,
    required this.expired,
  });
  final String success;
  final String partial;
  final String error;
  final String expired;
}

class DictionarySuccesses {
  const DictionarySuccesses({
    required this.success,
  });
  final String success;
}

class DictionaryErrors {
  const DictionaryErrors({
    required this.generic,
    required this.publicKeyMissing,
    required this.config,
    required this.timeout,
    required this.paymentFailed,
    required this.connectError,
    required this.socketConnectionError,
    required this.dataLoadError,
    required this.qrFetchError,
    required this.paymentProcessNotAvailable,
    required this.getAssetsError,
    required this.unknownError,
    required this.sandboxSimulatedError,
  });
  final String generic;
  final String publicKeyMissing;
  final String config;
  final String timeout;
  final String paymentFailed;
  final String connectError;
  final String socketConnectionError;
  final String dataLoadError;
  final String qrFetchError;
  final String paymentProcessNotAvailable;
  final String getAssetsError;
  final String unknownError;
  final String sandboxSimulatedError;
}
