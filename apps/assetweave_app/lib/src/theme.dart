import 'package:material_ui/material_ui.dart';

enum AwColor {
  canvas,
  chrome,
  surface,
  raised,
  line,
  controlLine,
  text,
  muted,
  subtle,
  accent,
  accentFill,
  accentInk,
  onAccent,
  focus,
  selectionFill,
  selectionInk,
  selectionEdge,
  disabledFill,
  disabledInk,
  placeholderLine,
  errorFill,
  errorInk,
  errorEdge,
  arrivalFill,
  unreviewedFill,
  unreviewedInk,
  approvedFill,
  approvedInk,
  rejectedFill,
  rejectedInk,
  undecidedFill,
  undecidedInk,
  warningEdge,
  setupWarningFill,
  setupWarningInk,
  setupWarningEdge,
  setupPassInk,
  successEdge,
  scrim,
  shadow,
}

/// The two palettes in docs/design/app-shell/tokens.json.
final class AwPalette extends ThemeExtension<AwPalette> {
  const AwPalette(this._colors);
  final Map<AwColor, Color> _colors;

  static const dark = AwPalette({
    AwColor.canvas: Color(0xff121315),
    AwColor.chrome: Color(0xff17181b),
    AwColor.surface: Color(0xff1c1d21),
    AwColor.raised: Color(0xff26282d),
    AwColor.line: Color(0xff2d2f35),
    AwColor.controlLine: Color(0xff787d87),
    AwColor.text: Color(0xffe7e8eb),
    AwColor.muted: Color(0xffa9adb5),
    AwColor.subtle: Color(0xff989da7),
    AwColor.accent: Color(0xffa3b8f2),
    AwColor.accentFill: Color(0xff242d42),
    AwColor.accentInk: Color(0xffccd8fb),
    AwColor.onAccent: Color(0xff121827),
    AwColor.focus: Color(0xffb5c7ff),
    AwColor.selectionFill: Color(0xff273046),
    AwColor.selectionInk: Color(0xffdce4fb),
    AwColor.selectionEdge: Color(0xff7189c8),
    AwColor.disabledFill: Color(0xff212226),
    AwColor.disabledInk: Color(0xff6c7079),
    AwColor.placeholderLine: Color(0xff3a3d44),
    AwColor.errorFill: Color(0xff3b2225),
    AwColor.errorInk: Color(0xfff3bab6),
    AwColor.errorEdge: Color(0xffb9585e),
    AwColor.arrivalFill: Color(0xff22324a),
    AwColor.unreviewedFill: Color(0xff2b2d32),
    AwColor.unreviewedInk: Color(0xffc6c9cf),
    AwColor.approvedFill: Color(0xff1f3628),
    AwColor.approvedInk: Color(0xffa9ddb9),
    AwColor.rejectedFill: Color(0xff3e2427),
    AwColor.rejectedInk: Color(0xfff1b7b3),
    AwColor.undecidedFill: Color(0xff3b3221),
    AwColor.undecidedInk: Color(0xffedd69d),
    AwColor.warningEdge: Color(0xffa88a47),
    AwColor.setupWarningFill: Color(0xff3b3221),
    AwColor.setupWarningInk: Color(0xffedd69d),
    AwColor.setupWarningEdge: Color(0xffa8853a),
    AwColor.setupPassInk: Color(0xffa9ddb9),
    AwColor.successEdge: Color(0xff4f8a62),
    AwColor.scrim: Color(0xa3000000),
    AwColor.shadow: Color(0x80000000),
  });

