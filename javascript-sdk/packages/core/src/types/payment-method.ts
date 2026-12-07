import type { Asset } from './asset';
import type { Network } from './network';
import type { PartialPaymentResponseData, QrResponseData } from './payment-client-types';

/**
 * The payment method the modal opens with and how it changes
 * (docs/CHECKOUT_FLOW.md, section 2). Same rules as the Dart SDK
 * (`payment_method.dart`) and Nexora POS.
 */
export const PaymentMethods = {
  preferredAsset: 'USDT',
  preferredNetwork: 'ethereum',

  /** USDT if the catalog has it, otherwise the first asset with networks. */
  defaultAsset(assets: Asset[]): Asset | undefined {
    const payable = assets.filter((asset) => asset.networks.length > 0);
    return (
      payable.find((asset) => asset.symbol.toUpperCase() === PaymentMethods.preferredAsset) ??
      payable[0]
    );
  },

  /** Ethereum if `asset` has it, otherwise its first network. */
  networkFor(asset: Asset): Network | undefined {
    return (
      asset.networks.find(
        (network) => network.network.toLowerCase() === PaymentMethods.preferredNetwork,
      ) ?? asset.networks[0]
    );
  },

  /**
   * EVM chain id by network code. SmartPay's catalog doesn't send them and its
   * contract doesn't change, so the SDK knows the common ones.
   */
  chainIdFor(network: Network): number | undefined {
    return CHAIN_IDS[network.network.toLowerCase()];
  },

  /**
   * What the "Binance" QR encodes: EIP-681 with the chain id on EVM networks
   * (`ethereum:<address>@<chainId>`), the plain address elsewhere. No amount on
   * purpose: the buyer checks it in Binance before sending.
   */
  binanceQrData(address: string, network: Network): string {
    const chainId = PaymentMethods.chainIdFor(network);
    return chainId === undefined ? address : `ethereum:${address}@${chainId}`;
  },
};

const CHAIN_IDS: Record<string, number> = {
  ethereum: 1,
  bsc: 56,
  'binance-smart-chain': 56,
  polygon: 137,
  arbitrum: 42161,
  optimism: 10,
  base: 8453,
  avalanche: 43114,
};

/**
 * Total and paid of the QR being paid, read in one place.
 *
 * Which SmartPay field means what is still open (docs/CHECKOUT_FLOW.md,
 * section 9): this reads the names literally (`amount` = total, `amountPaid` =
 * paid), like the sandbox. If the backend's real examples say otherwise, only
 * `paymentAmountsFrom` changes.
 */
export interface PaymentAmounts {
  total: number;
  paid: number;
}

const toNumber = (value: number | string | null | undefined): number => {
  const parsed = typeof value === 'string' ? parseFloat(value) : value ?? 0;
  return Number.isFinite(parsed) ? parsed : 0;
};

/** From the QR of `process/confirm` and, once one arrives, the latest partial payment. */
export function paymentAmountsFrom(
  qr: Pick<QrResponseData, 'amount' | 'amountPaid'>,
  partial?: Pick<PartialPaymentResponseData, 'amount' | 'amountPaid'> | null,
): PaymentAmounts {
  return {
    total: toNumber(partial?.amount ?? qr.amount),
    paid: toNumber(partial?.amountPaid ?? qr.amountPaid),
  };
}

export const remainingOf = (amounts: PaymentAmounts): number =>
  Math.max(amounts.total - amounts.paid, 0);

/** Paid can only grow: an event with a smaller amount doesn't lower it. */
export const atLeast = (amounts: PaymentAmounts, previous?: PaymentAmounts | null): PaymentAmounts =>
  previous ? { total: amounts.total, paid: Math.max(amounts.paid, previous.paid) } : amounts;
