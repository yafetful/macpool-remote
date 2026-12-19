// Sign-in state, the account summary and the client config: the portal's
// client API document, sections 1 to 4.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/macpool/api/api.dart';

import 'app_storage.dart';

/// Opens [url] in the system browser. Returns false when it could not.
typedef UrlOpener = Future<bool> Function(Uri url);

typedef Now = DateTime Function();

enum SessionStatus {
  /// [SessionController.start] has not finished reading the stored token.
  starting,

  /// No token: show the sign-in screen (and [SessionController.signIn] while
  /// a sign-in is under way).
  signedOut,

  /// A token is stored. See [SessionController.verifying] and
  /// [SessionController.offline].
  signedIn,
}

/// Why the session last went to [SessionStatus.signedOut].
enum SignedOutReason {
  /// Never signed in on this device, or the stored token could not be read.
  none,

  /// The customer signed out.
  userSignedOut,

  /// The portal answered 401 `not_signed_in`: the token can no longer be
  /// used (unused for too long, signed out from the portal, password
  /// changed). Say so on the sign-in screen.
  tokenRejected,
}

enum SignInPhase {
  /// Asking the portal for a sign-in request.
  starting,

  /// Waiting for the customer to allow the sign-in in the browser. Show
  /// [SignInState.code] and the buttons to open the page again, "Continue"
  /// ([SessionController.checkNow]) and "Cancel".
  waiting,

  /// "Don't allow" was clicked in the browser.
  denied,

  /// The request expired (said by the portal, or [SignInState.expiresAt]
  /// passed): offer to start again.
  expired,

  /// The sign-in could not be started or did not complete; see
  /// [SignInState.failure] and [SignInState.error].
  failed,
}

enum SignInFailure {
  /// `POST /api/client/login` failed; [SignInState.error] says why (e.g.
  /// network, or 429 `too_many_requests`).
  startFailed,

  /// The token poll returned a `state` this client does not know: "sign-in
  /// did not complete, please retry".
  unknownState,

  /// The token poll was refused with an error code that retrying cannot fix
  /// (403 `wrong_verifier`).
  refused,
}

/// Snapshot of a sign-in under way, for the waiting screen.
@immutable
class SignInState {
  const SignInState({
    required this.phase,
    this.register = false,
    this.code,
    this.url,
    this.registerUrl,
    this.expiresAt,
    this.checking = false,
    this.lastCheckError,
    this.openFailed = false,
    this.failure,
    this.error,
  });

  final SignInPhase phase;

  /// Whether the customer chose "create account".
  final bool register;

  /// The six digits the browser shows too.
  final String? code;

  /// Sign-in page and registration page. Shown so that the customer can copy
  /// them when the browser could not be opened.
  final String? url;
  final String? registerUrl;

  /// When the request stops being valid.
  final DateTime? expiresAt;

  /// A token poll is in flight.
  final bool checking;

  /// The last token poll failed without ending the sign-in (network, portal
  /// briefly unavailable, rate limited); polling goes on until
  /// [expiresAt]. Null after a poll that got an answer.
  final MacPoolApiException? lastCheckError;

  /// The browser could not be opened: show the URL.
  final bool openFailed;

  /// Set in [SignInPhase.failed].
  final SignInFailure? failure;

  /// The error behind [failure], when there is one.
  final MacPoolApiException? error;

  /// The URL the customer's choice opens.
  String? get pageUrl => register ? registerUrl : url;

  SignInState _copy({
    SignInPhase? phase,
    bool? checking,
    MacPoolApiException? lastCheckError,
    bool clearLastCheckError = false,
    bool? openFailed,
    SignInFailure? failure,
    MacPoolApiException? error,
  }) =>
      SignInState(
        phase: phase ?? this.phase,
        register: register,
        code: code,
        url: url,
        registerUrl: registerUrl,
        expiresAt: expiresAt,
        checking: checking ?? this.checking,
        lastCheckError: clearLastCheckError
            ? null
            : (lastCheckError ?? this.lastCheckError),
        openFailed: openFailed ?? this.openFailed,
        failure: failure ?? this.failure,
        error: error ?? this.error,
      );

  // The URLs carry the sign-in request id; not secret, but not useful in
  // logs either.
  @override
  String toString() => 'SignInState(${phase.name}, checking: $checking, '
      'lastCheckFailed: ${lastCheckError != null})';
}

