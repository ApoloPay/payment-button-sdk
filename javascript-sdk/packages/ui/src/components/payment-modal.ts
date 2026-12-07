import { LitElement, html, css, nothing, svg } from 'lit';
import { property, query, state } from 'lit/decorators.js';
import {
  ClientCode,
  I18n,
  ModalStep,
  PaymentMethods,
  generateQrCodeDataUri,
  remainingOf,
} from '@nexora-smartpay/core';
import type { Locale, Asset, Network, Dictionary, ClientError } from '@nexora-smartpay/core';
import { modalBaseStyles } from '../styles/modal-base';
import { sharedStyles } from '../styles/shared-styles';
import { textFieldBaseStyles } from '../styles/text-field-base';
import { unsafeHTML } from 'lit/directives/unsafe-html.js';
import { classMap } from 'lit/directives/class-map.js';
import { nexoraMark } from '../assets/nexora_mark';
import { qrBaseStyles } from '../styles/qr-base';
import { handleImageError } from '../utils/image_error';
import { spinnerStyles } from '../styles/spinner-styles';
import './payment-timer.js';
import type { ModalStatus } from '../types/status.type';
import { amountFormatter } from '../utils/amount-formatter';

type QrFormat = 'anyWallet' | 'binance';

/** A plain QR glyph for the "Any wallet" option, in the text color. */
const qrIcon = svg`<svg class="format-icon" viewBox="0 0 24 24" aria-hidden="true" fill="currentColor">
  <path d="M3 3h8v8H3V3zm2 2v4h4V5H5zm8-2h8v8h-8V3zm2 2v4h4V5h-4zM3 13h8v8H3v-8zm2 2v4h4v-4H5zm8-2h2v2h-2v-2zm2 2h2v2h-2v-2zm-2 2h2v2h-2v-2zm4 0h2v2h-2v-2zm2-4h2v2h-2v-2zm0 4h2v4h-4v-2h2v-2zm-4 2h2v2h-2v-2z"/>
</svg>`;

/** The Binance logo for the "Binance" option (same shapes as `BinanceMark` in Dart). */
const binanceMark = svg`<svg class="format-icon" viewBox="0 0 1024 1024" aria-hidden="true">
  <circle cx="512" cy="512" r="512" fill="#f3ba2f"/>
  <g fill="#fff">
    <path d="M404.9 468 512 360.9l107.1 107.2 62.3-62.3L512 236.3 342.6 405.7z"/>
    <path transform="rotate(-45.001 298.629 511.998)" d="M254.6 467.9h88.1V556h-88.1z"/>
    <path d="M404.9 556 512 663.1l107.1-107.2 62.4 62.3h-.1L512 787.7 342.6 618.3l-.1-.1z"/>
    <path transform="rotate(-45.001 725.364 512.032)" d="M681.3 468h88.1v88.1h-88.1z"/>
    <path d="M575.2 512 512 448.7l-46.7 46.8-5.4 5.3-11.1 11.1-.1.1.1.1 63.2 63.2 63.2-63.3z"/>
  </g>
</svg>`;

/**
 * The SmartPay payment modal, following the common QR checkout shared with
 * Nexora POS (docs/CHECKOUT_FLOW.md). It only renders: <smartpay-button> owns
 * the flow and passes the state down; the modal emits `closeRequest`,
 * `retryLoad`, `retryDeposit`, `methodChange`, `expired` and `sandboxSimulate`.
 */
export class PaymentModal extends LitElement {
  // --- Props Received from Parent ---
  @property({ type: Boolean }) isOpen = false;
  @property({ type: Boolean }) barrierDismissible: boolean = false;
  @property({ type: String }) override lang: Locale = 'es';
  @property({ type: String }) productTitle = '';
  @property({ type: Number }) currentStep: ModalStep = ModalStep.PREPARING;
  /** On the result step: success or error. */
  @property({ type: String }) status: ModalStatus = 'idle';
  @property({ type: Object }) error: ClientError | null = null;
  @property({ type: Boolean }) isLoadingData = true; // catalog load
  @property({ type: Array }) assets: Asset[] = [];
  @property({ type: String }) selectedAsset: string | null = null;
  @property({ type: String }) selectedNetwork: string | null = null;
  @property({ type: String }) qrCodeUrl: string | null = null;
  @property({ type: String }) paymentAddress: string | null = null;
  /** Total of the QR being paid. */
  @property({ type: Number }) amount = 0;
  /** Paid so far (see paymentAmountsFrom in core). */
  @property({ type: Number }) amountPaid?: number = undefined;
  @property({ type: String }) email = '';
  @property({ type: Number }) qrCodeExpiresAt: number | null = null;
  @property({ type: String }) paymentUrl: string | null = null;
  @property({ type: Boolean }) isSandbox = false;
  /** The first deposit address couldn't be requested: shown with a retry. */
  @property({ type: String }) prepareError: string | null = null;
  /** Changing the asset or network failed: the previous QR stays. */
  @property({ type: String }) methodError: string | null = null;
  @property({ type: Boolean }) changingMethod = false;
  /** The countdown ended and the button waits for a last-second payment. */
  @property({ type: Boolean }) checkingExpiry = false;
  /** The process id, which the buyer gives support. */
  @property({ type: String }) paymentCode = '';

