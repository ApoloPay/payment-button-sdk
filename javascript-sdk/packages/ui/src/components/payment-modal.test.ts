import { describe, it, expect, afterEach } from 'vitest';
import { ClientCode, ModalStep } from '@nexora-smartpay/core';
import './payment-modal.js';
import type { PaymentModal } from './payment-modal.js';

// The test DOM has <dialog> without showModal/close.
HTMLDialogElement.prototype.showModal ??= function (this: HTMLDialogElement) { this.open = true; };
HTMLDialogElement.prototype.close ??= function (this: HTMLDialogElement) { this.open = false; };

// When the catalog can't be loaded (timeout, host down), the first step says
// so and offers a retry, instead of an empty list with no way out.
describe('smartpay-payment-modal: catalog that failed to load', () => {
  let el: PaymentModal;

  afterEach(() => el?.remove());

  async function mount(props: Partial<PaymentModal>) {
    el = document.createElement('smartpay-payment-modal') as PaymentModal;
    Object.assign(el, { isOpen: true, ...props });
    document.body.appendChild(el);
    await el.updateComplete;
    return el.shadowRoot!;
  }

  it('shows the error and a retry that asks the button to load again', async () => {
    const root = await mount({ isLoadingData: false, assets: [] });

    expect(root.textContent).toContain('No se pudo cargar los datos de pago.');
    const retry = [...root.querySelectorAll('button')].find((b) => b.textContent?.trim() === 'Reintentar');
    expect(retry).toBeDefined();

    let asked = 0;
    el.addEventListener('retryLoad', () => asked++);
    retry!.click();
    expect(asked).toBe(1);
  });

  it('shows no retry while the catalog is still loading', async () => {
    const root = await mount({ isLoadingData: true, assets: [] });

    const retry = [...root.querySelectorAll('button')].find((b) => b.textContent?.trim() === 'Reintentar');
    expect(retry).toBeUndefined();
  });
});

const assets = [
  {
    id: 'usdt', name: 'Tether USD', symbol: 'USDT', image: '',
    networks: [
      { id: 'usdt-eth', name: 'Ethereum', network: 'ethereum', image: '', isNative: false },
      { id: 'usdt-near', name: 'NEAR', network: 'near', image: '', isNative: false },
    ],
  },
  {
    id: 'usdc', name: 'USD Coin', symbol: 'USDC', image: '',
    networks: [{ id: 'usdc-polygon', name: 'Polygon', network: 'polygon', image: '', isNative: false }],
  },
];

// docs/CHECKOUT_FLOW.md: the first deposit address couldn't be requested.
describe('smartpay-payment-modal: preparing the payment failed', () => {
  let el: PaymentModal;

  afterEach(() => el?.remove());

  async function mount(props: Partial<PaymentModal>) {
    el = document.createElement('smartpay-payment-modal') as PaymentModal;
    Object.assign(el, { isOpen: true, isLoadingData: false, assets, currentStep: ModalStep.PREPARING, ...props });
    document.body.appendChild(el);
    await el.updateComplete;
    return el.shadowRoot!;
  }

  it('shows the error and a retry that asks for the address again', async () => {
    const root = await mount({ prepareError: 'No pudimos preparar el pago.' });

    const alert = root.querySelector('[role="alert"]');
    expect(alert?.textContent).toContain('No pudimos preparar el pago.');

    let asked = 0;
    el.addEventListener('retryDeposit', () => asked++);
    [...root.querySelectorAll('button')].find((b) => b.textContent?.trim() === 'Reintentar')!.click();
    expect(asked).toBe(1);
  });

  it('shows the preparing text while there is no error', async () => {
    const root = await mount({ prepareError: null });
    expect(root.textContent).toContain('Preparando el código de pago');
    expect(root.querySelector('[role="alert"]')).toBeNull();
  });
});