  static const light = AwPalette({
    AwColor.canvas: Color(0xffe6e7ea),
    AwColor.chrome: Color(0xfff2f3f5),
    AwColor.surface: Color(0xffffffff),
    AwColor.raised: Color(0xffeeeff2),
    AwColor.line: Color(0xffd8dadf),
    AwColor.controlLine: Color(0xff6e737d),
    AwColor.text: Color(0xff1a1b1f),
    AwColor.muted: Color(0xff4d5159),
    AwColor.subtle: Color(0xff545961),
    AwColor.accent: Color(0xff3150a6),
    AwColor.accentFill: Color(0xffe3e9f8),
    AwColor.accentInk: Color(0xff213a7e),
    AwColor.onAccent: Color(0xffffffff),
    AwColor.focus: Color(0xff3150a6),
    AwColor.selectionFill: Color(0xffe2e8f7),
    AwColor.selectionInk: Color(0xff1e336d),
    AwColor.selectionEdge: Color(0xff5a74b7),
    AwColor.disabledFill: Color(0xffecedf0),
    AwColor.disabledInk: Color(0xff9a9ea6),
    AwColor.placeholderLine: Color(0xffc4c7ce),
    AwColor.errorFill: Color(0xfffbe5e3),
    AwColor.errorInk: Color(0xff8b2922),
    AwColor.errorEdge: Color(0xffc4534b),
    AwColor.arrivalFill: Color(0xffdce6fb),
    AwColor.unreviewedFill: Color(0xffe5e7eb),
    AwColor.unreviewedInk: Color(0xff3d424a),
    AwColor.approvedFill: Color(0xffdbefe1),
    AwColor.approvedInk: Color(0xff1c5832),
    AwColor.rejectedFill: Color(0xfff8e0dd),
    AwColor.rejectedInk: Color(0xff892b24),
    AwColor.undecidedFill: Color(0xfff4eacf),
    AwColor.undecidedInk: Color(0xff694b10),
    AwColor.warningEdge: Color(0xff9a7623),
    AwColor.setupWarningFill: Color(0xfff4eacf),
    AwColor.setupWarningInk: Color(0xff694b10),
    AwColor.setupWarningEdge: Color(0xffa87b1e),
    AwColor.setupPassInk: Color(0xff1c5832),
    AwColor.successEdge: Color(0xff4e9a68),
    AwColor.scrim: Color(0x521a1b1f),
    AwColor.shadow: Color(0x291a1b1f),
  });

  static AwPalette of(BuildContext context) =>
      Theme.of(context).extension<AwPalette>()!;
  Color operator [](AwColor role) => _colors[role]!;

  @override
  AwPalette copyWith({Map<AwColor, Color>? colors}) =>
      colors == null ? this : AwPalette(colors);

  @override
  AwPalette lerp(AwPalette? other, double t) {
    if (other == null || t == 0) return this;
    if (t == 1) return other;
    return AwPalette({
      for (final role in AwColor.values)
        role: Color.lerp(this[role], other[role], t)!,
    });
  }
}

const awCaption = TextStyle(fontSize: 12, height: 16 / 12);
const awMono = TextStyle(
  fontFamily: 'Cascadia Mono',
  fontFamilyFallback: ['Consolas', 'monospace'],
  fontSize: 12,
  height: 16 / 12,
);

ThemeData workbenchTheme(Brightness brightness) {
  final colors = brightness == Brightness.dark
      ? AwPalette.dark
      : AwPalette.light;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: colors[AwColor.accent],
    onPrimary: colors[AwColor.onAccent],
    primaryContainer: colors[AwColor.accentFill],
    onPrimaryContainer: colors[AwColor.accentInk],
    secondary: colors[AwColor.accent],
    onSecondary: colors[AwColor.onAccent],
    surface: colors[AwColor.surface],
    onSurface: colors[AwColor.text],
    surfaceContainerLowest: colors[AwColor.canvas],
    surfaceContainerLow: colors[AwColor.chrome],
    surfaceContainerHigh: colors[AwColor.raised],
    onSurfaceVariant: colors[AwColor.muted],
    outline: colors[AwColor.controlLine],
    outlineVariant: colors[AwColor.line],
    error: colors[AwColor.errorEdge],
    onError: colors[AwColor.onAccent],
    errorContainer: colors[AwColor.errorFill],
    onErrorContainer: colors[AwColor.errorInk],
    scrim: colors[AwColor.scrim],
    shadow: colors[AwColor.shadow],
  );
  const weight = FontWeight.w600;
  const display = 'Segoe UI Variable Display';
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: colors[AwColor.surface],
    fontFamily: 'Segoe UI Variable Text',
    fontFamilyFallback: const ['Segoe UI'],
    textTheme: const TextTheme(
      bodyMedium: TextStyle(fontSize: 14, height: 20 / 14),
      bodySmall: TextStyle(fontSize: 13, height: 18 / 13),
      labelLarge: TextStyle(fontSize: 14, height: 20 / 14, fontWeight: weight),
      labelSmall: TextStyle(
        fontSize: 12,
        height: 16 / 12,
        fontWeight: weight,
        letterSpacing: .2,
      ),
      titleSmall: TextStyle(fontSize: 16, height: 22 / 16, fontWeight: weight),
      titleLarge: TextStyle(
        fontSize: 20,
        height: 26 / 20,
        fontWeight: weight,
        fontFamily: display,
        letterSpacing: -.1,
      ),
      headlineSmall: TextStyle(
        fontSize: 24,
        height: 30 / 24,
        fontWeight: weight,
        fontFamily: display,
        letterSpacing: -.3,
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: colors[AwColor.accent],
      selectionColor: colors[AwColor.selectionFill],
      selectionHandleColor: colors[AwColor.accent],
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(colors[AwColor.placeholderLine]),
      thickness: const WidgetStatePropertyAll(5),
    ),
    extensions: [colors],
  );
}