  @state() private copied: string | null = null;
  @state() private sandboxPanelOpen = false;
  @state() private qrFormat: QrFormat = 'anyWallet';
  @state() private picker: 'asset' | 'network' | null = null;
  @state() private leaveOpen = false;

  // --- DOM Element Reference ---
  @query('dialog') private dialogElement!: HTMLDialogElement;

  override disconnectedCallback() {
    super.disconnectedCallback();
    // If the component leaves the DOM with the dialog open, close it natively
    // so the backdrop goes away too.
    const dialog = this.dialogElement;
    if (dialog && dialog.open) {
      dialog.close();
    }
  }

  // --- Lifecycle: Manage Dialog State ---
  override async updated(changedProperties: Map<string | number | symbol, unknown>) {
    super.updated(changedProperties);
    await this.updateComplete;

    if (changedProperties.has('isOpen')) {
      const dialog = this.dialogElement;
      if (!dialog) return;

      if (this.isOpen) {
        this.qrFormat = 'anyWallet';
        this.picker = null;
        this.leaveOpen = false;
        dialog.classList.remove('closing');
        if (!dialog.open) {
          dialog.showModal();
        }
        dialog.addEventListener('click', this.handleBackdropClick);
      } else {
        dialog.removeEventListener('click', this.handleBackdropClick);
        if (!dialog.open) return;

        dialog.classList.add('closing');
        const onAnimationEnd = (e: AnimationEvent) => {
          // Only the dialog's own animation, not a child's (spinner, etc.).
          if (e.target === dialog) {
            this.closeDialogFinal(dialog, onAnimationEnd);
          }
        };
        dialog.addEventListener('animationend', onAnimationEnd);
        // Safety net if the animation never ends.
        setTimeout(() => {
          if (dialog.open) this.closeDialogFinal(dialog, onAnimationEnd);
        }, 200);
      }
    }
  }

  private closeDialogFinal(dialog: HTMLDialogElement, listener: any) {
    dialog.removeEventListener('animationend', listener);
    dialog.classList.remove('closing');
    if (dialog.open) dialog.close();
  }

  // --- Derived state ---

  private get isFinal() {
    return this.status === 'success' || this.status === 'error';
  }

  /** The buyer may be sending funds: leaving asks first (section 6). */
  private get paymentInProgress() {
    return this.currentStep === ModalStep.SHOW_QR && !this.isFinal;
  }

  private get paid() {
    return this.amountPaid ?? 0;
  }

  private get hasPayment() {
    return this.paid > 0;
  }

  private get remaining() {
    return remainingOf({ total: this.amount, paid: this.paid });
  }

  private get canChangeMethod() {
    return (
      this.currentStep === ModalStep.SHOW_QR &&
      !this.isFinal &&
      !this.checkingExpiry &&
      !this.changingMethod &&
      !this.hasPayment
    );
  }

  private get currentAsset(): Asset | undefined {
    return this.assets.find((asset) => asset.id === this.selectedAsset);
  }

  private get currentNetwork(): Network | undefined {
    return this.currentAsset?.networks.find((network) => network.id === this.selectedNetwork);
  }

  private get expiredWithPayment() {
    return this.status === 'error' && this.error?.code === ClientCode.payment_timeout && this.hasPayment;
  }

  private formatAmount(value: number) {
    return amountFormatter(value, { symbol: this.currentAsset?.symbol || '', lang: this.lang });
  }

  /** The amount as a wallet expects it when pasted: plain decimals. */
  private static plainAmount(value: number) {
    return value.toFixed(8).replace(/\.?0+$/, '');
  }

  // --- Events (emitted to <smartpay-button>) ---

  /** X, backdrop or Escape: a payment in progress asks before leaving. */
  private requestClose() {
    if (this.paymentInProgress) {
      this.leaveOpen = true;
      return;
    }
    this.dispatchEvent(new CustomEvent('closeRequest'));
  }

  private confirmLeave() {
    this.leaveOpen = false;
    this.dispatchEvent(new CustomEvent('closeRequest'));
  }

  private handleBackdropClick = (event: MouseEvent) => {
    if (event.target !== this.dialogElement) return;
    if (this.dialogElement.classList.contains('closing')) return;
    if (!this.barrierDismissible) return;

    const rect = this.dialogElement.getBoundingClientRect();
    const clickedOutside =
      event.clientY < rect.top || event.clientY > rect.bottom ||
      event.clientX < rect.left || event.clientX > rect.right;
    if (clickedOutside) this.requestClose();
  };

  /** The native `cancel`/`close` (Escape): never closes on its own. */
  private handleDialogNativeClose(event: Event) {
    event.preventDefault();
    if (!this.isOpen) return;
    if (this.leaveOpen) {
      this.leaveOpen = false;
      return;
    }
    if (this.picker) {
      this.picker = null;
      return;
    }
    this.requestClose();
  }

