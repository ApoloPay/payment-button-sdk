import { LitElement, html, css } from 'lit';
import { property, state } from 'lit/decorators.js';
import {
  I18n,
  ModalStep,
  SmartPayClient,
  ClientError,
  PaymentService,
  PaymentMethods,
  type Locale,
  type Asset,
  type Network,
  type PaymentAmounts,
  type QrResponseData,
  ClientResponse,
  ClientCode,
  type PartialPaymentResponseData,
  type PaymentResponseData,
  type SandboxOutcome,
  atLeast,
  paymentAmountsFrom,
} from '@nexora-smartpay/core';
import type { ModalStatus } from './types/status.type.js';

// Import child components
import './components/trigger-button.js';
import './components/payment-modal.js';
import { InfoModal } from './components/info-modal.js';
import { amountFormatter } from './utils/amount-formatter.js';

/**
 * The SmartPay checkout (docs/CHECKOUT_FLOW.md): straight to the QR of the
 * default method after one notice, asset and network changed on the QR
 * screen, leaving asks while paying. Same flow as the Dart SDK's
 * `SmartPayModal`; <smartpay-payment-modal> only renders it.
 */
export class SmartPayButton extends LitElement {
  /**
   * How long the QR stays hidden after the countdown, waiting for a
   * last-second payment, before the payment expires.
   */
  static expiryGraceMs = 30_000;

  // --- Component Properties ---
  @property({ type: Object }) client: SmartPayClient | undefined = undefined;
  @property({ type: String, attribute: 'process-id' }) processId: string | undefined = undefined;
  @property({ type: String, attribute: 'product-title' }) productTitle?: string = undefined;
  @property({ type: String }) override lang: Locale = 'es';
  @property({ type: String }) label?: string = undefined;
  @property({ type: Boolean }) loading: boolean = false;
  @property({ type: Boolean }) disabled: boolean = false;
  @property({
    type: Boolean,
    attribute: 'barrier-dismissible',
    converter: {
      fromAttribute: (value: string | null) => {
        if (value === null) return false;
        return value !== 'false';
      },
      toAttribute: (value: boolean) => value ? '' : null
    }
  }) barrierDismissible: boolean = false;

  // Detectar cambios en propiedades
  override willUpdate(changedProperties: Map<string, any>) {
    if (changedProperties.has('lang')) I18n.setLocale(this.lang);
    if (
      changedProperties.has('client') ||
      changedProperties.has('processId')
    ) {
      this.validateConfig();
      if (this.client && this._service === null) {
        this.initService();
      }
      if (changedProperties.has('processId')) {
        // A new process means the previous QR/simulated result (e.g. a sandbox
        // partial payment) no longer applies — clear it before loading the next one.
        this.resetState();
      }
      if (this.client && this.processId) {
        this.reloadCatalog();
      }
    }
    super.willUpdate(changedProperties);
  }

  // --- Internal State ---
  @state() private isOpen = false; // Controls modal visibility
  @state() private status: ModalStatus = 'idle'; // On the result step: success or error
  @state() private currentStep: ModalStep = ModalStep.PREPARING;
  @state() private selectedAsset: string | null = null; // ID of the chosen asset
  @state() private selectedNetwork: string | null = null; // ID of the chosen network
  @state() private qrCodeUrl: string | null = null; // URL for the QR code image
  @state() private qrCodeExpiresAt: number | null = null; // Expiration time for the QR code
  @state() private paymentAddress: string | null = null; // Wallet address for payment
  @state() private paymentUrl: string | null = null; // Direct link for single-device payment
  @state() private assets: Asset[] = []; // List fetched from API
  @state() private amounts: PaymentAmounts | null = null; // Total and paid of the current QR
  @state() private successResult: ClientResponse | null = null; // Final success, dispatched on close
  @state() private error: ClientError | null = null; // Final error (or catalog failure), dispatched on close
  @state() private isLoadingData = true; // Tracks initial loading of assets/networks
  @state() private prepareError: string | null = null;
  @state() private methodError: string | null = null;
  @state() private changingMethod = false;
  @state() private checkingExpiry = false;
  @state() private hasConfigError = false; // Invalid publicKey or missing client
  @state() private email: string | null = null; // TODO set email from socket response
  @state() private _service: PaymentService | null = null; // Internal business logic manager

