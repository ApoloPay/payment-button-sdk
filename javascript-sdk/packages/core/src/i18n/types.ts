export interface Dictionary {
  trigger: {
    loading: string;
  };
  modal: {
    titles: {
      selectAsset: string;
      selectNetwork: string;
      scanQr: string;
      success: string;
      error: string;
      idle: string;
      processing: string;
    };
    subtitles: {
      selectAsset: string;
      selectNetwork: string;
      idle: string;
    };
    actions: {
      back: string;
      close: string;
      support: string;
      scanApp: string;
      copy: string;
      copied: string;
      payFromDevice: string;
      understood: string;
      retry: string;
    };
    labels: {
      network: string;
      address: string;
      amount: string;
      product: string;
      minutes: string;
      seconds: string;
      amountSent: string;
      paid: string;
      remainingToPay: string;
    };
    info: {
      noReloadPageTitle: string;
      noReloadPageSubTitle: string;
      selectNetworkLater: string;
      disclaimerTitle: string;
      disclaimerSubtitle: string;
      disclaimerBody: string;
      disclaimerConfirmation: string;
    };
    warnings: {
      networkMatch: string;
      noNFT: string;
      onlyToken: string;
      timer: string;
    };
    success: {
      message: string;
      message2: string;
      details: string;
      support: string;
    };
    sandbox: {
      badge: string;
      title: string;
      actions: {
        success: string;
        partial: string;
        error: string;
        expired: string;
      };
      partialMessage: string;
      qrInfo: string;
      qrPlaceholder: string;
      simulateButton: string;
    };
    /** The common QR checkout (docs/CHECKOUT_FLOW.md): QR screen, notices, leaving. */
    checkout: {
      networkConfirmTitle: string;
      networkConfirmBody: string;
      preparing: string;
      expiresIn: string;
      qrAnyWallet: string;
      qrBinance: string;
      binanceHint: string;
      qrCaption: string;
      assetLabel: string;
      selectAssetSheet: string;
      selectNetworkSheet: string;
      networkHint: string;
      sendExactly: string;
      partialNotice: string;
      onlyNetworkWarning: string;
      checkingExpiry: string;
      expiredPartial: string;
      leaveTitle: string;
      leaveBody: string;
      leavePartialBody: string;
      leaveConfirm: string;
      leaveStay: string;
      changeMethodError: string;
      paidLabel: string;
      remainingLabel: string;
      expiredTitle: string;
    };
  };
  successes: {
    success: string;
  };
  errors: {
    generic: string;
    publicKeyMissing: string;
    config: string;
    timeout: string;
    paymentFailed: string;
    connectError: string;
    socketConnectionError: string;
    dataLoadError: string;
    qrFetchError: string;
    paymentProcessNotAvailable: string;
    getAssetsError: string;
    unknownError: string;
    sandboxSimulatedError: string;
  };
}