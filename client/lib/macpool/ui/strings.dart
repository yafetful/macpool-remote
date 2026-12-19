import 'package:flutter/widgets.dart';

// The UI text in the app's two languages, keyed by identifiers. Self
// contained: no dependency on RustDesk's translations.
//
// Wording rules: plain, direct sentences; no exclamation marks; say what the
// customer can do next; times are local.

enum MacPoolLanguage {
  zh,
  en;

  /// The language for a locale: Chinese for any `zh` locale, else English.
  static MacPoolLanguage fromLocale(Locale? locale) =>
      locale?.languageCode == 'zh' ? zh : en;
}

/// The identifiers of every UI text. `{name}` in a text is a placeholder
/// filled by [MacPoolStrings.f].
enum S {
  appName,
  starting,

  // Updates
  updateRequiredTitle,
  updateRequiredBody,
  versionCurrentLatest,
  versionCurrent,
  downloadNewVersion,
  updateAvailable,
  download,
  dismiss,
  opensInBrowser,

  // Sign-in
  signInTitle,
  signInIntro,
  signIn,
  newToMacPool,
  createAccount,
  signInStarting,
  signInWaitTitle,
  registerWaitTitle,
  signInWaitHint,
  registerWaitHint,
  confirmationCode,
  codeValidUntil,
  openPageAgain,
  openFailed,
  copy,
  copied,
  alreadyDone,
  continueAction,
  checking,
  cancel,
  checkFailedNetwork,
  checkFailedService,
  checkFailedOther,
  signInDenied,
  signInExpired,
  signInFailedNetwork,
  signInFailedService,
  signInFailedRateLimited,
  signInFailedOther,
  sessionExpired,
  networkSettings,
  notAvailableYet,
  language,
  languageZh,
  languageEn,

  // Shell
  navMachines,
  navNotifications,
  navHelp,
  navSettings,
  signOut,
  signingOut,
  accountMenu,
  offlineIndicator,
  offlineHint,
  tokenNotSaved,
  accountSuspended,

  // Machine list
  myMachines,
  countsLine,
  updatedAgo,
  lastUpdatedAgo,
  refresh,
  refreshing,
  retrying,
  rentAMac,
  justNow,
  minuteAgo,
  minutesAgo,
  hourAgo,
  hoursAgo,
  staleTitle,
  staleCachedTitle,
  staleNetwork,
  staleService,
  staleOther,
  loadingMachines,
  emptyTitle,
  emptyBody,
  choosePlan,
  errorTitle,
  errorNetwork,
  errorService,
  errorOther,
  retryNow,
  historyHeading,

  // Card: status
  badgeActive,
  badgeExpiring,
  badgeGrace,
  badgeQueued,
  badgeProvisioning,
  badgeReinstalling,
  badgeReconfiguring,
  badgeMoving,
  badgeOnHold,
  badgeEnding,
  badgeEnded,
  badgeCancelled,
  badgeRefundPending,
  badgeUnknown,
  presenceOnline,
  presenceMaybeOffline,
  presenceUnknown,
  expiresOn,
  expiresAt,
  graceEndsAt,
  endsAt,
  endedOn,
  queuedFact,
  provisioningFact,
  lastSeen,
  holdFact,
  movingFact,
  reinstallingFact,
  reconfiguringFact,
  noAccessFact,
  unknownFact,
  cancelledFact,
  refundFact,

  // Card: acceleration
  accelerated,
  notAccelerated,
  remaining,
  usedOfTotal,
  trafficLow,
  trafficExhausted,
  trafficNone,
  accelOffHint,
  noAccelHint,
  switchingOnHint,
  switchingOffHint,
  accelerationLabel,
  turningOn,
  turningOff,
  switchTimedOut,
  accelUnavailableNow,
  accelStale,
  accelErrorAlreadyOn,
  accelErrorNotOn,
  accelErrorUnavailable,
  accelErrorNotInService,
  accelErrorOnHold,
  accelErrorEnding,
  accelErrorMoving,
  accelErrorSuspended,
  accelErrorNoSuchOrder,
  accelErrorNetwork,
  accelErrorService,
  accelErrorOther,

