## 1.0.0

* Initial release of the Apolo Pay SDK for Flutter.
* Support for payment button integration.
* Secure transaction processing.

## 1.1.0

*   **i18n**: Major localization updates for Spanish, adding new translations for the payment modal (asset selection, network selection, success, and error states).
*   **Event Handling**: Synchronized event logic with the JS SDK to provide consistent `onSuccess`, `onPartialPayment`, and `onError` callbacks.
*   **Web Component Integration**: Internal improvements to the custom element bridge for better compatibility with the latest `<apolopay-button>`.
*   **Reliability**: Enhanced WebSocket connection stability and error logging for transaction status monitoring.
*   **Styling**: Updated default theme and styles to match the latest design system of the checkout modal.

## 1.1.1

*   **Reliability**: Enhanced WebSocket connection stability and error logging for transaction status monitoring.

## 1.2.0

*   **Disclaimer Modals**: Implemented the `InfoModal` component to show mandatory terms and conditions and network-specific warnings.
*   **Rich Text Support**: Added a utility to render HTML-like tags (bold, highlight, line breaks) within the UI for better message formatting.
*   **Improved Amount Handling**: Enhanced precision when processing `amount` and `amountPaid` values, ensuring they are correctly handled as doubles.
*   **New Processing State**: Introduced a dedicated UI state for when a payment is being processed, improving user feedback.
*   **Event Synchronization**: Updated modal navigation logic to ensure events are dispatched only when the modal is fully closed, matching the JS SDK behavior.

*   **Sandbox Mode**: Added a "Simulate partial payment" option to the sandbox picker, alongside success/error/expired. The sandbox flow now fetches the real (public) asset/network catalog for accurate icons — with an offline fallback if unreachable — while the QR/payment step and the WebSocket connection stay fully mocked and isolated from the real backend.
*   **Sandbox UI**: The "Modo prueba" badge is now a floating, non-interactive indicator anchored to the modal's top edge instead of taking up layout space. A new "Simular pago" button and explanatory banner replace the "scan to pay" banner and network warnings while in sandbox mode. The QR code now encodes a placeholder message in sandbox mode instead of any (fake) payment data.
*   **Bug Fix**: Fixed a bug where a simulated partial payment result could leak into the next QR or process instead of resetting when a new network was selected or a new `processId` was assigned.
*   **Bug Fix**: `ApoloPayButton` no longer rejects valid sandbox (`pk_test_...`) keys of non-standard length, matching the JS SDK's validation behavior.
*   **Refactor**: Extracted a shared `Network.apolopayNetworkId` / `isApoloPay` helper, replacing scattered `'apolopay'` string checks.
*   **Testing**: Added a `flutter_test` suite covering sandbox service isolation, network helpers, and button config validation.


## 2.0.0

*   **Catalog load failure has a way out**: when the asset catalog can't be loaded (timeout, host down), the first step now shows the error and a "Reintentar" / "Try again" button instead of an empty list.

