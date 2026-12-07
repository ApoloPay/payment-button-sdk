import { Dictionary } from './types';

export const en: Dictionary = {
  trigger: {
    loading: 'Loading...',
  },
  modal: {
    titles: {
      selectAsset: 'Select <span class="highlight">stablecoin</span>',
      selectNetwork: 'Select <span class="highlight">network</span>',
      scanQr: 'Deposit <span class="highlight">{symbol}</span>',
      success: 'Thanks for <span class="highlight">your purchase!</span>',
      error: 'Payment Error',
      idle: 'Unexpected state',
      processing: 'Processing <span class="highlight">your payment!</span>'
    },
    subtitles: {
      selectAsset: 'Select the stablecoin you want to pay with',
      selectNetwork: 'Select your preferred network',
      idle: 'An Unexpected error occurred'
    },
    actions: {
      back: 'Back',
      close: 'Close',
      support: 'Support',
      scanApp: 'Scan with your phone and continue from <br><span style="color: var(--apolo-accent)">Apolo Pay</span> app',
      copy: 'Copy',
      copied: 'Copied!',
      payFromDevice: 'Pay from this device',
      understood: 'Accept',
      retry: 'Try again',
    },
    labels: {
      network: 'Network',
      address: 'Deposit Address',
      amount: 'Amount',
      product: 'Product or Service',
      minutes: 'min',
      seconds: 'sec',
      amountSent: 'Amount sent',
      paid: 'Paid',
      remainingToPay: 'Remaining balance to pay'
    },
    info: {
      noReloadPageTitle: 'Please do not <span style="color: var(--apolo-accent)">reload the page!</span>',
      noReloadPageSubTitle: 'The screen will update when you confirm your payment',
      selectNetworkLater: 'You will be able to select your preferred network later',
      disclaimerTitle: 'Terms and Conditions',
      disclaimerSubtitle: 'By using Nexora to process your payment in cryptocurrencies, you accept the following operating conditions:',
      disclaimerBody: `
        <strong>1. Role of Nexora:</strong> We are exclusively a technological payment gateway.
        We do not sell the products or services you are acquiring. Any claim, warranty, or refund request related to your purchase must be handled <strong>directly with the merchant.</strong><br><br>
        <strong>2. Strict Currency and Network:</strong> This payment only accepts <strong>USDT</strong>. It is your sole responsibility to select the correct network (e.g., Ethereum, Binance Smart Chain, Arbitrum, Near Protocol) and send the funds to the generated address. <strong>If you send funds through the wrong network and or send a different cryptocurrency, your funds will be permanently and irretrievably lost.</strong><br><br>
        <strong>3. Exact Amounts (Beware of Exchanges):</strong> You must send the <strong>exact amount</strong> shown on the screen. If you are sending funds from a centralized Exchange (like Binance, KuCoin, etc.), make sure to add the withdrawal fee to the total. <strong>Partial payments will not complete your order</strong> and you will need to contact the merchant to resolve it.<br><br>
        <strong>4. Time Limit:</strong> You have <strong>a period of time</strong> to make the transfer. If you send the payment after the time has expired, the transaction will not be processed automatically and you will need to contact the merchant's support.<br><br>
        <strong>5. Network Fees (Gas Fees):</strong> You are responsible for paying the network fees (gas) required to send the transaction from your personal wallet to the payment address.
        `,
      disclaimerConfirmation: 'I have read and accept the <a href="$termsURL" target="_blank"><strong>Terms and Conditions</strong></a> of Nexora.<br><br>I understand that sending funds through the wrong network and or sending an incomplete amount will result in the failure of the order or the irreversible loss of my funds.',
    },
    warnings: {
      networkMatch: 'Ensure your <strong>wallet network matches</strong> the destination network.',
      noNFT: 'Do not send NFTs to this wallet.',
      onlyToken: 'Only <strong>{symbol} deposits</strong> are accepted. Sending other tokens may result in loss.',
      timer: 'Complete payment within <strong>{time}</strong>. Otherwise, the QR code will expire.'
    },
    success: {
      message: 'Your payment was successful. You will receive an email',
      message2: 'shortly.',
      details: 'Purchase Details',
      support: 'Any doubt or inquiry you can contact support'
    },
    sandbox: {
      badge: '🧪 Test mode',
      title: 'Simulate payment result',
      actions: {
        success: 'Simulate successful payment',
        partial: 'Simulate partial payment',
        error: 'Simulate payment error',
        expired: 'Simulate QR expiration'
      },
      partialMessage: 'Partial payment detected (test mode). An amount is still pending.',
      qrInfo: 'You are using <strong>test data</strong>. To simulate the payment result, press the <strong>Simulate payment</strong> button below.',
      qrPlaceholder: 'Test QR (sandbox mode) - Display only, does not contain real payment data.',
      simulateButton: 'Simulate payment'
    },
    checkout: {
      networkConfirmTitle: "Confirm the network",
      networkConfirmBody: "You'll pay with <strong>{symbol}</strong> on the <strong>{network}</strong> network. Send from a wallet on that same network: funds sent on another one are lost.",
      preparing: "Preparing the payment code",
      expiresIn: "Expires in {time}",
      qrAnyWallet: "Any wallet",
      qrBinance: "Binance",
      binanceHint: "Scan it from the Binance app and check that the network and amount match before sending.",
      qrCaption: "{amount} on {network}",
      assetLabel: "Coin",
      selectAssetSheet: "Which coin will you pay with?",
      selectNetworkSheet: "Choose the {symbol} network",
      networkHint: "Use the same network you'll send from. Funds sent on another network are lost.",
      sendExactly: "Send exactly",
      partialNotice: "We received a partial payment. Send the rest to the same address.",
      onlyNetworkWarning: "Send only <strong>{symbol}</strong> on the <strong>{network}</strong> network. Any other asset or network is lost.",
      checkingExpiry: "Time's up. We're checking whether your payment arrived…",
      expiredPartial: "We received {paid} of {due}. Contact Nexora support with this payment code to resolve the incomplete payment:",
      leaveTitle: "Leave the payment?",
      leaveBody: "If you already sent the funds, wait for the confirmation before leaving.",
      leavePartialBody: "We already received part of the payment. If you leave, you won't see its status here anymore. Keep the payment code:",
      leaveConfirm: "Leave",
      leaveStay: "Keep paying",
      changeMethodError: "We couldn't change the payment method. You're still paying with the previous one.",
      paidLabel: "Received",
      remainingLabel: "Left to pay",
      expiredTitle: "Time to pay ran out"
    }
  },
  successes: {
    success: 'Success',
  },
  errors: {
    generic: 'An unexpected error occurred.',
    publicKeyMissing: 'Public Key is missing',
    config: 'Config Error',
    timeout: 'The payment time has expired. Please generate a new order.',
    paymentFailed: 'The payment has failed. Please generate a new order.',
    connectError: 'Connection error in real time.',
    socketConnectionError: 'Connection error in socket.',
    dataLoadError: 'Could not load payment options.',
    qrFetchError: "We couldn't prepare the payment. Check your connection and try again, or pick another network.",
    paymentProcessNotAvailable: 'The payment process is not available.',
    getAssetsError: 'Failed to get assets.',
    unknownError: 'An unexpected error occurred.',
    sandboxSimulatedError: 'Simulated error (test mode). This result does not come from a real payment.'
  }
};