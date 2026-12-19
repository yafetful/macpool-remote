import 'package:flutter/material.dart';

// Design tokens of MacPool Remote (colours light and dark, radii, type
// scale, spacing, durations), with the values of the design's token sheet.

/// The colours of one brightness. Exposed as a [ThemeExtension]; read it
/// with `MacPoolTokens.of(context)`.
@immutable
class MacPoolTokens extends ThemeExtension<MacPoolTokens> {
  const MacPoolTokens({
    required this.brightness,
    required this.page,
    required this.surface,
    required this.raise,
    required this.muted,
    required this.field,
    required this.fill,
    required this.fillStrong,
    required this.hover,
    required this.thumb,
    required this.text,
    required this.textSecondary,
    required this.textTertiary,
    required this.line,
    required this.lineStrong,
    required this.separator,
    required this.accent,
    required this.accentFill,
    required this.accentHover,
    required this.accentActive,
    required this.accentSoft,
    required this.onAccent,
    required this.success,
    required this.successSoft,
    required this.info,
    required this.infoSoft,
    required this.warning,
    required this.warningSoft,
    required this.danger,
    required this.dangerSoft,
    required this.dangerFill,
    required this.dangerFillHover,
    required this.glass,
    required this.popover,
    required this.overlay,
    required this.toast,
    required this.onToast,
    required this.stage,
    required this.desk,
    required this.rail,
    required this.frame,
    required this.machineTop,
    required this.machineEdge,
    required this.machineFace,
    required this.machineLight,
    required this.machineSide,
    required this.machinePort,
    required this.switchOff,
    required this.device,
    required this.logoText,
    required this.elevPopover,
    required this.elevDialog,
    required this.elevThumb,
  });

  final Brightness brightness;
  final Color page;
  final Color surface;
  final Color raise;
  final Color muted;
  final Color field;
  final Color fill;
  final Color fillStrong;
  final Color hover;
  final Color thumb;
  final Color text;
  final Color textSecondary;
  final Color textTertiary;
  final Color line;
  final Color lineStrong;
  final Color separator;
  final Color accent;
  final Color accentFill;
  final Color accentHover;
  final Color accentActive;
  final Color accentSoft;
  final Color onAccent;
  final Color success;
  final Color successSoft;
  final Color info;
  final Color infoSoft;
  final Color warning;
  final Color warningSoft;
  final Color danger;
  final Color dangerSoft;
  final Color dangerFill;
  final Color dangerFillHover;
  final Color glass;
  final Color popover;
  final Color overlay;
  final Color toast;
  final Color onToast;
  final Color stage;
  final Color desk;
  final Color rail;
  final Color frame;
  final Color machineTop;
  final Color machineEdge;
  final Color machineFace;
  final Color machineLight;
  final Color machineSide;
  final Color machinePort;

  /// The track of a switch that is off (`--color-switch`).
  final Color switchOff;
  final Color device;

  /// The word mark's text colour (from the two logo files).
  final Color logoText;

  final List<BoxShadow> elevPopover;
  final List<BoxShadow> elevDialog;
  final List<BoxShadow> elevThumb;

  static const white = Color(0xFFFFFFFF);
  static const black = Color(0xFF000000);

  /// The logo mark's colours (the same in both themes).
  static const brandBlue = Color(0xFF3D4FD6);

  /// `--color-soft-edge`: the accent at 24 % over transparent.
  Color get softEdge => accent.withOpacity(0.24);

  bool get isDark => brightness == Brightness.dark;