  private handleTimerExpired() {
    this.dispatchEvent(new CustomEvent('expired'));
  }

  private requestRetryLoad() {
    this.dispatchEvent(new CustomEvent('retryLoad'));
  }

  private requestRetryDeposit() {
    this.dispatchEvent(new CustomEvent('retryDeposit'));
  }

  private openPicker(kind: 'asset' | 'network', event: Event) {
    event.stopPropagation();
    if (!this.canChangeMethod) return;
    this.picker = kind;
  }

  private pickAsset(asset: Asset) {
    this.picker = null;
    const network = PaymentMethods.networkFor(asset);
    if (!network) return;
    this.dispatchEvent(
      new CustomEvent('methodChange', { detail: { assetId: asset.id, networkId: network.id } }),
    );
  }

  private pickNetwork(network: Network) {
    this.picker = null;
    if (!this.selectedAsset) return;
    this.dispatchEvent(
      new CustomEvent('methodChange', { detail: { assetId: this.selectedAsset, networkId: network.id } }),
    );
  }

  private async copy(key: string, value: string, event: Event) {
    event.stopPropagation();
    try {
      await navigator.clipboard.writeText(value);
    } catch {
      return; // clipboard not allowed (e.g. insecure context): nothing to show
    }
    this.copied = key;
    setTimeout(() => {
      if (this.copied === key) this.copied = null;
    }, 2000);
  }

  private toggleSandboxPanel(event: Event) {
    event.stopPropagation();
    this.sandboxPanelOpen = !this.sandboxPanelOpen;
  }

  private simulate(outcome: 'success' | 'partial' | 'error' | 'expired', event: Event) {
    event.stopPropagation();
    this.sandboxPanelOpen = false;
    this.dispatchEvent(new CustomEvent('sandboxSimulate', { detail: outcome }));
  }

  private handlePayFromDevice() {
    if (this.paymentUrl) window.open(this.paymentUrl, '_blank');
  }