// docs/CHECKOUT_FLOW.md, sections 3 to 6: the QR screen.
describe('smartpay-payment-modal: QR screen', () => {
  let el: PaymentModal;

  afterEach(() => el?.remove());

  async function mount(props: Partial<PaymentModal> = {}) {
    el = document.createElement('smartpay-payment-modal') as PaymentModal;
    Object.assign(el, {
      isOpen: true,
      isLoadingData: false,
      assets,
      selectedAsset: 'usdt',
      selectedNetwork: 'usdt-eth',
      currentStep: ModalStep.SHOW_QR,
      paymentAddress: '0xabc',
      qrCodeUrl: 'data:image/png;base64,',
      qrCodeExpiresAt: Date.now() + 10 * 60 * 1000,
      amount: 100,
      amountPaid: 0,
      paymentCode: 'proc-123',
      ...props,
    });
    document.body.appendChild(el);
    await el.updateComplete;
    return el.shadowRoot!;
  }

  it('picking another network asks the button to change it', async () => {
    const root = await mount();
    const changes: unknown[] = [];
    el.addEventListener('methodChange', (e) => changes.push((e as CustomEvent).detail));

    (root.querySelector('.method-network') as HTMLButtonElement).click();
    await el.updateComplete;
    [...root.querySelectorAll('.sheet button')].find((b) => b.textContent?.includes('NEAR'))!.dispatchEvent(new Event('click'));

    expect(changes).toEqual([{ assetId: 'usdt', networkId: 'usdt-near' }]);
  });

  it('a payment received locks the asset and network', async () => {
    const root = await mount({ amountPaid: 40 });

    expect((root.querySelector('.method-asset') as HTMLButtonElement).disabled).toBe(true);
    expect((root.querySelector('.method-network') as HTMLButtonElement).disabled).toBe(true);
    expect(root.querySelector('.partial-card')).not.toBeNull();
  });

  it('while checking the expiry the QR is hidden', async () => {
    const root = await mount({ checkingExpiry: true });

    expect(root.querySelector('.qr-code-img')).toBeNull();
    expect(root.textContent).toContain('Estamos verificando si llegó tu pago');
  });

  it('closing while paying asks first, and leaving needs a second step', async () => {
    const root = await mount();
    let closes = 0;
    el.addEventListener('closeRequest', () => closes++);

    (root.querySelector('.close-button') as HTMLButtonElement).click();
    await el.updateComplete;
    expect(root.querySelector('.leave-card')).not.toBeNull();
    expect(closes).toBe(0);

    (root.querySelector('.leave-stay') as HTMLButtonElement).click();
    await el.updateComplete;
    expect(root.querySelector('.leave-card')).toBeNull();

    (root.querySelector('.close-button') as HTMLButtonElement).click();
    await el.updateComplete;
    (root.querySelector('.leave-confirm') as HTMLButtonElement).click();
    expect(closes).toBe(1);
  });

  it('leaving with a payment received shows the payment code', async () => {
    const root = await mount({ amountPaid: 40 });

    (root.querySelector('.close-button') as HTMLButtonElement).click();
    await el.updateComplete;

    expect(root.querySelector('.leave-card code')?.textContent).toBe('proc-123');
  });

  it('expired with a payment received shows the payment code on the result', async () => {
    const root = await mount({
      currentStep: ModalStep.RESULT,
      status: 'error',
      amountPaid: 40,
      error: { code: ClientCode.payment_timeout, message: 'Recibimos 40 de 100.' } as never,
    });

    expect(root.querySelector('.code-box code')?.textContent).toBe('proc-123');
    expect(root.querySelector('.result-title')?.textContent).toBe('El tiempo para pagar terminó');
  });

  it('a payment received shows "Recibido" and "Falta por pagar"', async () => {
    const root = await mount({ amountPaid: 40 });

    const labels = [...root.querySelectorAll('.partial-card .balance-label')].map((l) => l.textContent);
    expect(labels).toEqual(['Recibido:', 'Falta por pagar:']);
  });
});