/// The whole sign-in lifecycle, the account summary and the client config.
///
/// The UI listens to this object. Other controllers report the account
/// they read ([accountRefreshed], [accountRefreshFailed]) and every 401
/// `not_signed_in` ([handleSignedOut]) here.
///
/// A network failure or a 5xx never signs out and never clears cached data;
/// only 401 `not_signed_in` and [signOut] do.
class SessionController extends ChangeNotifier {
  SessionController({
    required this.api,
    required this.storage,
    required this.appVersion,
    required String deviceName,
    required this.platform,
    required this.openUrl,
    Now? now,
    Pkce Function()? newPkce,
  })  : deviceName = normalizeDeviceName(deviceName) ?? kFallbackDeviceName,
        _now = now ?? DateTime.now,
        _newPkce = newPkce ?? Pkce.generate;

  /// Sent as the device name when the given one is empty.
  static const kFallbackDeviceName = 'MacPool Remote';

  /// First retry after a failed config read; doubles up to
  /// [kConfigRefreshInterval].
  static const kConfigRetryInitial = Duration(minutes: 1);

  /// The API client. Its [MacPoolApi.token] is set and cleared here only.
  final MacPoolApi api;
  final MacPoolStorage storage;

  /// This app's version, e.g. `2.0.0`.
  final String appVersion;
  final String deviceName;
  final ClientPlatform platform;
  final UrlOpener openUrl;

  final Now _now;
  final Pkce Function() _newPkce;

  bool _disposed = false;
  bool _started = false;

  // --- Session ---

  SessionStatus _status = SessionStatus.starting;
  SessionStatus get status => _status;
  bool get isSignedIn => _status == SessionStatus.signedIn;

  SignedOutReason _signedOutReason = SignedOutReason.none;
  SignedOutReason get signedOutReason => _signedOutReason;

  /// Changes whenever the session's data is cleared (sign-out, rejected
  /// token, new sign-in). Pass it with results of requests started under
  /// it, so that late results of an old session are dropped.
  int get generation => storage.generation;

  bool _verifying = false;

  /// Signed in, and the stored token is being checked with `GET /api/me`.
  /// Cached data may be shown meanwhile.
  bool get verifying => _verifying;

  bool _offline = false;

  /// Signed in, but the last account read failed (network, portal
  /// unavailable, unexpected answer). [account] is the cached one, if any.
  /// Cached connection details may still be used.
  bool get offline => _offline;

  MacPoolApiException? _lastAccountError;
  MacPoolApiException? get lastAccountError => _lastAccountError;

  Account? _account;

  /// The last account summary read, or the cached one. Null when signed out,
  /// or signed in with nothing read yet.
  Account? get account => _account;

  String? _approvedEmail;

  /// The account's e-mail: from [account], or from the sign-in answer until
  /// the account has been read.
  String? get email => _account?.email ?? _approvedEmail;

  bool _tokenNotSaved = false;

  /// The token from the last sign-in could not be written to the secret
  /// store: the session works until the app exits, then sign-in is needed
  /// again.
  bool get tokenNotSaved => _tokenNotSaved;

  bool _signingOut = false;

  /// [signOut] is waiting for the logout call.
  bool get signingOut => _signingOut;

  // --- Client config ---

  ClientConfig? _config;

  /// The last config read (this run or a previous one). Null: never read;
  /// then there is no requirement.
  ClientConfig? get config => _config;

  MacPoolApiException? _configError;

  /// The last config read failed. [config] stays as it was.
  MacPoolApiException? get configError => _configError;

  Timer? _configTimer;
  int _configFailures = 0;

  /// [UpdateRequirement.updateRequired]: block the UI with "please update"
  /// and [downloadUrl].
  UpdateRequirement get updateRequirement => checkUpdate(appVersion, _config);
  bool get updateRequired =>
      updateRequirement == UpdateRequirement.updateRequired;
  bool get updateAvailable =>
      updateRequirement == UpdateRequirement.updateAvailable;
  String? get downloadUrl => _config?.downloadUrl;
  Map<String, String> get toolDownloads => _config?.toolDownloads ?? const {};

  // --- Sign-in ---

  SignInState? _signIn;

  /// The sign-in under way or just ended (denied, expired, failed). Null
  /// when none; cleared by [cancelSignIn] and on success.
  SignInState? get signIn => _signIn;