  // --- Styles ---
  static override styles = [
    sharedStyles,
    modalBaseStyles,
    textFieldBaseStyles,
    qrBaseStyles,
    spinnerStyles,
    css`
      /* The X stays reachable while the dialog scrolls, above the body
         (which comes later in the DOM and would otherwise take its clicks).
         The header itself lets clicks through to the content under it. */
      .modal-header {
        position: sticky;
        top: 0;
        z-index: 10;
        height: 0;
        pointer-events: none;
      }

      .close-button {
        position: absolute;
        top: 1rem;
        right: 1rem;
        pointer-events: auto;
        width: 2.25rem;
        height: 2.25rem;
        display: flex;
        align-items: center;
        justify-content: center;
        background: var(--smartpay-bg, white);
        border: none;
        border-radius: 50%;
        box-shadow: 0 1px 4px rgba(0, 0, 0, 0.12);
        cursor: pointer;
        color: var(--smartpay-text-muted);
        transition: color 0.2s;
        padding: 0;
        font-size: 1.5rem;
        line-height: 1;
      }
      .close-button:hover { color: var(--smartpay-text); }

      .modal-body {
        position: relative;
        padding: 3.25rem 2rem 2.5rem;
        text-align: center;
      }

      h2 {
        font-size: 1.25rem;
        font-weight: 700;
        margin: 0 0 0.5rem;
      }
      .highlight { color: var(--smartpay-accent); }

      p.subtitle {
        font-size: 0.9rem;
        color: var(--smartpay-text-muted);
        margin: 0 0 1rem;
        line-height: 1.4;
      }

      .preparing {
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 1rem;
        padding: 3rem 0;
        color: var(--smartpay-text-muted);
        font-size: 0.9rem;
      }
      .preparing .spinner { position: static; }

      /* --- QR SCREEN --- */
      .format-switch {
        display: flex;
        gap: 4px;
        padding: 4px;
        border: 1px solid var(--smartpay-border);
        border-radius: 14px;
        margin-bottom: 0.75rem;
      }
      .format-switch button {
        flex: 1;
        border: none;
        background: white;
        color: var(--smartpay-text);
        padding: 0.6rem;
        border-radius: 10px;
        font-weight: 600;
        font-size: 0.8rem;
        cursor: pointer;
      }
      .format-switch button {
        display: flex;
        align-items: center;
        justify-content: center;
        gap: 6px;
      }
      .format-icon { width: 18px; height: 18px; flex-shrink: 0; }
      .format-switch button[aria-pressed='true'] {
        background: var(--smartpay-text);
        color: white;
      }

      .qr-caption {
        font-weight: 700;
        font-size: 1rem;
        margin: 0.75rem 0 0;
      }
      .hint {
        font-size: 0.8rem;
        color: var(--smartpay-text-muted);
        margin: 0.5rem 0 0;
      }

      .method-bar {
        display: flex;
        gap: 0.75rem;
        margin: 1.5rem 0 1rem;
      }
      .method-selector {
        flex: 1;
        display: flex;
        align-items: center;
        justify-content: space-between;
        text-align: left;
        background: white;
        border: 1px solid var(--smartpay-border);
        border-radius: 12px;
        padding: 0.6rem 0.75rem;
        cursor: pointer;
        font: inherit;
      }
      .method-selector:disabled { cursor: default; }
      .method-selector { gap: 0.5rem; }
      .method-text { flex: 1; min-width: 0; }
      .method-icon {
        width: 24px;
        height: 24px;
        border-radius: 50%;
        object-fit: contain;
        flex-shrink: 0;
      }
      .method-selector .label { display: block; font-size: 0.75rem; color: var(--smartpay-text-muted); }
      .method-selector .value { display: block; font-weight: 600; font-size: 0.9rem; color: var(--smartpay-text); }
      .method-selector .chevron { color: var(--smartpay-text-muted); }

      .method-progress {
        height: 3px;
        background: var(--smartpay-border);
        overflow: hidden;
        border-radius: 2px;
        margin-bottom: 1rem;
      }
      .method-progress::after {
        content: '';
        display: block;
        height: 100%;
        width: 40%;
        background: var(--smartpay-text);
        animation: progress 1s ease-in-out infinite;
      }
      @keyframes progress { from { transform: translateX(-100%); } to { transform: translateX(250%); } }

      .method-error {
        color: #b42332;
        font-size: 0.85rem;
        margin: 0 0 1rem;
      }

      .partial-card {
        background-color: #f4f5f6;
        border: 1px solid var(--smartpay-border);
        border-radius: 12px;
        padding: 1rem;
        margin-bottom: 1.5rem;
        text-align: left;
      }
      .partial-card p { margin: 0 0 0.75rem; font-size: 0.85rem; }
      .progress-track {
        height: 6px;
        background: var(--smartpay-border);
        border-radius: 3px;
        overflow: hidden;
        margin-bottom: 0.75rem;
      }
      .progress-fill { height: 100%; background: var(--smartpay-text); }
      .balance-row {
        display: flex;
        justify-content: space-between;
        font-size: 0.85rem;
        margin-bottom: 0.25rem;
      }
      .balance-label { color: var(--smartpay-text-muted); }
      .balance-value { font-weight: 700; color: var(--smartpay-text); }

      .network-warning {
        display: flex;
        gap: 0.5rem;
        align-items: flex-start;
        text-align: left;
        background: rgba(180, 35, 50, 0.08);
        border-radius: 12px;
        padding: 0.75rem;
        font-size: 0.85rem;
        margin-bottom: 0.75rem;
      }
      .network-warning .icon { color: #b42332; }

      .checking {
        background: #f4f5f6;
        border-radius: 12px;
        padding: 2rem 1rem;
        margin-bottom: 1rem;
      }
      .dots-loader {
        display: flex;
        justify-content: center;
        align-items: center;
        gap: 8px;
        height: 40px;
        margin-bottom: 1rem;
      }
      .dot {
        width: 12px;
        height: 12px;
        background-color: var(--smartpay-accent);
        border-radius: 50%;
        animation: dot-pulse 1.5s infinite ease-in-out;
      }
      .dot:nth-child(2) { animation-delay: 0.2s; width: 16px; height: 16px; }
      .dot:nth-child(3) { animation-delay: 0.4s; width: 20px; height: 20px; }
      .dot:nth-child(4) { animation-delay: 0.6s; width: 16px; height: 16px; }
      .dot:nth-child(5) { animation-delay: 0.8s; }
      @keyframes dot-pulse {
        0%, 100% { transform: scale(0.7); opacity: 0.5; }
        50% { transform: scale(1.1); opacity: 1; }
      }

      /* --- Copyable payment code --- */
      .code-box {
        display: flex;
        align-items: center;
        gap: 0.5rem;
        background: #f4f5f6;
        border: 1px solid var(--smartpay-border);
        border-radius: 10px;
        padding: 0.5rem 0.5rem 0.5rem 0.75rem;
        margin: 0.75rem 0;
        text-align: left;
      }
      .code-box code {
        flex: 1;
        font-size: 0.8rem;
        word-break: break-all;
        user-select: all;
      }

      /* --- Overlays inside the dialog: picker and leave confirmation --- */
      /* The dialog itself scrolls: while a layer is open it stops, and the
         layer covers the visible part (see layerStyle). */
      dialog.has-layer { overflow: hidden; }
      .layer {
        position: absolute;
        left: 0;
        right: 0;
        z-index: 30;
        background: rgba(8, 9, 11, 0.45);
        display: flex;
        align-items: flex-end;
        justify-content: center;
        border-radius: inherit;
      }
      .layer.center { align-items: center; padding: 1.5rem; }
      .sheet {
        background: white;
        width: 100%;
        border-radius: 20px 20px 0 0;
        padding: 1.25rem 1rem 1rem;
        text-align: left;
        max-height: 70%;
        overflow: auto;
      }
      .sheet h3 { font-size: 1rem; margin: 0 0 0.25rem; }
      .sheet .hint { margin: 0 0 0.75rem; }
      .sheet button .option-text { flex: 1; text-align: left; }
      .sheet button {
        display: flex;
        align-items: center;
        gap: 0.75rem;
        justify-content: space-between;
        width: 100%;
        border: none;
        background: none;
        padding: 0.8rem 0.5rem;
        font-weight: 600;
        font-size: 0.95rem;
        color: var(--smartpay-text);
        cursor: pointer;
        border-radius: 8px;
      }
      .sheet button:hover { background: #f4f5f6; }
      .leave-card {
        background: white;
        border-radius: 18px;
        padding: 1.5rem;
        max-width: 380px;
        width: 100%;
      }
      .leave-card h3 { font-size: 1.15rem; margin: 0 0 0.75rem; }
      .leave-card p { font-size: 0.9rem; margin: 0; }
      .btn-text-danger {
        width: 100%;
        border: none;
        background: none;
        color: #b42332;
        font-weight: 600;
        padding: 0.8rem;
        cursor: pointer;
        margin-top: 0.25rem;
      }

      /* --- RESULT --- */
      .result-container {
        text-align: center;
        animation: fadeIn 0.5s ease-out;
      }
      @keyframes fadeIn { from { opacity: 0; transform: translateY(10px); } to { opacity: 1; transform: translateY(0); } }
      .success-icon { width: 80px; height: 80px; margin: 0 auto 1.5rem; }
      .checkmark-circle {
        stroke-dasharray: 166;
        stroke-dashoffset: 166;
        stroke-width: 2;
        stroke: #1e7a4c;
        fill: none;
        animation: stroke 0.6s cubic-bezier(0.65, 0, 0.45, 1) forwards;
      }
      .checkmark-check {
        transform-origin: 50% 50%;
        stroke-dasharray: 48;
        stroke-dashoffset: 48;
        stroke: #1e7a4c;
        stroke-width: 4;
        animation: stroke 0.3s cubic-bezier(0.65, 0, 0.45, 1) 0.6s forwards;
      }
      @keyframes stroke { 100% { stroke-dashoffset: 0; } }
      .result-title { font-size: 1.5rem; margin-bottom: 1rem; }
      .result-desc { font-size: 0.95rem; margin-bottom: 1.5rem; line-height: 1.5; }
      .purchase-details { text-align: left; margin-bottom: 1.5rem; }
      .details-title {
        font-size: 1rem;
        font-weight: 700;
        text-decoration: underline;
        text-underline-offset: 4px;
        text-align: center;
        margin-bottom: 1.5rem;
      }
      .error-icon { font-size: 4rem; margin-bottom: 1rem; }

      /* --- SANDBOX (TEST MODE) --- */
      .sandbox-float-badge {
        position: absolute;
        top: 10px;
        left: 50%;
        transform: translateX(-50%);
        z-index: 20;
      }
      .sandbox-badge {
        font-size: 0.75rem;
        font-weight: 700;
        color: #5e430f;
        background: #fdf3e1;
        border: 1px solid #5e430f;
        border-radius: 999px;
        padding: 0.3rem 0.8rem;
        cursor: default;
        box-shadow: 0 2px 4px rgba(0, 0, 0, 0.1);
      }
      .sandbox-cta-wrapper { position: relative; width: 100%; }
      .sandbox-panel {
        position: absolute;
        bottom: calc(100% + 0.4rem);
        left: 50%;
        transform: translateX(-50%);
        z-index: 10;
        background: white;
        border-radius: 12px;
        box-shadow: 0 10px 15px -3px rgba(0, 0, 0, 0.15);
        padding: 0.5rem;
        display: flex;
        flex-direction: column;
        min-width: 220px;
      }
      .sandbox-panel button {
        text-align: left;
        background: none;
        border: none;
        padding: 0.6rem 0.75rem;
        font-size: 0.85rem;
        font-weight: 600;
        color: var(--smartpay-text);
        cursor: pointer;
        border-radius: 8px;
      }
      .sandbox-panel button:hover { background: #f4f5f6; }
      .sandbox-info-banner {
        background-color: #fdf3e1;
        border: 1px solid #5e430f;
        border-radius: 12px;
        padding: 1rem;
        margin-bottom: 1rem;
      }
      .sandbox-info-banner p {
        margin: 0;
        font-size: 0.85rem;
        font-weight: 600;
        color: #5e430f;
        text-align: center;
      }
    `,
  ];