  /** The QR of the current deposit, for the amounts of later partial payments. */
  private qrData: QrResponseData | null = null;
  /** The latest partial payment, reported on close if nothing else ended the payment. */
  private lastPartial: ClientResponse<PartialPaymentResponseData> | null = null;
  private catalogLoad: Promise<void> = Promise.resolve();
  private graceTimeoutId?: ReturnType<typeof setTimeout>;
  private closeTimeoutId?: ReturnType<typeof setTimeout>;
  /** Bumped on every open and close: work of a previous opening is ignored. */
  private session = 0;

  // --- Lifecycle Methods ---
  override connectedCallback() {
    super.connectedCallback();
    this.validateConfig();
    if (this.client) {
      this.initService();
      if (this.processId) {
        this.reloadCatalog(); // Fetch assets and networks immediately
      }
    }
  }

  private initService() {
    if (!this.client || this.hasConfigError) return;
    this._service = new PaymentService(this.client);
  }

  get isValidProcessId() {
    if (!this.processId) return false;
    const uuidRegex =
      /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/;
    return uuidRegex.test(this.processId);
  }

  private validateConfig() {
    const key = this.client?.getPublicKey();
    // Sandbox (pk_test...) keys are not required to match the live key length.
    const isKeyValid = !!(
      key &&
      key.startsWith('pk_') &&
      (key.startsWith('pk_test') || key.length === 35)
    );

    if (this.client && !isKeyValid) {
      console.error(
        `PaymentButton Error: Invalid publicKey "${key}". Must start with "pk_" and be 35 characters long.`
      );
    }

    this.hasConfigError = !this.client || !isKeyValid;
  }

  override disconnectedCallback() {
    super.disconnectedCallback();
    this.clearGrace();
    this._service?.disconnectWebSocket();
  }

  // --- Data Loading ---
  private reloadCatalog() {
    this.catalogLoad = this.loadInitialData();
    return this.catalogLoad;
  }

  async loadInitialData() {
    if (!this._service) return;
    this.isLoadingData = true;
    this.error = null;
    if (!this.processId) return;
    try {
      this.assets = await this._service.getAssets();
    } catch (e) {
      console.error('Error loading initial payment options:', e);
      this.assets = [];
      this.error = { code: ClientCode.data_load_error, message: I18n.t.errors.dataLoadError };
    } finally {
      this.isLoadingData = false;
    }
  }

  private resetState() {
    this.clearGrace();
    this.currentStep = ModalStep.PREPARING;
    this.status = 'idle';
    if (this.error?.code !== ClientCode.data_load_error) this.error = null;
    this.successResult = null;
    this.lastPartial = null;
    this.qrData = null;
    this.amounts = null;
    this.prepareError = null;
    this.methodError = null;
    this.changingMethod = false;
    this.checkingExpiry = false;

    this.selectedAsset = null;
    this.selectedNetwork = null;
    this.qrCodeUrl = null;
    this.paymentAddress = null;
    this.paymentUrl = null;
    this.qrCodeExpiresAt = null;
  }

  private isActive(session: number) {
    return this.isOpen && session === this.session;
  }

  private get isFinal() {
    return this.status === 'success' || this.status === 'error';
  }

  private get currentAsset(): Asset | undefined {
    return this.assets.find((asset) => asset.id === this.selectedAsset);
  }

  private get currentNetwork(): Network | undefined {
    return this.currentAsset?.networks.find((network) => network.id === this.selectedNetwork);
  }

  private formatAmount(value: number) {
    return amountFormatter(value, { symbol: this.currentAsset?.symbol || '', lang: this.lang });
  }

  // --- Flow ---

  // Triggered by <smartpay-trigger-button> when clicked
  private async handleOpen() {
    if (this.hasConfigError || !this.client || !this.processId) {
      console.error('PaymentButton Error: client and process-id are required and must be valid');
      return;
    }
    if (this.loading || this.isOpen) return;

    if (this.closeTimeoutId) {
      // Reopened before the previous close dispatched its event: report it now.
      clearTimeout(this.closeTimeoutId);
      this.closeTimeoutId = undefined;
      this.dispatchCloseResult();
    }

    this.resetState();
    this.session++;
    document.body.style.overflow = 'hidden';
    this.isOpen = true;
    await this.start(this.session);
  }