*   **BREAKING – Renamed to Nexora SmartPay**: The package is now published as `nexora_smartpay_sdk` (previously `apolopay_sdk`), with the main library at `package:nexora_smartpay_sdk/nexora_smartpay_sdk.dart`. Public classes were renamed from `ApoloPay*` to `SmartPay*` (`SmartPayClient`, `SmartPayButton`, `SmartPayOptions`, `SmartPayService`) and their source files moved accordingly (`smart_pay_client.dart`, `smartpay_button.dart`, `smartpay_models.dart`, `smartpay_service.dart`, `smartpay_modal.dart`).
*   **Backwards compatibility**: The old names `ApoloPayClient`, `ApoloPayButton`, `ApoloPayOptions` and `ApoloPayService` are still exported as `@Deprecated` typedefs of the new classes, so existing code only needs the new dependency and import path. They will be removed in a future major version.
*   **BREAKING – New default hosts, configurable per client**: `SmartPayClient` now talks to `https://api.smartpaylatam.com` / `https://ws.smartpaylatam.com` by default (previously `pb-api.apolopay.app` / `pb-ws.apolopay.app`). New optional `apiUrl` / `socketUrl` constructor parameters (also exposed as `apiUrl`/`socketUrl` fields and `getApiUrl()`/`getSocketUrl()`) override them per client; only `https://` is accepted (`http://localhost` / `http://127.0.0.1` for local development), trailing slashes are trimmed, and an invalid value throws `ArgumentError`. New exported constants `defaultApiUrl`, `defaultSocketUrl`, `legacyApoloApiUrl` and `legacyApoloSocketUrl` (the old Apolo hosts, still serving the same backend during the transition).
*   **Host allowlist**: the client only accepts Nexora SmartPay hosts (`*.smartpaylatam.com`), Apolo Pay's legacy `pb-api`/`pb-ws.apolopay.app`, and `localhost`; any other host fails at construction.
*   **Nexora visual identity**: the button and the payment modal no longer show anything of Apolo Pay. The trigger button is now black with white text and Nexora's mark (soft 10px corners instead of a pill with a gradient border); the default `label` is `'Nexora'` (previously `'Apolo Pay'`). The modal uses Nexora's monochrome palette (white surfaces, `#08090B` text and primary buttons, `#202328` dark banners, `#6B7078` secondary text, `#D9DDE1` borders) and its state colors (success `#1E7A4C`, error `#B42332`, sandbox banner/badge `#5E430F` on `#FDF3E1`). The Apolo PNG logo (`lib/assets/logo_apolo.dart`) was replaced by a vector `NexoraMark` widget (`lib/assets/nexora_mark.dart`, a `CustomPainter`, no new dependency). The terms texts now read "...the Terms and Conditions of Nexora" / "...los Términos y Condiciones de Nexora" and link to `https://smartpaylatam.com/terminos`.
*   **QR generated locally**: the deposit QR is no longer requested from `api.qrserver.com` (which received every deposit address and broke the QR if it was down). The modal renders it on-device with `QrImageView` from the payment address, now with error correction level H because of the center logo. `QrResponseData.qrCodeUrl` is kept and now holds a locally generated SVG data URI (`data:image/svg+xml;...`) of the same address, built with the `qr` package (now a direct dependency, already used by `qr_flutter`); new exported helper `generateQrCodeDataUri(data)`. The encoded content is unchanged.
*   **Request timeout**: `GET /payment-button/assets` and `POST /payment-button/process/confirm` now give up after 10 s (`TimeoutException` surfaced as the existing `ClientError` with `get_assets_error` / `qr_fetch_error`), so an unreachable host no longer leaves the button loading for 20+ s. In sandbox mode the offline catalog fallback now kicks in after at most 10 s.
*   **Bug Fix**: the QR center overlay no longer tries to load an empty network image (sandbox offline catalog); it shows the generic QR icon instead.
*   **Network confirmation failure is shown**: when `POST /payment-button/process/confirm` fails, the network step now shows the error ("No pudimos preparar el pago…" / "We couldn't prepare the payment…") instead of silently staying on the list. It clears on the next attempt or when going back.
*   **Back from the QR stops it**: going back from the QR to the network list now cancels the countdown and disconnects the socket, like the JS SDK. Before, the countdown kept running and could jump to the "expired" result from the network list.
*   **Same socket behavior as the JS SDK**: the socket joins the process with the merchant's `processId` (it used the confirm response's `id`); a failed payment event (`success: false`) reports `payment_failed` (it reported `unknown_error`); and a connection error reports `connect_error` with the localized message (it reported `socket_connection_error` with a fixed Spanish text).
*   **New checkout flow** (docs/CHECKOUT_FLOW.md, the same flow as Nexora POS): the modal goes straight to the QR with USDT on Ethereum (or the first available asset and network). The asset and network are changed from the QR screen and are locked once any payment arrives; changing to another network asks for a short confirmation first. The asset and network list steps are gone.
*   **One notice before the address**: the terms dialog moved from the button into the modal and now also names the network about to be used. It's shown before the deposit address is requested, so the countdown (set by the backend at that moment) only starts once the buyer can pay. Declining it closes the modal (`onDismissed`).
*   **QR screen**: "Expires in mm:ss" (in the alert color for the last 2 minutes), an "Any wallet" / "Binance" QR switch (Binance: EIP-681 with the chain id on EVM networks, the address elsewhere; chain ids are derived from the network name, since the catalog doesn't send them), "{amount} on {network}" under the QR, "Send exactly" with a copy button, a partial-payment card with progress, and a single network warning.
*   **Expiry**: when the countdown ends the modal hides the QR and keeps listening for 30 seconds ("Time's up. We're checking whether your payment arrived…") before showing the expired result, in case a last-second payment is still confirming. An expired payment with a partial payment says how much arrived and shows the payment code, copyable, for support.
*   **Leaving asks first**: closing (X, Esc, back, barrier) while the QR is up asks "Leave the payment?"; with a partial payment it also shows the payment code, copyable. No confirmation before the QR or after the result.
*   **No more fake "Processing"**: a confirmed payment goes straight to the success result (the 2-second processing screen is removed).
*   **Bug Fix**: the notice dialog no longer overflows on short screens; its content shrinks and scrolls.
*   **Catalog icons**: the asset and network selectors on the QR screen and their change lists show the icons the catalog sends (hidden if one fails to load). New `CatalogIcon` widget, which also takes `data:` URIs. The sandbox fallback catalog now has small embedded placeholder icons for USDT, Ethereum and NEAR, so the offline demo shows them too (and the QR center shows the network icon instead of the Nexora mark).
*   **QR format switch icons**: "Any wallet" shows a QR glyph and "Binance" the Binance logo (`BinanceMark`, painted with no new dependency), as in Nexora POS.
*   **Texts as in Nexora POS**: an expired payment is titled "Time to pay ran out" / "El tiempo para pagar terminó" with a timer icon (it said "Payment Error"), and the partial payment card says "Received" / "Left to pay" ("Recibido" / "Falta por pagar") instead of "Paid" / "Remaining to pay".
