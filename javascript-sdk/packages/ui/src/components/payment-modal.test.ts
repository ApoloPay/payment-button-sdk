import { describe, it, expect, afterEach } from 'vitest';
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

// docs/CHECKOUT_FLOW.md, phase 1: confirming the network failed. Before, the
// buyer stayed on the network list with no message at all.
describe('smartpay-payment-modal: network confirmation failed', () => {
  let el: PaymentModal;

  afterEach(() => el?.remove());

  const assets = [{
    id: 'usdt', name: 'Tether USD', symbol: 'USDT', image: '',
    networks: [{ id: 'usdt-eth', name: 'Ethereum', network: 'ethereum', image: '', isNative: false }],
  }];

  async function mount(props: Partial<PaymentModal>) {
    el = document.createElement('smartpay-payment-modal') as PaymentModal;
    Object.assign(el, {
      isOpen: true, isLoadingData: false, assets, selectedAsset: 'usdt', currentStep: 1, ...props,
    });
    document.body.appendChild(el);
    await el.updateComplete;
    return el.shadowRoot!;
  }

  it('shows the error above the networks', async () => {
    const root = await mount({
      status: 'error',
      error: { code: 'qr_fetch_error', message: 'No pudimos preparar el pago.' } as never,
    });

    const alert = root.querySelector('.network-error');
    expect(alert?.textContent).toContain('No pudimos preparar el pago.');
    expect(alert?.getAttribute('role')).toBe('alert');
    expect(root.textContent).toContain('Ethereum');
  });

  it('shows nothing when there was no error', async () => {
    const root = await mount({ status: 'idle', error: null });
    expect(root.querySelector('.network-error')).toBeNull();
  });
});