  /** Catalog → default method → notice → first deposit address. */
  private async start(session: number) {
    await this.catalogLoad;
    if (!this.isActive(session) || this.assets.length === 0) return;

    const asset = PaymentMethods.defaultAsset(this.assets);
    const network = asset && PaymentMethods.networkFor(asset);
    if (!asset || !network) return;
    this.selectedAsset = asset.id;
    this.selectedNetwork = network.id;

    // The one blocking notice: the terms and the network about to be used,
    // before requesting the address (the countdown starts then).
    const accepted = await InfoModal.show({
      title: I18n.t.modal.info.disclaimerTitle,
      subtitle: I18n.t.modal.info.disclaimerSubtitle,
      content: `${I18n.t.modal.info.disclaimerBody}<br><br>${this.networkConfirmBody(asset, network)}`,
      lang: this.lang,
    });
    if (!this.isActive(session)) return;
    if (accepted !== true) {
      this.handleCloseRequest(); // reported as dismissed
      return;
    }
    await this.openDeposit(session, false);
  }

  private networkConfirmBody(asset: Asset, network: Network) {
    return I18n.interpolate(I18n.t.modal.checkout.networkConfirmBody, {
      symbol: asset.symbol,
      network: network.name,
    });
  }

  // Triggered by <smartpay-payment-modal> "Retry" when the catalog failed
  private async handleRetryLoad() {
    const session = this.session;
    await this.reloadCatalog();
    await this.start(session);
  }

  // Triggered by <smartpay-payment-modal> "Retry" when the first address failed
  private handleRetryDeposit() {
    this.openDeposit(this.session, false);
  }

  /**
   * Requests the deposit address of the current method. `changing`: from the
   * QR screen, where a failure keeps the previous QR.
   */
  private async openDeposit(
    session: number,
    changing: boolean,
    previous?: { assetId: string | null; networkId: string | null },
  ) {
    if (!this._service || !this.processId || !this.selectedAsset || !this.selectedNetwork) return;

    if (changing) {
      this.changingMethod = true;
      this.methodError = null;
    } else {
      this.currentStep = ModalStep.PREPARING;
      this.prepareError = null;
      this.error = null;
    }

    try {
      const qrData = await this._service.fetchQrCodeDetails(
        { assetId: this.selectedAsset, networkId: this.selectedNetwork },
        {
          processId: this.processId,
          onSuccess: (response: ClientResponse<PaymentResponseData>) => {
            if (!this.isActive(session)) return;
            this.finish(response);
          },
          onPartialPayment: (response: ClientResponse<PartialPaymentResponseData>) => {
            if (!this.isActive(session)) return;
            this.onPartialPayment(response);
          },
          onError: (error: ClientError) => {
            if (!this.isActive(session)) return;
            this.finish(error);
          },
        },
      );
      if (!this.isActive(session) || this.isFinal) return;

      this.qrData = qrData;
      this.amounts = paymentAmountsFrom(qrData);
      this.qrCodeUrl = qrData.qrCodeUrl;
      this.paymentAddress = qrData.address;
      this.paymentUrl = qrData.paymentUrl || null;
      this.qrCodeExpiresAt = qrData.expiresAtMs;
      this.currentStep = ModalStep.SHOW_QR;
      this.changingMethod = false;
      this.checkingExpiry = false;
    } catch (e) {
      console.error('Error fetching QR code details:', e);
      if (!this.isActive(session)) return;
      const error = e as ClientError;

      if (error?.code === ClientCode.paymentProcessNotAvailable) {
        this.finish(error);
        return;
      }

      if (changing) {
        // The previous address is still valid: keep paying it.
        this.selectedAsset = previous?.assetId ?? this.selectedAsset;
        this.selectedNetwork = previous?.networkId ?? this.selectedNetwork;
        this.changingMethod = false;
        this.methodError = I18n.t.modal.checkout.changeMethodError;
      } else {
        this.prepareError = error?.message || I18n.t.errors.qrFetchError;
        this.error = { code: error?.code ?? ClientCode.qr_fetch_error, message: this.prepareError };
      }
    }
  }