  // --- Render helpers ---

  /** The catalog icon of an asset or network; nothing when it has none or fails. */
  private renderIcon(src?: string) {
    if (!src) return nothing;
    return html`<img class="method-icon" src=${src} alt="" @error=${PaymentModal.hideBrokenIcon} />`;
  }

  private static hideBrokenIcon(event: Event) {
    (event.target as HTMLImageElement).style.display = 'none';
  }

  private renderCopyButton(key: string, value: string, t: Dictionary) {
    return html`
      <button class="btn-secondary" @click=${(e: Event) => this.copy(key, value, e)}>
        ${this.copied === key ? t.modal.actions.copied : t.modal.actions.copy}
      </button>
    `;
  }

  private renderCode(t: Dictionary) {
    return html`
      <div class="code-box">
        <code>${this.paymentCode}</code>
        ${this.renderCopyButton('code', this.paymentCode, t)}
      </div>
    `;
  }

  private renderPreparing(t: Dictionary) {
    if (this.isLoadingData) {
      return html`<div class="preparing"><div class="spinner"></div></div>`;
    }

    // Catalog failed to load (timeout, host down): say so and let the buyer
    // try again, instead of a modal with no way out.
    if (this.assets.length === 0) {
      return html`
        <h2>${unsafeHTML(t.modal.titles.selectAsset)}</h2>
        <p class="subtitle">${this.error?.message || t.errors.dataLoadError}</p>
        <button class="btn-primary" style="width: 100%; margin-top: 1rem;" @click=${this.requestRetryLoad}>
          ${t.modal.actions.retry}
        </button>
      `;
    }

    if (this.prepareError) {
      return html`
        <h2>${t.modal.titles.error}</h2>
        <p class="subtitle" role="alert">${this.prepareError}</p>
        <button class="btn-primary" style="width: 100%; margin-top: 1rem;" @click=${this.requestRetryDeposit}>
          ${t.modal.actions.retry}
        </button>
      `;
    }

    return html`
      <div class="preparing">
        <div class="spinner"></div>
        <span>${t.modal.checkout.preparing}</span>
      </div>
    `;
  }