  static const light = MacPoolTokens(
    brightness: Brightness.light,
    page: Color(0xFFFFFFFF),
    surface: Color(0xFFF4F5F8),
    raise: Color(0xFFFFFFFF),
    muted: Color(0xFFE8E9EE),
    field: Color(0xFFFFFFFF),
    fill: Color.fromRGBO(116, 118, 134, 0.13),
    fillStrong: Color.fromRGBO(116, 118, 134, 0.22),
    hover: Color.fromRGBO(20, 22, 40, 0.045),
    thumb: Color(0xFFFFFFFF),
    text: Color(0xFF1A1B21),
    textSecondary: Color(0xFF5F616B),
    textTertiary: Color(0xFF7F818B),
    line: Color(0xFFD5D7DE),
    lineStrong: Color(0xFF80828C),
    separator: Color.fromRGBO(20, 22, 40, 0.09),
    accent: Color(0xFF3D4FD6),
    accentFill: Color(0xFF3D4FD6),
    accentHover: Color(0xFF3343C4),
    accentActive: Color(0xFF2A38A8),
    accentSoft: Color(0xFFEEF0FD),
    onAccent: Color(0xFFFFFFFF),
    success: Color(0xFF156F31),
    successSoft: Color(0xFFE8F4EC),
    info: Color(0xFF0B66A6),
    infoSoft: Color(0xFFE6F1F9),
    warning: Color(0xFF9A5B00),
    warningSoft: Color(0xFFFBF1E1),
    danger: Color(0xFFC9271D),
    dangerSoft: Color(0xFFFCECEB),
    dangerFill: Color(0xFFC9271D),
    dangerFillHover: Color(0xFFAD2018),
    glass: Color.fromRGBO(255, 255, 255, 0.74),
    popover: Color.fromRGBO(255, 255, 255, 0.88),
    overlay: Color.fromRGBO(16, 17, 24, 0.3),
    toast: Color(0xFF1E1F25),
    onToast: Color(0xFFF2F3F6),
    stage: Color(0xFFF4F5F8),
    desk: Color(0xFFE7E9EF),
    rail: Color(0xFFF7F8FB),
    frame: Color(0xFFC9CCD5),
    machineTop: Color(0xFFFAFAFC),
    machineEdge: Color(0xFFD7D9DF),
    machineFace: Color(0xFFC0C2CA),
    machineLight: Color(0xFFF1F2F6),
    machineSide: Color(0xFF999DA8),
    machinePort: Color(0xFF292A30),
    switchOff: Color(0xFF797B86),
    device: Color(0xFF272930),
    logoText: Color(0xFF1D1D1F),
    elevPopover: [
      BoxShadow(
          color: Color.fromRGBO(20, 22, 40, 0.07),
          spreadRadius: 1,
          blurRadius: 0),
      BoxShadow(
          color: Color.fromRGBO(20, 22, 40, 0.14),
          offset: Offset(0, 16),
          blurRadius: 44),
      BoxShadow(
          color: Color.fromRGBO(20, 22, 40, 0.06),
          offset: Offset(0, 2),
          blurRadius: 6),
    ],
    elevDialog: [
      BoxShadow(
          color: Color.fromRGBO(20, 22, 40, 0.07),
          spreadRadius: 1,
          blurRadius: 0),
      BoxShadow(
          color: Color.fromRGBO(20, 22, 40, 0.2),
          offset: Offset(0, 24),
          blurRadius: 64),
    ],
    elevThumb: [
      BoxShadow(
          color: Color.fromRGBO(20, 22, 40, 0.14),
          offset: Offset(0, 1),
          blurRadius: 3),
      BoxShadow(
          color: Color.fromRGBO(20, 22, 40, 0.05), spreadRadius: 0.5),
    ],
  );

