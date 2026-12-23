import 'package:arcane_ui/arcane_ui.dart';

final double studioRadius = studioTheme.radius;

const ArcaneTheme _studio = ArcaneTheme.studio;

/// The Studio family of Arcane UI with the 28 px rows of a desktop editor.
final ArcaneTheme studioTheme = ArcaneTheme(
  _studio.name,
  columns: _studio.columns,
  surfaceStyle: _studio.surfaceStyle,
  colors: _studio.colors,
  darkColors: _studio.darkColors,
  fonts: _studio.fonts,
  radii: _studio.radii,
  controls: _studio.controls,
  motion: _studio.motion,
  gap: _studio.gap,
  bodySize: _studio.bodySize,
  headingSize: _studio.headingSize,
  targetSize: 28,
);

/// One object per brightness. A new theme object rebuilds every widget on
/// screen, also when its values are the same.
final ArcaneTheme _light = studioTheme.preferences();
final ArcaneTheme _dark = studioTheme.preferences(dark: true);

class StudioColors {
  final bool dark;
  const StudioColors(this.dark);
  ArcaneTheme get theme => dark ? _dark : _light;
  Palette get palette => theme.colors;
  ThemePalette get _roles => palette.roles!;
  Color get editor => Color(palette.background);
  Color get panel => Color(palette.surface);
  Color get navigation => Color(_roles.backgroundSecondary);
  Color get ink => Color(palette.ink);
  Color get muted => Color(palette.muted);
  Color get accent => Color(palette.accent);
  Color get border => Color(_roles.border);
  Color get inset => Color(dark ? 0xff202125 : 0xfffafbfc);
  Color get stripe => Color(_roles.backgroundTertiary);
  Color propertyBackground(int depth, bool odd) {
    if (depth == 0) return odd ? stripe : editor;
    final tones = dark
        ? const [
            0xff202329,
            0xff24292f,
            0xff232931,
            0xff292f38,
            0xff272e3a,
            0xff2c3542,
          ]
        : const [
            0xfff1f5fa,
            0xffeaf0f6,
            0xffe6edf6,
            0xffe0e8f3,
            0xffdce6f2,
            0xffd5e1ef,
          ];
    return Color(tones[(depth - 1).clamp(0, 2) * 2 + (odd ? 1 : 0)]);
  }

  Color get divider => Color(dark ? 0xff383b3f : 0xffdfe3e9);
  Color get selected => Color(_roles.primaryContainer);
  Color get toggle => Color(_roles.secondary);
  Color get pressed => Color(dark ? 0xff243c7d : 0xff1e4fa8);
  Color get hover => Color(_roles.accent);
  Color get problem => Color(_roles.destructive);
  Color get warning => Color(_roles.warning);
  Color get link => Color(_roles.info);
}