  // Triggered by <smartpay-payment-modal> when the buyer picks another asset or network
  private async handleMethodChange(event: CustomEvent<{ assetId: string; networkId: string }>) {
    const session = this.session;
    const { assetId, networkId } = event.detail;
    if (assetId === this.selectedAsset && networkId === this.selectedNetwork) return;

    const asset = this.assets.find((a) => a.id === assetId);
    const network = asset?.networks.find((n) => n.id === networkId);
    if (!asset || !network) return;

    // Only a different network can lose funds: confirm it before the new
    // address (and its countdown) is requested.
    const sameNetwork = network.network.toLowerCase() === this.currentNetwork?.network.toLowerCase();
    if (!sameNetwork) {
      const accepted = await InfoModal.show({
        title: I18n.t.modal.checkout.networkConfirmTitle,
        content: this.networkConfirmBody(asset, network),
        lang: this.lang,
      });
      if (accepted !== true || !this.isActive(session) || this.isFinal) return;
    }

    const previous = { assetId: this.selectedAsset, networkId: this.selectedNetwork };
    this.selectedAsset = asset.id;
    this.selectedNetwork = network.id;
    await this.openDeposit(session, true, previous);
  }

  private onPartialPayment(response: ClientResponse<PartialPaymentResponseData>) {
    if (this.isFinal || !this.qrData) return;
    this.lastPartial = response;
    this.amounts = atLeast(paymentAmountsFrom(this.qrData, response.result), this.amounts);
  }

  /** Success or error (socket, payment not available, simulated or expired): the payment is over. */
  private finish(result: ClientResponse | ClientError) {
    if (this.isFinal) return;
    this.clearGrace();
    this.checkingExpiry = false;
    this.currentStep = ModalStep.RESULT;
    if (result instanceof ClientResponse) {
      this.successResult = result;
      this.status = 'success';
    } else {
      this.error = result;
      this.status = 'error';
    }
    this._service?.disconnectWebSocket();
  }

  // Triggered by the modal's countdown reaching zero
  private handleExpired() {
    if (this.isFinal || this.checkingExpiry || this.currentStep !== ModalStep.SHOW_QR) return;
    this.checkingExpiry = true;
    this.clearGrace();
    this.graceTimeoutId = setTimeout(() => this.expire(), SmartPayButton.expiryGraceMs);
  }

  private expire() {
    const amounts = this.amounts;
    const hasPayment = !!amounts && amounts.paid > 0;
    this.finish({
      code: ClientCode.payment_timeout,
      message: hasPayment
        ? I18n.interpolate(I18n.t.modal.checkout.expiredPartial, {
            paid: this.formatAmount(amounts!.paid),
            due: this.formatAmount(amounts!.total),
          })
        : I18n.t.errors.timeout,
    });
  }

  private clearGrace() {
    if (this.graceTimeoutId) {
      clearTimeout(this.graceTimeoutId);
      this.graceTimeoutId = undefined;
    }
  }

  // Triggered by <smartpay-payment-modal> requesting to close. A payment in
  // progress was already confirmed by the buyer inside the modal.
  private handleCloseRequest() {
    if (!this.isOpen) return;
    this.isOpen = false;
    this.session++;
    document.body.style.overflow = 'auto';
    this.clearGrace();
    this._service?.disconnectWebSocket();

    if (this.closeTimeoutId) clearTimeout(this.closeTimeoutId);
    this.closeTimeoutId = setTimeout(() => {
      this.closeTimeoutId = undefined;
      this.dispatchCloseResult();
      this.resetState();
    }, 300);
  }

  private dispatchCloseResult() {
    if (this.successResult) {
      this.dispatchEvent(new CustomEvent('success', { detail: this.successResult }));
    } else if (this.error) {
      const name = this.error.code === ClientCode.payment_timeout ? 'expired' : 'error';
      this.dispatchEvent(new CustomEvent(name, { detail: this.error }));
    } else if (this.lastPartial) {
      this.dispatchEvent(new CustomEvent('partialPayment', { detail: this.lastPartial }));
    } else {
      this.dispatchEvent(new CustomEvent('dismissed'));
    }
  }

  private handleSandboxSimulate(event: CustomEvent<SandboxOutcome>) {
    const asset = this.currentAsset;
    const network = this.currentNetwork;

    switch (event.detail) {
      case 'success':
        this.finish(new ClientResponse({
          code: ClientCode.payment_success,
          message: I18n.t.successes.success,
          result: {
            id: this.qrData?.id ?? '',
            network: network?.network ?? '',
            asset: asset?.symbol ?? '',
            amount: this.amounts?.total ?? 0,
            status: 'success',
          },
        }));
        break;

      case 'partial': {
        const total = this.amounts?.total ?? 0;
        // 40% more on every tap, never the whole amount.
        const paid = Math.min((this.amounts?.paid ?? 0) + total * 0.4, total * 0.8);
        this.onPartialPayment(new ClientResponse<PartialPaymentResponseData>({
          code: ClientCode.payment_partial,
          message: I18n.t.modal.sandbox.partialMessage,
          result: {
            id: this.qrData?.id ?? '',
            network: network?.network ?? '',
            asset: asset?.symbol ?? '',
            amount: total,
            amountPaid: paid,
            status: 'pending',
          },
        }));
        break;
      }

      case 'error':
        this.finish({ code: ClientCode.payment_failed, message: I18n.t.errors.sandboxSimulatedError });
        break;

      case 'expired':
        this.expire();
        break;
    }
  }