  static const dark = MacPoolTokens(
    brightness: Brightness.dark,
    page: Color(0xFF09090C),
    surface: Color(0xFF16171C),
    raise: Color(0xFF202127),
    muted: Color(0xFF2B2C33),
    field: Color(0xFF1B1C21),
    fill: Color.fromRGBO(128, 130, 146, 0.24),
    fillStrong: Color.fromRGBO(128, 130, 146, 0.34),
    hover: Color.fromRGBO(255, 255, 255, 0.065),
    thumb: Color(0xFF5A5C66),
    text: Color(0xFFF2F3F6),
    textSecondary: Color(0xFFA4A6B0),
    textTertiary: Color(0xFF80828C),
    line: Color(0xFF33343C),
    lineStrong: Color(0xFF82848F),
    separator: Color.fromRGBO(255, 255, 255, 0.1),
    accent: Color(0xFF8B98FF),
    accentFill: Color(0xFF4A5CE6),
    accentHover: Color(0xFF5163EA),
    accentActive: Color(0xFF3F50D4),
    accentSoft: Color(0xFF1F2240),
    onAccent: Color(0xFFFFFFFF),
    success: Color(0xFF3FCF6B),
    successSoft: Color(0xFF12301C),
    info: Color(0xFF5AB4FF),
    infoSoft: Color(0xFF0F2A40),
    warning: Color(0xFFFFB340),
    warningSoft: Color(0xFF33250D),
    danger: Color(0xFFFF6B63),
    dangerSoft: Color(0xFF3A1716),
    dangerFill: Color(0xFFD43A30),
    dangerFillHover: Color(0xFFE2463C),
    glass: Color.fromRGBO(18, 18, 22, 0.72),
    popover: Color.fromRGBO(38, 39, 45, 0.88),
    overlay: Color.fromRGBO(0, 0, 0, 0.6),
    toast: Color(0xFFF2F3F6),
    onToast: Color(0xFF1A1B21),
    stage: Color(0xFF09090C),
    desk: Color(0xFF040406),
    rail: Color(0xFF111216),
    frame: Color(0xFF34353E),
    machineTop: Color(0xFFD0D1D7),
    machineEdge: Color(0xFF92949F),
    machineFace: Color(0xFF8F929C),
    machineLight: Color(0xFFCBCCD5),
    machineSide: Color(0xFF656977),
    machinePort: Color(0xFF292A30),
    switchOff: Color(0xFF777986),
    device: Color(0xFF454752),
    logoText: Color(0xFFFFFFFF),
    elevPopover: [
      BoxShadow(
          color: Color.fromRGBO(255, 255, 255, 0.1),
          spreadRadius: 1,
          blurRadius: 0),
      BoxShadow(
          color: Color.fromRGBO(0, 0, 0, 0.55),
          offset: Offset(0, 16),
          blurRadius: 44),
      BoxShadow(
          color: Color.fromRGBO(0, 0, 0, 0.3),
          offset: Offset(0, 2),
          blurRadius: 6),
    ],
    elevDialog: [
      BoxShadow(
          color: Color.fromRGBO(255, 255, 255, 0.1),
          spreadRadius: 1,
          blurRadius: 0),
      BoxShadow(
          color: Color.fromRGBO(0, 0, 0, 0.6),
          offset: Offset(0, 24),
          blurRadius: 64),
    ],
    elevThumb: [
      BoxShadow(
          color: Color.fromRGBO(0, 0, 0, 0.32),
          offset: Offset(0, 1),
          blurRadius: 3),
      BoxShadow(color: Color.fromRGBO(0, 0, 0, 0.2), spreadRadius: 0.5),
    ],
  );

  static MacPoolTokens of(BuildContext context) =>
      Theme.of(context).extension<MacPoolTokens>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  @override
  MacPoolTokens copyWith() => this;