  private renderSandboxAction(t: Dictionary) {
    return html`
      <div class="sandbox-info-banner">
        <p>${unsafeHTML(t.modal.sandbox.qrInfo)}</p>
      </div>
      <div class="sandbox-cta-wrapper">
        ${this.sandboxPanelOpen ? html`
          <div class="sandbox-panel">
            <span style="font-size: 0.75rem; font-weight: 700; color: var(--smartpay-text); padding: 0.4rem 0.75rem;">
              ${t.modal.sandbox.title}
            </span>
            <button @click=${(e: Event) => this.simulate('success', e)}>${t.modal.sandbox.actions.success}</button>
            <button @click=${(e: Event) => this.simulate('partial', e)}>${t.modal.sandbox.actions.partial}</button>
            <button @click=${(e: Event) => this.simulate('error', e)}>${t.modal.sandbox.actions.error}</button>
            <button @click=${(e: Event) => this.simulate('expired', e)}>${t.modal.sandbox.actions.expired}</button>
          </div>
        ` : ''}
        <button class="btn-primary sandbox-simulate" style="width: 100%; margin-top: 0.5rem;" @click=${this.toggleSandboxPanel}>
          ${t.modal.sandbox.simulateButton}
        </button>
      </div>
    `;
  }

  private renderQrStep(t: Dictionary) {
    const checkout = t.modal.checkout;
    const asset = this.currentAsset;
    const network = this.currentNetwork;
    const symbol = asset?.symbol || '';
    const networkName = network?.name || '';

    const header = html`
      <h2>${unsafeHTML(I18n.interpolate(t.modal.titles.scanQr, { symbol }))}</h2>
      ${this.productTitle ? html`<p class="subtitle">${this.productTitle}</p>` : ''}
      <smartpay-payment-timer .expiresAt=${this.qrCodeExpiresAt} @expired=${this.handleTimerExpired}></smartpay-payment-timer>
    `;

    const noReload = html`
      <div class="btn-dark">
        <h4 style="margin-top: 0; margin-bottom: .1rem;">${unsafeHTML(t.modal.info.noReloadPageTitle)}</h4>
        <span style="font-size: .8rem;">${t.modal.info.noReloadPageSubTitle}</span>
      </div>
    `;

    // The countdown ended: the QR hides while a last-second payment confirms.
    if (this.checkingExpiry) {
      return html`
        ${header}
        <div class="checking" role="status">
          <div class="dots-loader">
            <div class="dot"></div><div class="dot"></div><div class="dot"></div><div class="dot"></div><div class="dot"></div>
          </div>
          <span>${checkout.checkingExpiry}</span>
        </div>
        ${noReload}
      `;
    }

    let qrSrc = this.qrCodeUrl;
    if (this.isSandbox) {
      qrSrc = generateQrCodeDataUri(t.modal.sandbox.qrPlaceholder);
    } else if (this.qrFormat === 'binance' && network && this.paymentAddress) {
      qrSrc = generateQrCodeDataUri(PaymentMethods.binanceQrData(this.paymentAddress, network));
    }

    const canChange = this.canChangeMethod;
    const assetChoice = canChange && this.assets.filter((a) => a.networks.length > 0).length > 1;
    const networkChoice = canChange && (asset?.networks.length ?? 0) > 1;
    const progress = this.amount > 0 ? Math.min(this.paid / this.amount, 1) * 100 : 0;

    return html`
      ${header}

      <div class="format-switch" role="group">
        <button aria-pressed=${this.qrFormat === 'anyWallet'} @click=${() => (this.qrFormat = 'anyWallet')}>${qrIcon}${checkout.qrAnyWallet}</button>
        <button aria-pressed=${this.qrFormat === 'binance'} @click=${() => (this.qrFormat = 'binance')}>${binanceMark}${checkout.qrBinance}</button>
      </div>

      <div class="qr-frame">
        <div class="qr-wrapper">
          <img src="${qrSrc}" class="qr-code-img" alt="QR" />
          ${network?.image
            ? html`<img src="${network.image}" class="qr-overlay-icon" alt="" @error=${handleImageError} />`
            : nexoraMark('qr-overlay-icon')}
        </div>
      </div>
      <p class="qr-caption">${I18n.interpolate(checkout.qrCaption, { amount: this.formatAmount(this.remaining), network: networkName })}</p>
      ${this.qrFormat === 'binance' ? html`<p class="hint">${checkout.binanceHint}</p>` : ''}

      <div class="method-bar">
        <button class="method-selector method-asset" ?disabled=${!assetChoice} @click=${(e: Event) => this.openPicker('asset', e)}>
          ${this.renderIcon(asset?.image)}
          <span class="method-text"><span class="label">${checkout.assetLabel}</span><span class="value">${symbol}</span></span>
          ${assetChoice ? html`<span class="chevron">▾</span>` : ''}
        </button>
        <button class="method-selector method-network" ?disabled=${!networkChoice} @click=${(e: Event) => this.openPicker('network', e)}>
          ${this.renderIcon(network?.image)}
          <span class="method-text"><span class="label">${t.modal.labels.network}</span><span class="value">${networkName}</span></span>
          ${networkChoice ? html`<span class="chevron">▾</span>` : ''}
        </button>
      </div>
      ${this.changingMethod ? html`<div class="method-progress" role="progressbar"></div>` : ''}
      ${this.methodError ? html`<p class="method-error" role="alert">${this.methodError}</p>` : ''}

      <div class="text-field">
        <label class="text-field-label">${checkout.sendExactly}</label>
        <input class="text-field-input" readonly value="${this.formatAmount(this.remaining)}" />
        ${this.renderCopyButton('amount', PaymentModal.plainAmount(this.remaining), t)}
      </div>

      ${this.hasPayment ? html`
        <div class="partial-card">
          <p>${checkout.partialNotice}</p>
          <div class="progress-track"><div class="progress-fill" style="width: ${progress}%"></div></div>
          <div class="balance-row">
            <span class="balance-label">${t.modal.checkout.paidLabel}:</span>
            <span class="balance-value">${this.formatAmount(this.paid)}</span>
          </div>
          <div class="balance-row">
            <span class="balance-label">${t.modal.checkout.remainingLabel}:</span>
            <span class="balance-value">${this.formatAmount(this.remaining)}</span>
          </div>
        </div>
      ` : ''}

      <div class="text-field">
        <label class="text-field-label">${t.modal.labels.address}</label>
        <input class="text-field-input" readonly value="${this.paymentAddress ?? ''}" />
        ${this.paymentAddress ? this.renderCopyButton('address', this.paymentAddress, t) : ''}
      </div>

      <div class="network-warning">
        <span class="icon">⚠</span>
        <span>${unsafeHTML(I18n.interpolate(checkout.onlyNetworkWarning, { symbol, network: networkName }))}</span>
      </div>
      <div class="warning-text"><ul><li>${unsafeHTML(t.modal.warnings.noNFT)}</li></ul></div>

      ${noReload}

      ${this.isSandbox
        ? this.renderSandboxAction(t)
        : this.paymentUrl
          ? html`<button class="btn-primary" style="width: 100%; margin-top: 0.5rem;" @click=${this.handlePayFromDevice}>${t.modal.actions.payFromDevice}</button>`
          : ''}
    `;
  }

