---
"@nexora-smartpay/core": patch
"@nexora-smartpay/ui": patch
---

**Payment modal fixes** (phase 1 of `docs/CHECKOUT_FLOW.md`):

- When confirming the network fails, the network step now says so ("We couldn't prepare the payment…") instead of silently staying on the list.
- The socket service no longer disconnects when asked to connect while already connected; it keeps the existing connection.
- The English title of the terms dialog is "Terms and Conditions" (it said "Disclaimer"), like the Dart SDK.
