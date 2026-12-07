import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { SmartPayClient, ApoloPayClient, ClientCode, ModalStep } from '@nexora-smartpay/core';
import { SmartPayButton, ApoloPayButton } from './payment-button.js';
import { InfoModal } from './components/info-modal.js';

// The test DOM has <dialog> without showModal/close.
HTMLDialogElement.prototype.showModal ??= function (this: HTMLDialogElement) { this.open = true; };
HTMLDialogElement.prototype.close ??= function (this: HTMLDialogElement) { this.open = false; };

function jsonResponse(body: unknown) {
  return new Response(JSON.stringify(body), {
    status: 200,
    headers: { 'Content-Type': 'application/json' },
  });
}

const catalog = [
  {
    id: 'usdc', name: 'USD Coin', symbol: 'USDC', image: '',
    networks: [{ id: 'usdc-polygon', name: 'Polygon', network: 'polygon', image: '', isNative: false }],
  },
  {
    id: 'usdt', name: 'Tether USD', symbol: 'USDT', image: '',
    networks: [
      { id: 'usdt-near', name: 'NEAR', network: 'near', image: '', isNative: false },
      { id: 'usdt-eth', name: 'Ethereum', network: 'ethereum', image: '', isNative: false },
    ],
  },
];

const PROCESS_ID = '0b6f2a52-6a3e-4c5e-9d55-1f0f4e7f9a11';

/** A sandbox button with `catalog`, ready to open. */
async function mountButton() {
  vi.stubGlobal('fetch', vi.fn().mockResolvedValue(jsonResponse({ status: 'success', message: 'ok', result: catalog })));
  const el = document.createElement('smartpay-button') as SmartPayButton;
  document.body.appendChild(el);
  el.client = new SmartPayClient({ publicKey: 'pk_test_unit' });
  el.processId = PROCESS_ID;
  await el.updateComplete;
  await (el as any).catalogLoad;
  return el;
}

const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

