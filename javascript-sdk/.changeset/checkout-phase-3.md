---
"@nexora-smartpay/core": minor
"@nexora-smartpay/ui": minor
---

**New checkout flow** (phase 3 of `docs/CHECKOUT_FLOW.md`), the same as the Dart SDK and Nexora POS:

- The modal opens straight to the QR of USDT on Ethereum (or the first available method) after a single notice with the terms and the network to use. The asset and network list steps are gone: both change from the QR screen, and a different network asks for confirmation first.
- The QR screen has a countdown chip, an "Any wallet" / "Binance" QR switch, the exact amount to send with a copy button, the address, and a warning naming the only valid asset and network.
- After a partial payment the asset and network are locked, and a card shows paid and remaining with a progress bar.
- When the countdown ends, the QR hides for 30 seconds while a last-second payment is checked; then the payment expires. If part of it was received, the result shows the payment code with a copy button.
- Closing while paying asks first ("Leave the payment?"), and shows the payment code when part of it was received.
- The success result shows directly, without the fake "processing" step.
- Texts aligned with Nexora POS: an expired payment is titled "Time to pay ran out" (it said "Payment Error"), and the partial payment card says "Received" / "Left to pay".
- The asset and network selectors and their lists show the catalog icons, and the sandbox fallback catalog now has placeholder icons.
- The "Any wallet" / "Binance" switch shows a QR glyph and the Binance logo, as in Nexora POS.
- The close button stays visible at the top while the modal content scrolls.
- If the first deposit address can't be requested, the modal says so with a retry; if changing the method fails, the previous QR stays.

`core` adds `PaymentMethods`, `paymentAmountsFrom`, `remainingOf`, `atLeast` and the `checkout` texts. `ModalStep` gains `PREPARING`; `SELECT_ASSET` and `SELECT_NETWORK` are deprecated.