  private renderResult(t: Dictionary) {
    if (this.status === 'success') {
      return html`
        <div class="result-container">
          <div class="success-icon">
            <svg viewBox="0 0 52 52">
              <circle class="checkmark-circle" cx="26" cy="26" r="25" fill="none"/>
              <path class="checkmark-check" fill="none" d="M14.1 27.2l7.1 7.2 16.7-16.8"/>
            </svg>
          </div>
          <h2 class="result-title">${unsafeHTML(t.modal.titles.success)}</h2>
          <p class="result-desc">
            ${t.modal.success.message} ${this.email ? html`<span class="highlight">${this.email}</span>` : ''} ${t.modal.success.message2}
          </p>
          <div class="purchase-details">
            <h3 class="details-title">${t.modal.success.details}</h3>
            ${this.productTitle ? html`
              <div class="text-field">
                <label class="text-field-label">${t.modal.labels.product}</label>
                <input class="text-field-input" readonly value=${this.productTitle} />
              </div>
            ` : ''}
            <div class="text-field">
              <label class="text-field-label">${t.modal.labels.amount}</label>
              <input class="text-field-input" readonly value="${this.formatAmount(this.amount)}" />
            </div>
          </div>
        </div>
      `;
    }

    if (this.status === 'error') {
      const expired = this.error?.code === ClientCode.payment_timeout;
      return html`
        <div class="result-container">
          <div class="error-icon">${expired ? '⌛' : '❌'}</div>
          <h2 class="result-title">${expired ? t.modal.checkout.expiredTitle : t.modal.titles.error}</h2>
          <p class="result-desc">${this.error?.message || t.errors.generic}</p>
          ${this.expiredWithPayment ? this.renderCode(t) : ''}
          <button class="btn-primary" style="width: 100%;" @click=${() => this.dispatchEvent(new CustomEvent('closeRequest'))}>${t.modal.actions.close}</button>
        </div>
      `;
    }

    return html`
      <div class="result-container">
        <div class="error-icon">⏳</div>
        <h2 class="result-title">${t.modal.titles.idle}</h2>
        <p class="result-desc">${t.modal.subtitles.idle}</p>
        <button class="btn-primary" style="width: 100%;" @click=${() => this.dispatchEvent(new CustomEvent('closeRequest'))}>${t.modal.actions.close}</button>
      </div>
    `;
  }