  // --- Styles ---
  static override styles = css`
    :host {
      display: var(--smartpay-display, var(--apolopay-display, inline-block));
    }

    #trigger-wrapper {
      position: relative;
      display: var(--smartpay-trigger-display, var(--apolopay-trigger-display, inline-block));
      width: var(--smartpay-trigger-width, var(--apolopay-trigger-width, auto));
      cursor: pointer;
    }
  `;

  // --- Render Method ---
  protected override render() {
    // Renders the trigger button and the modal, passing down all necessary state
    return html`
      <div id="trigger-wrapper" @click=${this.handleOpen}>
        <slot>
          <smartpay-trigger-button
            .lang=${this.lang}
            .label=${this.label}
            .loading=${this.loading ||
      (this.isLoadingData && !this.hasConfigError) ||
      !this.isValidProcessId}
            .hasError=${this.hasConfigError}
            ?disabled=${this.disabled ||
      this.hasConfigError ||
      !this.isValidProcessId}
          ></smartpay-trigger-button>
        </slot>
      </div>

      <smartpay-payment-modal
        ?isOpen=${this.isOpen}
        .barrierDismissible=${this.barrierDismissible}
        .lang=${this.lang}
        .currentStep=${this.currentStep}
        .status=${this.status}
        .productTitle=${this.productTitle ?? ''}
        .error=${this.error}
        .isLoadingData=${this.isLoadingData}
        .assets=${this.assets}
        .selectedAsset=${this.selectedAsset}
        .selectedNetwork=${this.selectedNetwork}
        .qrCodeUrl=${this.qrCodeUrl}
        .paymentAddress=${this.paymentAddress}
        .amount=${this.amounts?.total ?? 0}
        .amountPaid=${this.amounts?.paid}
        .email=${this.email ?? ''}
        .qrCodeExpiresAt=${this.qrCodeExpiresAt}
        .paymentUrl=${this.paymentUrl}
        .isSandbox=${this.client?.isSandbox() ?? false}
        .prepareError=${this.prepareError}
        .methodError=${this.methodError}
        .changingMethod=${this.changingMethod}
        .checkingExpiry=${this.checkingExpiry}
        .paymentCode=${this.processId ?? ''}
        @closeRequest=${this.handleCloseRequest}
        @retryLoad=${this.handleRetryLoad}
        @retryDeposit=${this.handleRetryDeposit}
        @methodChange=${this.handleMethodChange}
        @expired=${this.handleExpired}
        @sandboxSimulate=${this.handleSandboxSimulate}
      ></smartpay-payment-modal>
    `;
  }
}
if (!customElements.get('smartpay-button')) {
  customElements.define('smartpay-button', SmartPayButton);
}

let legacyTagWarningShown = false;

/**
 * Legacy `<apolopay-button>` element, kept so existing merchant integrations keep working.
 * A separate subclass is required because the same constructor cannot be registered under
 * two tag names.
 *
 * @deprecated Use `<smartpay-button>` / `SmartPayButton` instead.
 */
export class ApoloPayButton extends SmartPayButton {
  override connectedCallback() {
    if (!legacyTagWarningShown) {
      legacyTagWarningShown = true;
      console.warn(
        '[Nexora SmartPay] <apolopay-button> is deprecated and will be removed in a future major version. Use <smartpay-button> instead.'
      );
    }
    super.connectedCallback();
  }
}

if (!customElements.get('apolopay-button')) {
  customElements.define('apolopay-button', ApoloPayButton);
}

// Global type declaration for TypeScript
declare global {
  interface HTMLElementTagNameMap {
    'smartpay-button': SmartPayButton;
    /** @deprecated Use `smartpay-button` instead. */
    'apolopay-button': ApoloPayButton;
  }
}
