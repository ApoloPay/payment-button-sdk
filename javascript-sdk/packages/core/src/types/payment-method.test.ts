import { describe, expect, it } from 'vitest';
import type { Asset } from './asset';
import type { Network } from './network';
import { PaymentMethods, atLeast, paymentAmountsFrom, remainingOf } from './payment-method';

const network = (code: string): Network =>
  ({ id: `${code}-id`, name: code, network: code, image: '', isNative: false }) as Network;

const asset = (symbol: string, networks: string[]): Asset =>
  ({ id: symbol.toLowerCase(), name: symbol, symbol, image: '', networks: networks.map(network) }) as Asset;

describe('PaymentMethods (docs/CHECKOUT_FLOW.md, section 2)', () => {
  it('opens with USDT on Ethereum', () => {
    const picked = PaymentMethods.defaultAsset([asset('USDC', ['polygon']), asset('USDT', ['near', 'ethereum'])])!;
    expect(picked.symbol).toBe('USDT');
    expect(PaymentMethods.networkFor(picked)!.network).toBe('ethereum');
  });

  it('falls back to the first payable asset and its first network', () => {
    const picked = PaymentMethods.defaultAsset([asset('DAI', []), asset('USDC', ['polygon', 'near'])])!;
    expect(picked.symbol).toBe('USDC');
    expect(PaymentMethods.networkFor(picked)!.network).toBe('polygon');
    expect(PaymentMethods.defaultAsset([asset('DAI', [])])).toBeUndefined();
  });

  it('Binance QR: EIP-681 with the chain id on EVM networks, the address elsewhere', () => {
    expect(PaymentMethods.binanceQrData('0xabc', network('ethereum'))).toBe('ethereum:0xabc@1');
    expect(PaymentMethods.binanceQrData('0xabc', network('bsc'))).toBe('ethereum:0xabc@56');
    expect(PaymentMethods.binanceQrData('acct.near', network('near'))).toBe('acct.near');
  });
});

describe('payment amounts', () => {
  it('remaining is total minus paid, never negative', () => {
    expect(remainingOf(paymentAmountsFrom({ amount: '100', amountPaid: 40 }))).toBe(60);
    expect(remainingOf({ total: 10, paid: 12 })).toBe(0);
  });

  it('a partial payment updates paid, which never goes down', () => {
    const qr = { amount: 100, amountPaid: 0 };
    const first = paymentAmountsFrom(qr, { amount: 100, amountPaid: 40 });
    const stale = paymentAmountsFrom(qr, { amount: 100, amountPaid: 30 });
    expect(atLeast(stale, first).paid).toBe(40);
    expect(paymentAmountsFrom({ amount: 100, amountPaid: null }).paid).toBe(0);
  });
});
