// Recommended polling intervals. The portal has no hard limits; these are the
// rates it asks clients to keep to.

/// `GET /api/client/config`: once at start-up, then every 6 hours.
const kConfigRefreshInterval = Duration(hours: 6);

/// `GET /api/orders` (machine list): every 60 seconds while the window is in
/// the foreground; immediately when it comes back to the foreground or the
/// customer refreshes.
const kOrdersPollInterval = Duration(seconds: 60);

/// `GET /api/me` (includes the unread count): together with the machine
/// list, every 60 seconds.
const kMePollInterval = Duration(seconds: 60);

/// `GET /api/plans` (which payment methods are usable): together with the
/// machine list, every 60 seconds.
const kPaymentOptionsPollInterval = Duration(seconds: 60);

/// `GET /api/orders/{id}` while waiting for an acceleration switch: every 5
/// seconds until `rd_hub.settled` is true, for at most 10 minutes.
const kRdHubSettlePollInterval = Duration(seconds: 5);
const kRdHubSettleTimeout = Duration(minutes: 10);

/// `GET /api/payments/{id}` while waiting for a payment: every 5 seconds for
/// at most 10 minutes, then only together with the machine list.
const kPaymentPollInterval = Duration(seconds: 5);
const kPaymentPollTimeout = Duration(minutes: 10);

/// `POST /api/client/login/{id}/token`: use the `interval` of the sign-in
/// response; this is its documented value, for when none is at hand.
const kLoginPollIntervalDefault = Duration(seconds: 2);

/// After `rd_hub.settled` becomes true, RustDesk may need another 1 to 3
/// minutes to register on the relay. A connection failure within this time
/// should say "please wait a moment and retry".
const kRelayRegistrationDelay = Duration(minutes: 3);

/// When the relay cuts a machine off for exhausted traffic, the portal may
/// take a minute or two to report `exhausted`. After a connection failure,
/// read the order once; if it is not exhausted, read it again after this
/// delay before concluding.
const kExhaustedRecheckDelay = Duration(minutes: 1);

// `GET /api/notifications` has no interval: read it when the notification
// panel opens and when the unread count changes.