  /** Where the visible part of the (scrolled) dialog is. */
  private layerStyle() {
    const dialog = this.dialogElement;
    if (!dialog) return 'top: 0; bottom: 0;';
    return `top: ${dialog.scrollTop}px; height: ${dialog.clientHeight}px;`;
  }

  private renderPicker(t: Dictionary) {
    if (!this.picker) return nothing;
    const checkout = t.modal.checkout;
    const asset = this.currentAsset;

    const isAsset = this.picker === 'asset';
    const title = isAsset
      ? checkout.selectAssetSheet
      : I18n.interpolate(checkout.selectNetworkSheet, { symbol: asset?.symbol || '' });

    return html`
      <div class="layer" style=${this.layerStyle()} @click=${() => (this.picker = null)}>
        <div class="sheet" role="dialog" aria-label=${title} @click=${(e: Event) => e.stopPropagation()}>
          <h3>${title}</h3>
          ${isAsset ? '' : html`<p class="hint">${checkout.networkHint}</p>`}
          ${isAsset
            ? this.assets
                .filter((a) => a.networks.length > 0)
                .map((a) => html`
                  <button @click=${() => this.pickAsset(a)}>
                    ${this.renderIcon(a.image)}<span class="option-text">${a.symbol} · ${a.name}</span>${a.id === this.selectedAsset ? html`<span>✓</span>` : ''}
                  </button>
                `)
            : (asset?.networks ?? []).map((n) => html`
                <button @click=${() => this.pickNetwork(n)}>
                  ${this.renderIcon(n.image)}<span class="option-text">${n.name}</span>${n.id === this.selectedNetwork ? html`<span>✓</span>` : ''}
                </button>
              `)}
        </div>
      </div>
    `;
  }

  private renderLeave(t: Dictionary) {
    if (!this.leaveOpen) return nothing;
    const checkout = t.modal.checkout;
    return html`
      <div class="layer center" style=${this.layerStyle()}>
        <div class="leave-card" role="alertdialog" aria-label=${checkout.leaveTitle}>
          <h3>${checkout.leaveTitle}</h3>
          <p>${this.hasPayment ? checkout.leavePartialBody : checkout.leaveBody}</p>
          ${this.hasPayment ? this.renderCode(t) : ''}
          <button class="btn-primary leave-stay" style="width: 100%; margin-top: 1.25rem;" @click=${() => (this.leaveOpen = false)}>
            ${checkout.leaveStay}
          </button>
          <button class="btn-text-danger leave-confirm" @click=${this.confirmLeave}>${checkout.leaveConfirm}</button>
        </div>
      </div>
    `;
  }

  // --- Render Method ---
  protected override render() {
    const t = I18n.t;

    let content;
    switch (this.currentStep) {
      case ModalStep.SHOW_QR:
        content = this.renderQrStep(t);
        break;
      case ModalStep.RESULT:
        content = this.renderResult(t);
        break;
      default:
        content = this.renderPreparing(t);
    }

    return html`
      <dialog
        class=${classMap({ 'has-layer': !!this.picker || this.leaveOpen })}
        @cancel=${this.handleDialogNativeClose}
        @close=${this.handleDialogNativeClose}
      >
        ${this.isSandbox ? html`
          <div class="sandbox-float-badge">
            <span class="sandbox-badge">${t.modal.sandbox.badge}</span>
          </div>
        ` : ''}
        <div class="modal-header">
          <button class="close-button" aria-label=${t.modal.actions.close} @click=${this.requestClose}>&times;</button>
        </div>
        <div class="modal-body">
          ${content}
        </div>
        ${this.renderPicker(t)}
        ${this.renderLeave(t)}
      </dialog>
    `;
  }
}

if (!customElements.get('smartpay-payment-modal')) {
  customElements.define('smartpay-payment-modal', PaymentModal);
}

declare global {
  interface HTMLElementTagNameMap {
    'smartpay-payment-modal': PaymentModal;
  }
}