  // Card: actions
  connect,
  useOtherTool,
  otherToolsUu,
  otherToolsUuRustDesk,
  buyTraffic,
  viewDetails,
}

const Map<S, String> _zh = {
  S.appName: 'MacPool Remote',
  S.starting: '正在启动…',
  S.updateRequiredTitle: '这个版本已经不能使用，请升级',
  S.updateRequiredBody: '下载并安装新版本后，就可以继续使用。',
  S.versionCurrentLatest: '当前版本 {current} · 最新版本 {latest}',
  S.versionCurrent: '当前版本 {current}',
  S.downloadNewVersion: '下载新版本',
  S.updateAvailable: '有新版本 {version}',
  S.download: '下载',
  S.dismiss: '关闭提示',
  S.opensInBrowser: '在网页中打开',
  S.signInTitle: '登录 MacPool',
  S.signInIntro: '在浏览器中登录你的 MacPool 账号，完成后回到这里。',
  S.signIn: '登录',
  S.newToMacPool: '第一次使用 MacPool？',
  S.createAccount: '创建账号',
  S.signInStarting: '正在打开登录页…',
  S.signInWaitTitle: '请在浏览器中完成登录',
  S.registerWaitTitle: '请在浏览器中创建账号',
  S.signInWaitHint: '核对浏览器里显示的确认码，一致时点“允许”。',
  S.registerWaitHint: '注册后核对浏览器里显示的确认码，一致时点“允许”。',
  S.confirmationCode: '确认码',
  S.codeValidUntil: '{time} 前有效',
  S.openPageAgain: '重新打开页面',
  S.openFailed: '无法打开浏览器。请把下面的地址复制到浏览器中打开。',
  S.copy: '复制',
  S.copied: '已复制',
  S.alreadyDone: '已经在浏览器中完成登录？',
  S.continueAction: '继续',
  S.checking: '正在确认…',
  S.cancel: '取消',
  S.checkFailedNetwork: '暂时连不上 MacPool，正在重试。',
  S.checkFailedService: 'MacPool 暂时不可用，正在重试。',
  S.checkFailedOther: '上次确认没有成功，正在重试。',
  S.signInDenied: '你在浏览器中选择了不允许，这次登录已取消。需要的话请重新登录。',
  S.signInExpired: '浏览器登录已超时，请重新登录。',
  S.signInFailedNetwork: '网络连接失败，请检查网络后重试。',
  S.signInFailedService: 'MacPool 暂时不可用，请稍后再试。',
  S.signInFailedRateLimited: '尝试次数过多，请过几分钟再试。',
  S.signInFailedOther: '登录没有完成，请重试。',
  S.sessionExpired: '登录已过期，请重新登录。',
  S.networkSettings: '网络设置',
  S.notAvailableYet: '暂不可用',
  S.language: '语言',
  S.languageZh: '简体中文',
  S.languageEn: 'English',
  S.navMachines: '我的机器',
  S.navNotifications: '通知',
  S.navHelp: '帮助',
  S.navSettings: '设置',
  S.signOut: '退出登录',
  S.signingOut: '正在退出…',
  S.accountMenu: '账号菜单',
  S.offlineIndicator: '未连接到 MacPool',
  S.offlineHint: '正在重试。仍可用已保存的连接信息连接机器。',
  S.tokenNotSaved: '登录状态没能保存，下次打开时需要重新登录。',
  S.accountSuspended: '账号已停用，各项操作暂时不能使用。如有疑问，请联系客服。',
  S.myMachines: '我的机器',
  S.countsLine: '进行中 {active} · 排队中 {queued} · 已结束 {ended}',
  S.updatedAgo: '更新于 {ago}',
  S.lastUpdatedAgo: '上次更新于 {ago}',
  S.refresh: '刷新',
  S.refreshing: '正在刷新',
  S.retrying: '正在重试',
  S.rentAMac: '租一台 Mac',
  S.justNow: '刚刚',
  S.minuteAgo: '1 分钟前',
  S.minutesAgo: '{n} 分钟前',
  S.hourAgo: '1 小时前',
  S.hoursAgo: '{n} 小时前',
  S.staleTitle: '未能更新，显示的是 {time} 的数据 · 正在重试',
  S.staleCachedTitle: '显示的是 {time} 保存的数据 · 正在更新',
  S.staleNetwork: '暂时连不上 MacPool。仍可用已保存的连接信息连接机器。',
  S.staleService: 'MacPool 暂时不可用。仍可用已保存的连接信息连接机器。',
  S.staleOther: '读取机器列表时出错。仍可用已保存的连接信息连接机器。',
  S.loadingMachines: '正在加载机器',
  S.emptyTitle: '还没有机器',
  S.emptyBody: '选一个套餐，租用你的第一台 Mac',
  S.choosePlan: '选择套餐',
  S.errorTitle: '暂时无法加载机器',
  S.errorNetwork: '请检查网络连接。正在自动重试。',
  S.errorService: 'MacPool 暂时不可用，正在自动重试。',
  S.errorOther: '正在自动重试。如果一直不成功，请联系客服。',
  S.retryNow: '重试',
  S.historyHeading: '已结束',
  S.badgeActive: '使用中',
  S.badgeExpiring: '即将到期',
  S.badgeGrace: '宽限期',
  S.badgeQueued: '排队中',
  S.badgeProvisioning: '开通中',
  S.badgeReinstalling: '重装系统中',
  S.badgeReconfiguring: '重新配置中',
  S.badgeMoving: '客服处理中',
  S.badgeOnHold: '已暂停',
  S.badgeEnding: '客服安排结束',
  S.badgeEnded: '已结束',
  S.badgeCancelled: '已取消',
  S.badgeRefundPending: '退款处理中',
  S.badgeUnknown: '其他状态',
  S.presenceOnline: '在线',
  S.presenceMaybeOffline: '可能已离线',
  S.presenceUnknown: '暂时没有信号',
  S.expiresOn: '{date}到期',
  S.expiresAt: '{date} {time} 到期',
  S.graceEndsAt: '宽限期截止 {date} {time}',
  S.endsAt: '将于 {date} {time} 结束',
  S.endedOn: '租期已于 {date}结束',
  S.queuedFact: '已付款，正在等待空闲的机器',
  S.provisioningFact: '正在准备机器，会自动刷新',
  S.lastSeen: '最近在线 {ago}',
  S.holdFact: '机器已停用，客服会联系你',
  S.movingFact: '客服正在处理，暂时不能连接',
  S.reinstallingFact: '正在安装系统，暂时不能连接',
  S.reconfiguringFact: '正在更新配置，暂时不能连接',
  S.noAccessFact: '连接信息暂时不可用，列表会自动刷新',
  S.unknownFact: '这台机器的状态暂时无法在这里显示，请在网页中查看',
  S.cancelledFact: '订单已取消',
  S.refundFact: '订单已取消，退款处理中',
  S.accelerated: '已加速',
  S.notAccelerated: '未加速',
  S.remaining: '剩余',
  S.usedOfTotal: '已用 {used} / 共 {total}',
  S.trafficLow: '加速流量快用完了',
  S.trafficExhausted: '流量已用完',
  S.trafficNone: '还没有加速流量',
  S.accelOffHint: '开启加速后，才能用 MacPool Remote 连接',
  S.noAccelHint: '这台机器没有加速线路，MacPool Remote 不能连接',
  S.switchingOnHint: '正在切换到加速线路，一两分钟后可以连接',
  S.switchingOffHint: '正在切回普通线路',
  S.accelerationLabel: '加速',
  S.turningOn: '正在开启加速…',
  S.turningOff: '正在关闭加速…',
  S.switchTimedOut: '切换用的时间比平时长，MacPool 会继续尝试',
  S.accelUnavailableNow: '暂时不能更改加速设置',
  S.accelStale: '连上 MacPool 后才能更改加速设置',
  S.accelErrorAlreadyOn: '加速已经开启',
  S.accelErrorNotOn: '加速已经关闭',
  S.accelErrorUnavailable: '这台机器暂时不能使用加速',
  S.accelErrorNotInService: '机器暂时不在服务中，无法更改加速设置',
  S.accelErrorOnHold: '已暂停，无法更改加速设置',
  S.accelErrorEnding: '客服安排结束，无法更改加速设置',
  S.accelErrorMoving: '客服处理中，无法更改加速设置',
  S.accelErrorSuspended: '账号已停用，无法更改加速设置',
  S.accelErrorNoSuchOrder: '找不到这台机器，列表已刷新',
  S.accelErrorNetwork: '暂时连不上 MacPool，请稍后再试',
  S.accelErrorService: 'MacPool 暂时不可用，请稍后再试',
  S.accelErrorOther: '没能更改加速设置，请稍后再试',
  S.connect: '连接',
  S.useOtherTool: '用其他工具连接',
  S.otherToolsUu: '可以用 UU 远程连接',
  S.otherToolsUuRustDesk: '可以用 UU 远程或官方 RustDesk 连接',
  S.buyTraffic: '购买流量',
  S.viewDetails: '查看详情',
};