  int _attempt = 0;
  Pkce? _pkce;
  String? _loginId;
  Duration _interval = kLoginPollIntervalDefault;
  Timer? _pollTimer;
  Timer? _expiryTimer;
  Future<void>? _polling;
  bool _expiredLocally = false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // ---------------------------------------------------------------------
  // Start-up

  /// Loads the cached config and reads it again, and restores the session
  /// from the stored token. Completes once the status is known and, with a
  /// token, the token has been checked. Call once.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    unawaited(_startConfig());

    final String? token;
    try {
      token = await storage.readToken();
    } catch (_) {
      // Cannot tell whether there is a token. Sign in again, but leave the
      // stored data alone: the failure may be temporary.
      _status = SessionStatus.signedOut;
      _notify();
      return;
    }
    if (token == null || token.isEmpty) {
      // Nothing may outlive the token: clear leftovers of an old session.
      await storage.clearAccountData();
      _status = SessionStatus.signedOut;
      _notify();
      return;
    }

    api.token = token;
    final gen = generation;
    final cached = await storage.readAccount();
    if (gen != generation || _disposed) return;
    _account = cached;
    _status = SessionStatus.signedIn;
    _verifying = true;
    _notify();
    await _verify(gen);
  }

  /// Checks the token with `GET /api/me`.
  Future<void> _verify(int gen) async {
    try {
      final me = await api.getMe();
      if (gen != generation || _disposed) return;
      _verifying = false;
      _setAccount(me, gen);
    } on MacPoolApiException catch (e) {
      if (gen != generation || _disposed) return;
      _verifying = false;
      if (e.kind == ApiFailureKind.signedOut) {
        await handleSignedOut(generation: gen);
      } else {
        _offline = true;
        _lastAccountError = e;
        _notify();
      }
    }
  }

  void _setAccount(Account account, int gen) {
    _account = account;
    _offline = false;
    _lastAccountError = null;
    unawaited(storage.writeAccount(gen, account));
    _notify();
  }

  // ---------------------------------------------------------------------
  // Reports from other controllers

  /// A fresh account summary was read under [generation].
  void accountRefreshed(Account account, {required int generation}) {
    if (generation != this.generation || !isSignedIn || _disposed) return;
    _setAccount(account, generation);
  }

  /// Reading the account under [generation] failed. A 401
  /// `not_signed_in` signs out; anything else only marks [offline].
  Future<void> accountRefreshFailed(MacPoolApiException error,
      {required int generation}) async {
    if (generation != this.generation || !isSignedIn || _disposed) return;
    if (error.kind == ApiFailureKind.signedOut) {
      await handleSignedOut(generation: generation);
      return;
    }
    _offline = true;
    _lastAccountError = error;
    _notify();
  }

  /// The single place to report a 401 `not_signed_in` from any request.
  /// Goes to signed out with [SignedOutReason.tokenRejected] and clears the
  /// token and all cached account data. [generation] is the one the
  /// request was started under; a late answer for an old session is
  /// ignored.
  Future<void> handleSignedOut({int? generation}) async {
    if (!isSignedIn) return;
    if (generation != null && generation != this.generation) return;
    await _clearSession(SignedOutReason.tokenRejected);
  }

  Future<void> _clearSession(SignedOutReason reason) {
    final cleared = storage.clearAccountData();
    api.token = null;
    _account = null;
    _approvedEmail = null;
    _offline = false;
    _lastAccountError = null;
    _verifying = false;
    _tokenNotSaved = false;
    _status = SessionStatus.signedOut;
    _signedOutReason = reason;
    _notify();
    return cleared;
  }

  // ---------------------------------------------------------------------
  // Sign-out

  /// Best-effort `POST /api/logout`, then clears the token and all cached
  /// account data whatever the call's result.
  Future<void> signOut() async {
    if (!isSignedIn || _signingOut) return;
    final gen = generation;
    _signingOut = true;
    _notify();
    try {
      await api.logout();
    } catch (_) {
      // Best effort: the token is dropped locally either way.
    }
    _signingOut = false;
    if (gen == generation && isSignedIn) {
      await _clearSession(SignedOutReason.userSignedOut);
    } else {
      _notify();
    }
  }

  // ---------------------------------------------------------------------
  // Sign-in

  /// Starts a sign-in in the browser: asks the portal for a request, shows
  /// its code, opens the sign-in page (the registration page when
  /// [register]) and polls for the token at the returned interval until it
  /// is approved, denied or expired, or `expires_in` has passed.
  ///
  /// Only while signed out. A sign-in already under way is replaced.
  Future<void> startSignIn({bool register = false}) {
    if (_status != SessionStatus.signedOut) {
      throw StateError('startSignIn needs the signed-out state');
    }
    return _startSignIn(register);
  }

  Future<void> _startSignIn(bool register) async {
    _stopSignIn();
    final attempt = ++_attempt;
    final pkce = _newPkce();
    _signIn = SignInState(phase: SignInPhase.starting, register: register);
    _notify();

    final LoginStart start;
    try {
      start = await api.startLogin(
          pkce: pkce,
          deviceName: deviceName,
          platform: platform,
          version: appVersion);
    } on MacPoolApiException catch (e) {
      if (attempt != _attempt || _disposed) return;
      _signIn = _signIn!._copy(
          phase: SignInPhase.failed,
          failure: SignInFailure.startFailed,
          error: e);
      _notify();
      return;
    }
    if (attempt != _attempt || _disposed) return;

    _pkce = pkce;
    _loginId = start.id;
    _interval = start.interval > Duration.zero
        ? start.interval
        : kLoginPollIntervalDefault;
    _expiredLocally = false;
    _signIn = SignInState(
      phase: SignInPhase.waiting,
      register: register,
      code: start.code,
      url: start.url,
      registerUrl: start.registerUrl,
      expiresAt: _now().add(start.expiresIn),
    );
    _expiryTimer = Timer(start.expiresIn, () => _expire(attempt));
    _schedulePoll(_interval);
    _notify();
    await openSignInPage();
  }

  /// Opens the page of the sign-in under way again (the registration page
  /// when [register] is given and true; by default the page chosen at
  /// start). Returns whether the browser could be opened.
  Future<bool> openSignInPage({bool? register}) async {
    final s = _signIn;
    if (s == null || s.phase != SignInPhase.waiting) return false;
    final attempt = _attempt;
    final target = (register ?? s.register) ? s.registerUrl : s.url;
    final uri = target == null ? null : Uri.tryParse(target);
    var ok = false;
    if (uri != null) {
      try {
        ok = await openUrl(uri);
      } catch (_) {
        ok = false;
      }
    }
    if (attempt != _attempt || _disposed || _signIn == null) return ok;
    _signIn = _signIn!._copy(openFailed: !ok);
    _notify();
    return ok;
  }

  /// "Already finished in the browser? Continue": polls at once. Joins a
  /// poll already in flight.
  Future<void> checkNow() {
    if (_signIn?.phase != SignInPhase.waiting) return Future.value();
    return _poll();
  }

  /// Stops the sign-in under way, or dismisses one that ended.
  void cancelSignIn() {
    if (_signIn == null) return;
    _stopSignIn();
    _attempt++;
    _signIn = null;
    _notify();
  }

  void _stopSignIn() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _expiryTimer?.cancel();
    _expiryTimer = null;
    _pkce = null;
    _loginId = null;
    _polling = null;
  }

  void _schedulePoll(Duration delay) {
    _pollTimer?.cancel();
    _pollTimer = Timer(delay, () {
      _pollTimer = null;
      unawaited(_poll());
    });
  }

  void _expire(int attempt) {
    if (attempt != _attempt || _signIn?.phase != SignInPhase.waiting) return;
    _pollTimer?.cancel();
    _pollTimer = null;
    _expiryTimer = null;
    _expiredLocally = true;
    _signIn = _signIn!._copy(phase: SignInPhase.expired, checking: false);
    // The verifier is kept until a poll in flight has answered: an
    // approval that arrives just after the local expiry is still accepted.
    if (_polling == null) _pkce = null;
    _notify();
  }

  Future<void> _poll() {
    final inFlight = _polling;
    if (inFlight != null) return inFlight;
    final id = _loginId;
    final pkce = _pkce;
    if (id == null || pkce == null) return Future.value();
    _pollTimer?.cancel();
    _pollTimer = null;
    final attempt = _attempt;
    _signIn = _signIn!._copy(checking: true);
    _notify();
    final f = _pollOnce(attempt, id, pkce);
    _polling = f;
    return f.whenComplete(() {
      if (attempt == _attempt) {
        _polling = null;
        if (_expiredLocally) _pkce = null;
      }
    });
  }

  Future<void> _pollOnce(int attempt, String id, Pkce pkce) async {
    TokenPollResult result;
    try {
      result = await api.pollLoginToken(id, pkce);
    } on MacPoolApiException catch (e) {
      if (!_stillWaiting(attempt)) return;
      if (e.kind == ApiFailureKind.rejected &&
          e.code == ApiErrorCode.wrongVerifier) {
        _endSignIn(SignInPhase.failed,
            failure: SignInFailure.refused, error: e);
        return;
      }
      // Network, portal unavailable, rate limited or an unreadable answer:
      // keep polling until the request expires.
      _signIn = _signIn!._copy(checking: false, lastCheckError: e);
      final retry = e.retryAfter;
      _schedulePoll(
          retry != null && retry > _interval ? retry : _interval);
      _notify();
      return;
    }

    if (result.state == TokenPollState.approved &&
        attempt == _attempt &&
        result.token != null &&
        (_signIn?.phase == SignInPhase.waiting ||
            (_signIn?.phase == SignInPhase.expired && _expiredLocally))) {
      await _finishSignIn(result);
      return;
    }
    if (!_stillWaiting(attempt)) return;
    switch (result.state) {
      case TokenPollState.pending:
        _signIn =
            _signIn!._copy(checking: false, clearLastCheckError: true);
        _schedulePoll(_interval);
        _notify();
      case TokenPollState.denied:
        _endSignIn(SignInPhase.denied);
      case TokenPollState.expired:
        _endSignIn(SignInPhase.expired);
      case TokenPollState.approved:
      case TokenPollState.other:
        _endSignIn(SignInPhase.failed, failure: SignInFailure.unknownState);
    }
  }

  bool _stillWaiting(int attempt) =>
      !_disposed &&
      attempt == _attempt &&
      _signIn?.phase == SignInPhase.waiting;

  void _endSignIn(SignInPhase phase,
      {SignInFailure? failure, MacPoolApiException? error}) {
    _stopSignIn();
    _signIn = _signIn!._copy(
        phase: phase,
        checking: false,
        clearLastCheckError: true,
        failure: failure,
        error: error);
    _notify();
  }

  Future<void> _finishSignIn(TokenPollResult result) async {
    final token = result.token!;
    _stopSignIn();
    _attempt++;
    // Drop anything left from an earlier session before storing the token.
    await storage.clearAccountData();
    final gen = generation;
    try {
      await storage.writeToken(gen, token);
      _tokenNotSaved = false;
    } catch (_) {
      _tokenNotSaved = true;
    }
    if (_disposed || gen != generation) return;
    api.token = token;
    _approvedEmail = result.email;
    _account = null;
    _offline = false;
    _lastAccountError = null;
    _signIn = null;
    _status = SessionStatus.signedIn;
    _signedOutReason = SignedOutReason.none;
    _verifying = true;
    _notify();
    await _verify(gen);
  }

  // ---------------------------------------------------------------------
  // Client config

  Future<void> _startConfig() async {
    final cached = await storage.readClientConfig();
    if (_disposed) return;
    if (cached != null && _config == null) {
      _config = cached;
      _notify();
    }
    await refreshConfig();
  }

  /// Reads `GET /api/client/config` now. On success the next read is in
  /// [kConfigRefreshInterval]; on failure the last config stays and the
  /// read is retried sooner, backing off up to that interval.
  Future<void> refreshConfig() async {
    _configTimer?.cancel();
    _configTimer = null;
    Duration next;
    try {
      final c = await api.getConfig();
      if (_disposed) return;
      _config = c;
      _configError = null;
      _configFailures = 0;
      unawaited(storage.writeClientConfig(c));
      next = kConfigRefreshInterval;
    } on MacPoolApiException catch (e) {
      if (_disposed) return;
      _configError = e;
      _configFailures++;
      final factor = math.pow(2, math.min(_configFailures - 1, 20)).toInt();
      next = kConfigRetryInitial * factor;
      if (next > kConfigRefreshInterval) next = kConfigRefreshInterval;
    }
    _configTimer?.cancel();
    _configTimer = Timer(next, () => unawaited(refreshConfig()));
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopSignIn();
    _configTimer?.cancel();
    super.dispose();
  }

  @override
  String toString() => 'SessionController(${_status.name}, '
      'offline: $_offline, signIn: ${_signIn?.phase.name})';
}
