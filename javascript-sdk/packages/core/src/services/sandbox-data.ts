import { Asset } from "../types/asset";
import { Network, APOLOPAY_NETWORK_ID, isApoloPayNetwork } from "../types/network";
import { QrResponseData } from "../types/payment-client-types";
import { generateQrCodeDataUri } from "../utils/qr-code";
import { sandboxIcons } from "./sandbox-icons";

// Only used when the real asset catalog can't be fetched (e.g. offline demo).
export const sandboxFallbackAssets: Asset[] = [
  {
    id: 'sandbox-usdt',
    name: 'Tether USD',
    symbol: 'USDT',
    image: sandboxIcons.usdt,
    networks: [
      { id: 'sandbox-near', name: 'NEAR', network: 'near', image: sandboxIcons.near, isNative: false },
      { id: 'sandbox-ethereum', name: 'Ethereum', network: 'ethereum', image: sandboxIcons.ethereum, isNative: false },
    ],
  },
];

export function buildSandboxQrData({
  processId,
  asset,
  network,
}: {
  processId: string;
  asset: Asset;
  network: Network;
}): QrResponseData {
  const now = Date.now();
  const address = isApoloPayNetwork(network)
    ? `sandbox-process-${processId}`
    : `sandbox-${network.network}-0x1a2b3c4d5e6f7a8b9c0d1e2f3a4b5c6d`;

  return {
    id: processId,
    network: network.network,
    asset: asset.symbol,
    amount: 103.75,
    amountPaid: 0,
    address,
    qrCodeUrl: generateQrCodeDataUri(address),
    expiresAtMs: now + 10 * 60 * 1000,
    paymentUrl: undefined,
  };
}