const Map<S, String> _en = {
  S.appName: 'MacPool Remote',
  S.starting: 'Starting…',
  S.updateRequiredTitle: 'This version can no longer be used. Please update.',
  S.updateRequiredBody:
      'Download and install the new version to keep using MacPool Remote.',
  S.versionCurrentLatest: 'Current version {current} · Latest version {latest}',
  S.versionCurrent: 'Current version {current}',
  S.downloadNewVersion: 'Download the new version',
  S.updateAvailable: 'Version {version} is available',
  S.download: 'Download',
  S.dismiss: 'Dismiss',
  S.opensInBrowser: 'opens in your browser',
  S.signInTitle: 'Sign in to MacPool',
  S.signInIntro:
      'Sign in to your MacPool account in your browser, then come back here.',
  S.signIn: 'Sign in',
  S.newToMacPool: 'New to MacPool?',
  S.createAccount: 'Create account',
  S.signInStarting: 'Opening the sign-in page…',
  S.signInWaitTitle: 'Complete the sign-in in your browser',
  S.registerWaitTitle: 'Create your account in your browser',
  S.signInWaitHint:
      'Check that your browser shows the same code, then click Allow.',
  S.registerWaitHint:
      'After you sign up, check that your browser shows the same code, then '
          'click Allow.',
  S.confirmationCode: 'Confirmation code',
  S.codeValidUntil: 'Valid until {time}',
  S.openPageAgain: 'Open the page again',
  S.openFailed:
      'The browser could not be opened. Copy this address into your browser.',
  S.copy: 'Copy',
  S.copied: 'Copied',
  S.alreadyDone: 'Already finished in the browser?',
  S.continueAction: 'Continue',
  S.checking: 'Checking…',
  S.cancel: 'Cancel',
  S.checkFailedNetwork: 'Cannot reach MacPool right now. Still trying.',
  S.checkFailedService: 'MacPool is temporarily unavailable. Still trying.',
  S.checkFailedOther: 'The last check did not go through. Still trying.',
  S.signInDenied: 'You chose not to allow this sign-in in the browser. '
      'Sign in again if you want to continue.',
  S.signInExpired: 'The sign-in in the browser timed out. Please sign in again.',
  S.signInFailedNetwork: 'Could not connect. Check your network and try again.',
  S.signInFailedService:
      'MacPool is temporarily unavailable. Try again in a moment.',
  S.signInFailedRateLimited: 'Too many attempts. Try again in a few minutes.',
  S.signInFailedOther: 'Sign-in did not complete. Please try again.',
  S.sessionExpired: 'Your sign-in has expired. Please sign in again.',
  S.networkSettings: 'Network settings',
  S.notAvailableYet: 'Not available yet',
  S.language: 'Language',
  S.languageZh: '简体中文',
  S.languageEn: 'English',
  S.navMachines: 'Machines',
  S.navNotifications: 'Inbox',
  S.navHelp: 'Help',
  S.navSettings: 'Settings',
  S.signOut: 'Sign out',
  S.signingOut: 'Signing out…',
  S.accountMenu: 'Account menu',
  S.offlineIndicator: 'Not connected to MacPool',
  S.offlineHint:
      'Retrying. You can still connect with the saved connection details.',
  S.tokenNotSaved:
      'Your sign-in could not be saved. You will need to sign in again next '
          'time.',
  S.accountSuspended: 'Your account is suspended, so actions are unavailable. '
      'Contact support if you have questions.',
  S.myMachines: 'My machines',
  S.countsLine: '{active} active · {queued} in queue · {ended} ended',
  S.updatedAgo: 'Updated {ago}',
  S.lastUpdatedAgo: 'Last updated {ago}',
  S.refresh: 'Refresh',
  S.refreshing: 'Refreshing',
  S.retrying: 'Retrying',
  S.rentAMac: 'Rent a Mac',
  S.justNow: 'just now',
  S.minuteAgo: '1 minute ago',
  S.minutesAgo: '{n} minutes ago',
  S.hourAgo: '1 hour ago',
  S.hoursAgo: '{n} hours ago',
  S.staleTitle: 'Not updated since {time} · retrying',
  S.staleCachedTitle: 'Showing data saved at {time} · updating',
  S.staleNetwork: 'Cannot reach MacPool right now. You can still connect with '
      'the saved connection details.',
  S.staleService: 'MacPool is temporarily unavailable. You can still connect '
      'with the saved connection details.',
  S.staleOther: 'The machine list could not be read. You can still connect '
      'with the saved connection details.',
  S.loadingMachines: 'Loading machines',
  S.emptyTitle: 'No machines yet',
  S.emptyBody: 'Choose a plan to rent your first Mac',
  S.choosePlan: 'Choose a plan',
  S.errorTitle: 'Machines could not be loaded',
  S.errorNetwork: 'Check your network connection. Retrying automatically.',
  S.errorService: 'MacPool is temporarily unavailable. Retrying automatically.',
  S.errorOther:
      'Retrying automatically. If this keeps happening, contact support.',
  S.retryNow: 'Retry',
  S.historyHeading: 'Ended',
  S.badgeActive: 'Active',
  S.badgeExpiring: 'Expiring soon',
  S.badgeGrace: 'Grace period',
  S.badgeQueued: 'In queue',
  S.badgeProvisioning: 'Setting up',
  S.badgeReinstalling: 'Reinstalling',
  S.badgeReconfiguring: 'Reconfiguring',
  S.badgeMoving: 'With support',
  S.badgeOnHold: 'On hold',
  S.badgeEnding: 'Ending',
  S.badgeEnded: 'Ended',
  S.badgeCancelled: 'Cancelled',
  S.badgeRefundPending: 'Refund pending',
  S.badgeUnknown: 'Other status',
  S.presenceOnline: 'Online',
  S.presenceMaybeOffline: 'May be offline',
  S.presenceUnknown: 'No signal yet',
  S.expiresOn: 'Expires {date}',
  S.expiresAt: 'Expires {date} at {time}',
  S.graceEndsAt: 'Grace period ends {date} at {time}',
  S.endsAt: 'Ends {date} at {time}',
  S.endedOn: 'Ended {date}',
  S.queuedFact: 'Paid. Waiting for a free machine.',
  S.provisioningFact: 'Preparing your machine. This list updates on its own.',
  S.lastSeen: 'Last seen {ago}',
  S.holdFact: 'This machine is disabled. Support will contact you.',
  S.movingFact: 'Support is working on this machine. You can’t connect for now.',
  S.reinstallingFact: 'Installing the system. You can’t connect for now.',
  S.reconfiguringFact: 'Updating the configuration. You can’t connect for now.',
  S.noAccessFact:
      'Connection details aren’t available yet. The list updates on its own.',
  S.unknownFact: 'This machine’s status can’t be shown here. Check it on the '
      'web.',
  S.cancelledFact: 'This order was cancelled',
  S.refundFact: 'Cancelled. The refund is being processed.',
  S.accelerated: 'Accelerated',
  S.notAccelerated: 'Not accelerated',
  S.remaining: 'Remaining',
  S.usedOfTotal: '{used} used of {total}',
  S.trafficLow: 'Acceleration data running low',
  S.trafficExhausted: 'Acceleration data used up',
  S.trafficNone: 'No acceleration data yet',
  S.accelOffHint: 'Turn on acceleration to connect with MacPool Remote',
  S.noAccelHint:
      'No accelerated route for this machine. MacPool Remote can’t connect.',
  S.switchingOnHint:
      'Switching to the accelerated route. You can connect in a minute or two.',
  S.switchingOffHint: 'Switching back to the standard route',
  S.accelerationLabel: 'Acceleration',
  S.turningOn: 'Turning acceleration on…',
  S.turningOff: 'Turning acceleration off…',
  S.switchTimedOut: 'This is taking longer than usual. MacPool keeps trying.',
  S.accelUnavailableNow: 'Acceleration can’t be changed right now',
  S.accelStale: 'Acceleration can be changed once MacPool can be reached',
  S.accelErrorAlreadyOn: 'Acceleration is already on',
  S.accelErrorNotOn: 'Acceleration is already off',
  S.accelErrorUnavailable: 'Acceleration isn’t available for this machine now',
  S.accelErrorNotInService:
      'The machine is not in service, so acceleration can’t be changed',
  S.accelErrorOnHold: 'On hold, so acceleration can’t be changed',
  S.accelErrorEnding: 'This order is ending, so acceleration can’t be changed',
  S.accelErrorMoving:
      'Support is working on this machine, so acceleration can’t be changed',
  S.accelErrorSuspended:
      'Your account is suspended, so acceleration can’t be changed',
  S.accelErrorNoSuchOrder:
      'This machine could not be found. The list has been refreshed.',
  S.accelErrorNetwork: 'Cannot reach MacPool. Try again in a moment.',
  S.accelErrorService:
      'MacPool is temporarily unavailable. Try again in a moment.',
  S.accelErrorOther: 'Acceleration could not be changed. Try again in a moment.',
  S.connect: 'Connect',
  S.useOtherTool: 'Use another tool',
  S.otherToolsUu: 'You can connect with UU Remote',
  S.otherToolsUuRustDesk: 'You can connect with UU Remote or RustDesk',
  S.buyTraffic: 'Buy more data',
  S.viewDetails: 'View details',
};