// Regression tests for a bug where a stale simulated partial-payment result
// (amount/amountPaid) survived into the next QR/process instead of resetting.
describe('SmartPayButton state reset', () => {
  let el: SmartPayButton;

  beforeEach(async () => {
    vi.spyOn(InfoModal, 'show').mockResolvedValue(true);
    el = await mountButton();
  });

  afterEach(() => {
    el.remove();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it('a new deposit reads its amounts fresh (paid 0) instead of keeping stale ones', async () => {
    (el as any).amounts = { total: 103.75, paid: 41.5 };

    await (el as any).handleOpen();

    // The sandbox mock QR always reports amountPaid: 0.
    expect((el as any).amounts).toEqual({ total: 103.75, paid: 0 });
  });

  it('resetState clears the amounts along with the rest of the session', () => {
    (el as any).amounts = { total: 50, paid: 20 };
    (el as any).successResult = { code: 'payment_partial' };
    (el as any).lastPartial = { code: 'payment_partial' };

    (el as any).resetState();

    expect((el as any).amounts).toBeNull();
    expect((el as any).successResult).toBeNull();
    expect((el as any).lastPartial).toBeNull();
  });

  it('clears the previous session state when a new processId is assigned', async () => {
    (el as any).amounts = { total: 103.75, paid: 41.5 };
    (el as any).successResult = { code: 'payment_partial' };

    el.processId = '1c7a3b63-7b4f-4d6f-8e66-2a1f5f8a0b22';
    await el.updateComplete;

    expect((el as any).amounts).toBeNull();
    expect((el as any).successResult).toBeNull();
  });
});

// docs/CHECKOUT_FLOW.md: one notice, then straight to the QR of the default
// method; asset and network change on the QR screen.
describe('SmartPayButton checkout flow', () => {
  let el: SmartPayButton;
  let show: ReturnType<typeof vi.spyOn>;
  const graceMs = SmartPayButton.expiryGraceMs;

  beforeEach(async () => {
    show = vi.spyOn(InfoModal, 'show').mockResolvedValue(true);
    el = await mountButton();
  });

  afterEach(() => {
    SmartPayButton.expiryGraceMs = graceMs;
    el.remove();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it('opens straight to the QR of USDT on Ethereum after one notice naming the network', async () => {
    await (el as any).handleOpen();

    expect(show).toHaveBeenCalledTimes(1);
    expect(show.mock.calls[0][0].content).toContain('<strong>Ethereum</strong>');
    expect((el as any).currentStep).toBe(ModalStep.SHOW_QR);
    expect((el as any).selectedAsset).toBe('usdt');
    expect((el as any).selectedNetwork).toBe('usdt-eth');
    expect((el as any).paymentAddress).toContain('ethereum');
  });

  it('declining the notice closes and reports dismissed', async () => {
    show.mockResolvedValue(false);
    const dismissed = vi.fn();
    el.addEventListener('dismissed', dismissed);

    await (el as any).handleOpen();
    await sleep(350);

    expect((el as any).isOpen).toBe(false);
    expect(dismissed).toHaveBeenCalledTimes(1);
  });

  it('a different network asks first; declined keeps the current QR', async () => {
    await (el as any).handleOpen();
    const address = (el as any).paymentAddress;
    show.mockResolvedValue(false);

    await (el as any).handleMethodChange(new CustomEvent('methodChange', { detail: { assetId: 'usdt', networkId: 'usdt-near' } }));

    expect(show).toHaveBeenCalledTimes(2);
    expect(show.mock.calls[1][0].content).toContain('<strong>NEAR</strong>');
    expect((el as any).selectedNetwork).toBe('usdt-eth');
    expect((el as any).paymentAddress).toBe(address);
  });

  it('a confirmed network change requests the new address', async () => {
    await (el as any).handleOpen();

    await (el as any).handleMethodChange(new CustomEvent('methodChange', { detail: { assetId: 'usdt', networkId: 'usdt-near' } }));

    expect((el as any).selectedNetwork).toBe('usdt-near');
    expect((el as any).paymentAddress).toContain('near');
    expect((el as any).changingMethod).toBe(false);
  });

  it('sandbox partial payments add 40% per tap, capped at 80%', async () => {
    await (el as any).handleOpen();
    const simulate = () => (el as any).handleSandboxSimulate(new CustomEvent('sandboxSimulate', { detail: 'partial' }));

    simulate();
    expect((el as any).amounts.paid).toBeCloseTo(103.75 * 0.4);
    simulate();
    simulate();
    expect((el as any).amounts.paid).toBeCloseTo(103.75 * 0.8);
    expect((el as any).status).toBe('idle');
  });

  it('the countdown hides the QR for the grace, then expires with what was received', async () => {
    SmartPayButton.expiryGraceMs = 20;
    await (el as any).handleOpen();
    (el as any).handleSandboxSimulate(new CustomEvent('sandboxSimulate', { detail: 'partial' }));

    (el as any).handleExpired();
    expect((el as any).checkingExpiry).toBe(true);
    expect((el as any).status).toBe('idle');

    await sleep(40);
    expect((el as any).currentStep).toBe(ModalStep.RESULT);
    expect((el as any).error.code).toBe(ClientCode.payment_timeout);
    expect((el as any).error.message).toContain('Recibimos');
  });

  it('a payment that ends while checking the expiry wins over the timeout', async () => {
    SmartPayButton.expiryGraceMs = 20;
    await (el as any).handleOpen();

    (el as any).handleExpired();
    (el as any).handleSandboxSimulate(new CustomEvent('sandboxSimulate', { detail: 'success' }));
    await sleep(40);

    expect((el as any).status).toBe('success');
    expect((el as any).error).toBeNull();
  });

  it('closing after a partial payment reports it', async () => {
    await (el as any).handleOpen();
    (el as any).handleSandboxSimulate(new CustomEvent('sandboxSimulate', { detail: 'partial' }));
    const partial = vi.fn();
    el.addEventListener('partialPayment', partial);

    (el as any).handleCloseRequest();
    await sleep(350);

    expect(partial).toHaveBeenCalledTimes(1);
    expect(partial.mock.calls[0][0].detail.code).toBe(ClientCode.payment_partial);
  });
});

// Regression tests mirroring dart_sdk's smartpay_button_test.dart — the two
// SDKs must agree on which public keys are accepted, or one platform's
// "sandbox mode works" silently breaks on the other.
describe('SmartPayButton config validation', () => {
  let el: SmartPayButton;

  beforeEach(() => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue(jsonResponse({ status: 'success', message: 'ok', result: [] })));
    el = document.createElement('smartpay-button') as SmartPayButton;
    document.body.appendChild(el);
  });

  afterEach(() => {
    el.remove();
    vi.unstubAllGlobals();
  });

  it('accepts a sandbox key regardless of its length', async () => {
    el.client = new SmartPayClient({ publicKey: 'pk_test_c6649e69315edc3389a3cc439e7b0649' });
    await el.updateComplete;

    expect((el as any).hasConfigError).toBe(false);
  });

  it('accepts a valid 35-char live key', async () => {
    el.client = new SmartPayClient({ publicKey: `pk_${'a'.repeat(32)}` });
    await el.updateComplete;

    expect((el as any).hasConfigError).toBe(false);
  });

  it('rejects a live key with the wrong length', async () => {
    el.client = new SmartPayClient({ publicKey: 'pk_too_short' });
    await el.updateComplete;

    expect((el as any).hasConfigError).toBe(true);
  });
});

// The pre-rename tag/class/client names must keep working for existing merchants.
describe('deprecated apolopay aliases', () => {
  beforeEach(() => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue(jsonResponse({ status: 'success', message: 'ok', result: [] })));
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it('registers both <smartpay-button> and the legacy <apolopay-button>', () => {
    expect(customElements.get('smartpay-button')).toBe(SmartPayButton);
    expect(customElements.get('apolopay-button')).toBe(ApoloPayButton);
  });

  it('legacy <apolopay-button> behaves like <smartpay-button> and warns once', async () => {
    const warn = vi.spyOn(console, 'warn').mockImplementation(() => {});
    const first = document.createElement('apolopay-button');
    const second = document.createElement('apolopay-button');
    expect(first).toBeInstanceOf(SmartPayButton);

    document.body.append(first, second);
    first.client = new ApoloPayClient({ publicKey: 'pk_test_c6649e69315edc3389a3cc439e7b0649' });
    await first.updateComplete;

    expect((first as any).hasConfigError).toBe(false);
    expect(warn).toHaveBeenCalledTimes(1);

    first.remove();
    second.remove();
  });
});
