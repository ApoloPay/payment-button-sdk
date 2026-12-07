/**
 * Where the modal is (docs/CHECKOUT_FLOW.md): preparing the first QR (catalog,
 * notice, deposit address), paying it, and the result. There are no asset or
 * network list steps anymore: both are changed from the QR screen.
 */
export enum ModalStep {
  PREPARING = 0,
  SHOW_QR = 2,
  RESULT = 3,
  /** @deprecated The modal no longer has this step; it is `PREPARING`. */
  SELECT_ASSET = 0,
  /** @deprecated The modal no longer has this step; the network changes on the QR screen. */
  SELECT_NETWORK = 1,
}

export type SandboxOutcome = 'success' | 'partial' | 'error' | 'expired';