/// The texts of one language.
@immutable
class MacPoolStrings {
  const MacPoolStrings(this.language);

  final MacPoolLanguage language;

  bool get isZh => language == MacPoolLanguage.zh;

  /// The table of [language]; for tests.
  static Map<S, String> tableOf(MacPoolLanguage language) =>
      language == MacPoolLanguage.zh ? _zh : _en;

  /// The text for [key]. Falls back to English, then to the key's name.
  String operator [](S key) => tableOf(language)[key] ?? _en[key] ?? key.name;

  /// The text for [key] with its `{name}` placeholders filled from [args].
  String f(S key, Map<String, Object> args) {
    var text = this[key];
    args.forEach((name, value) {
      text = text.replaceAll('{$name}', '$value');
    });
    return text;
  }

  static MacPoolStrings of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<MacPoolStringsScope>()
          ?.strings ??
      const MacPoolStrings(MacPoolLanguage.en);

  @override
  bool operator ==(Object other) =>
      other is MacPoolStrings && other.language == language;

  @override
  int get hashCode => language.hashCode;
}

/// Provides [MacPoolStrings] to the subtree.
class MacPoolStringsScope extends InheritedWidget {
  const MacPoolStringsScope(
      {super.key, required this.strings, required super.child});

  final MacPoolStrings strings;

  @override
  bool updateShouldNotify(MacPoolStringsScope oldWidget) =>
      oldWidget.strings != strings;
}

extension MacPoolStringsContext on BuildContext {
  MacPoolStrings get s => MacPoolStrings.of(this);
}
