import { LitElement, html, css } from 'lit';
import { property, state } from 'lit/decorators.js';
import { I18n } from '@nexora-smartpay/core';

/**
 * "Expira en mm:ss" (docs/CHECKOUT_FLOW.md, section 3), in the alert color
 * for the last 2 minutes. Emits `expired` once when it reaches zero.
 */
export class PaymentTimer extends LitElement {
  @property({ type: Number }) expiresAt: number = 0;

  @state() private remainingMs: number | null = null;
  private _interval: number | null = null;

  override connectedCallback() {
    super.connectedCallback();
    this.startTimer();
  }

  override disconnectedCallback() {
    this.stopTimer();
    super.disconnectedCallback();
  }

  override updated(changedProperties: Map<string | number | symbol, unknown>) {
    if (changedProperties.has('expiresAt')) {
      this.startTimer();
    }
  }

  private startTimer() {
    this.stopTimer();
    this.remainingMs = null;

    if (!this.expiresAt || isNaN(this.expiresAt)) return;

    const tick = () => {
      const distance = this.expiresAt - Date.now();

      if (distance <= 0) {
        this.stopTimer();
        this.remainingMs = 0;
        this.dispatchEvent(new CustomEvent('expired'));
        return;
      }

      this.remainingMs = distance;
    };

    tick();
    this._interval = window.setInterval(tick, 1000);
  }

  private stopTimer() {
    if (this._interval) {
      clearInterval(this._interval);
      this._interval = null;
    }
  }

  static override styles = css`
    :host {
      display: inline-block;
      margin-bottom: 1rem;
    }

    .chip {
      display: inline-block;
      padding: 0.35rem 0.9rem;
      border-radius: 999px;
      background: #f4f5f6;
      color: var(--smartpay-accent, #08090b);
      font-weight: 700;
      font-size: 0.9rem;
      font-variant-numeric: tabular-nums;
    }

    .chip.urgent {
      background: rgba(180, 35, 50, 0.1);
      color: #b42332;
    }
  `;

  override render() {
    const left = this.remainingMs;
    const time = left === null
      ? '--:--'
      : `${Math.floor(left / 60000).toString().padStart(2, '0')}:${Math.floor((left % 60000) / 1000).toString().padStart(2, '0')}`;
    const urgent = left !== null && left < 2 * 60 * 1000;
    return html`<span class="chip ${urgent ? 'urgent' : ''}" role="timer">${I18n.interpolate(I18n.t.modal.checkout.expiresIn, { time })}</span>`;
  }
}

if (!customElements.get('smartpay-payment-timer')) {
  customElements.define('smartpay-payment-timer', PaymentTimer);
}

declare global {
  interface HTMLElementTagNameMap {
    'smartpay-payment-timer': PaymentTimer;
  }
}