  @override
  MacPoolTokens lerp(MacPoolTokens? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

/// Sizes that do not depend on the brightness.
abstract final class MacPoolMetrics {
  // Radii (`--radius-*`; 1rem = 16px).
  static const radiusXs = 8.0;
  static const radiusSm = 12.0;
  static const radiusMd = 16.0;
  static const radiusLg = 20.0;
  static const radiusXl = 24.0;
  static const radius2xl = 28.0;
  static const radius3xl = 36.0;
  static const radiusFull = 999.0;

  // Spacing (`--s4` ... `--s160`).
  static const s4 = 4.0;
  static const s8 = 8.0;
  static const s12 = 12.0;
  static const s16 = 16.0;
  static const s20 = 20.0;
  static const s24 = 24.0;
  static const s28 = 28.0;
  static const s32 = 32.0;
  static const s36 = 36.0;
  static const s40 = 40.0;
  static const s44 = 44.0;
  static const s48 = 48.0;
  static const s56 = 56.0;
  static const s64 = 64.0;
  static const s72 = 72.0;
  static const s76 = 76.0;
  static const s108 = 108.0;
  static const s144 = 144.0;

  // Type scale (`--text-*`).
  static const textPosition = 48.0;
  static const textCatalogue = 30.0;
  static const textTitle1 = 26.0;
  static const textTitle3 = 20.0;
  static const textHeadline = 16.0;
  static const textBody = 15.0;
  static const textCallout = 14.0;
  static const textFootnote = 13.0;
  static const textCaption = 12.0;

  // Line heights (`--leading-*`).
  static const leadingText = 1.65;
  static const leadingSmall = 1.6;
  static const leadingHeading = 1.35;
  static const leadingTitle = 1.25;

  static const weightNormal = FontWeight.w400;
  static const weightSemibold = FontWeight.w600;

  // Motion (`--duration-*`, `--ease-*`).
  static const duration1 = Duration(milliseconds: 120);
  static const duration2 = Duration(milliseconds: 200);
  static const duration3 = Duration(milliseconds: 300);
  static const easeStandard = Cubic(0.2, 0, 0, 1);
  static const easeOut = Cubic(0.16, 1, 0.3, 1);
  static const easeIn = Cubic(0.4, 0, 1, 1);

  /// The sidebar, and the sidebar collapsed to icons.
  static const railWidth = 192.0;
  static const railCollapsedWidth = 76.0;

  /// The window is narrower than this: the sidebar collapses.
  static const collapseRailBelow = 1000.0;

  /// The content area is narrower than this: one column of cards.
  static const oneColumnBelow = 660.0;

  /// The design's desktop window.
  static const designWindow = Size(1100, 720);
}

/// Font families. The defaults use the platform's own fonts; tests and
/// screenshots pass loaded font files instead.
@immutable
class MacPoolFonts {
  const MacPoolFonts({
    this.sans,
    this.sansFallback = kSansFallback,
    this.mono = 'Menlo',
    this.monoFallback = kMonoFallback,
  });

  /// Null: the platform's default UI font (San Francisco on macOS, Segoe UI
  /// on Windows), as Flutter picks it.
  final String? sans;
  final List<String> sansFallback;
  final String mono;
  final List<String> monoFallback;

  /// The CJK part of the design's font stack (`--font-sans-local`).
  static const kSansFallback = [
    'PingFang SC',
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'Noto Sans CJK SC',
    'Source Han Sans SC',
  ];

  static const kMonoFallback = [
    'SF Mono',
    'Consolas',
    'Cascadia Mono',
    'Liberation Mono',
    'DejaVu Sans Mono',
    'monospace',
    ...kSansFallback,
  ];
}

/// Text styles of the design, coloured for [MacPoolTokens].
@immutable
class MacPoolText {
  const MacPoolText(this.tokens, this.fonts);

  final MacPoolTokens tokens;
  final MacPoolFonts fonts;

  TextStyle _base(double size, double height,
          {FontWeight weight = MacPoolMetrics.weightNormal, Color? color}) =>
      TextStyle(
        inherit: false,
        fontFamily: fonts.sans,
        fontFamilyFallback: fonts.sansFallback,
        fontSize: size,
        height: height,
        leadingDistribution: TextLeadingDistribution.even,
        fontWeight: weight,
        color: color ?? tokens.text,
        fontFeatures: const [FontFeature.tabularFigures()],
        textBaseline: TextBaseline.alphabetic,
        decoration: TextDecoration.none,
      );

  /// `h1`: 26px semibold.
  TextStyle get title1 => _base(
      MacPoolMetrics.textTitle1, MacPoolMetrics.leadingTitle,
      weight: MacPoolMetrics.weightSemibold);

  /// `h2`: 20px semibold.
  TextStyle get title3 => _base(
      MacPoolMetrics.textTitle3, MacPoolMetrics.leadingHeading,
      weight: MacPoolMetrics.weightSemibold);

  /// `h3`, machine names: 16px semibold.
  TextStyle get headline => _base(
      MacPoolMetrics.textHeadline, MacPoolMetrics.leadingHeading,
      weight: MacPoolMetrics.weightSemibold);

  TextStyle get body =>
      _base(MacPoolMetrics.textBody, MacPoolMetrics.leadingText);

  TextStyle get callout =>
      _base(MacPoolMetrics.textCallout, MacPoolMetrics.leadingText);

  /// `.sub`, `.smalltext`: 13px secondary.
  TextStyle get footnote => _base(
      MacPoolMetrics.textFootnote, MacPoolMetrics.leadingSmall,
      color: tokens.textSecondary);

  TextStyle get caption => _base(
      MacPoolMetrics.textCaption, MacPoolMetrics.leadingSmall,
      color: tokens.textSecondary);

  /// Buttons: 14px semibold, line height 1.35.
  TextStyle get button => _base(MacPoolMetrics.textCallout, 1.35,
      weight: MacPoolMetrics.weightSemibold);

  /// `code`, `.mono`.
  TextStyle mono(double size, {Color? color, FontWeight? weight}) =>
      _base(size, MacPoolMetrics.leadingSmall,
              color: color, weight: weight ?? MacPoolMetrics.weightNormal)
          .copyWith(
              fontFamily: fonts.mono, fontFamilyFallback: fonts.monoFallback);
}

/// Carries the [MacPoolFonts] chosen for this subtree.
class MacPoolFontScope extends InheritedWidget {
  const MacPoolFontScope({super.key, required this.fonts, required super.child});

  final MacPoolFonts fonts;

  static MacPoolFonts of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MacPoolFontScope>()?.fonts ??
      const MacPoolFonts();

  @override
  bool updateShouldNotify(MacPoolFontScope oldWidget) =>
      oldWidget.fonts != fonts;
}

/// Shorthands for widgets of this UI.
extension MacPoolThemeContext on BuildContext {
  MacPoolTokens get mp => MacPoolTokens.of(this);
  MacPoolText get mpText => MacPoolText(mp, MacPoolFontScope.of(this));
}

/// Builds the [ThemeData] for [brightness] from the tokens.
ThemeData macPoolThemeData(Brightness brightness,
    {MacPoolFonts fonts = const MacPoolFonts()}) {
  final t =
      brightness == Brightness.dark ? MacPoolTokens.dark : MacPoolTokens.light;
  final text = MacPoolText(t, fonts);
  final scheme = ColorScheme(
    brightness: brightness,
    primary: t.accentFill,
    onPrimary: t.onAccent,
    secondary: t.accent,
    onSecondary: t.onAccent,
    error: t.danger,
    onError: t.onAccent,
    surface: t.page,
    onSurface: t.text,
  );
  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: t.page,
    canvasColor: t.page,
    dividerColor: t.separator,
    fontFamily: fonts.sans,
    fontFamilyFallback: fonts.sansFallback,
    splashFactory: NoSplash.splashFactory,
    hoverColor: t.hover,
    highlightColor: Colors.transparent,
    focusColor: t.accentSoft,
    extensions: [t],
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      fontFamily: fonts.sans,
      fontFamilyFallback: fonts.sansFallback,
      bodyColor: t.text,
      displayColor: t.text,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: t.toast,
        borderRadius: BorderRadius.circular(MacPoolMetrics.radiusXs),
      ),
      textStyle: text.caption.copyWith(color: t.onToast),
      waitDuration: const Duration(milliseconds: 500),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: t.raise,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MacPoolMetrics.radiusMd)),
      textStyle: text.callout,
    ),
  );
}
