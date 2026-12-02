// Design tokens carried over from the PWA (kalachakra/src/styles.css): a calm green accent for the good, a warm
// terracotta for the pleasant, one hue per sheath. Identity is never by colour alone: every coloured mark also has a
// label or an icon.
import 'package:material_ui/material_ui.dart';

import '../domain/models.dart';

@immutable
class KColors extends ThemeExtension<KColors> {
  const KColors({required this.kosha, required this.good, required this.pleasant, required this.sustain, required this.untracked});

  final Map<Kosha, Color> kosha;
  final Color good;
  final Color pleasant;
  final Color sustain;
  final Color untracked;

  Color quality(TimeQuality q) => switch (q) {
    TimeQuality.shreyas => good,
    TimeQuality.preyas => pleasant,
    TimeQuality.sustain => sustain,
  };

  static const light = KColors(
    kosha: {
      Kosha.anna: Color(0xFFC49400),
      Kosha.prana: Color(0xFFE04E4E),
      Kosha.manas: Color(0xFF9887EF),
      Kosha.vijnana: Color(0xFF00A888),
      Kosha.ananda: Color(0xFF338CED),
    },
    good: Color(0xFF2A6A54),
    pleasant: Color(0xFFB4532D),
    sustain: Color(0xFF7D8580),
    untracked: Color(0x332A2E2C),
  );
  static const dark = KColors(
    kosha: {
      Kosha.anna: Color(0xFFF2A600),
      Kosha.prana: Color(0xFFEC4647),
      Kosha.manas: Color(0xFF8D7BF0),
      Kosha.vijnana: Color(0xFF00B894),
      Kosha.ananda: Color(0xFF3D8FE8),
    },
    good: Color(0xFF7FC4A8),
    pleasant: Color(0xFFE8936F),
    sustain: Color(0xFF8E9690),
    untracked: Color(0x33E6ECE8),
  );

  @override
  KColors copyWith() => this;

  @override
  KColors lerp(KColors? other, double t) {
    if (other == null) return this;
    return KColors(
      kosha: {for (final k in Kosha.values) k: Color.lerp(kosha[k], other.kosha[k], t)!},
      good: Color.lerp(good, other.good, t)!,
      pleasant: Color.lerp(pleasant, other.pleasant, t)!,
      sustain: Color.lerp(sustain, other.sustain, t)!,
      untracked: Color.lerp(untracked, other.untracked, t)!,
    );
  }
}

extension KTheme on BuildContext {
  KColors get k => Theme.of(this).extension<KColors>()!;
  ColorScheme get cs => Theme.of(this).colorScheme;
  TextTheme get tt => Theme.of(this).textTheme;
}

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final k = dark ? KColors.dark : KColors.light;
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF2A6A54),
    brightness: b,
    primary: k.good,
    onPrimary: dark ? const Color(0xFF06130E) : const Color(0xFFF4F9F6),
    tertiary: k.pleasant,
    surface: dark ? const Color(0xFF0E110F) : const Color(0xFFF7F6F2),
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: b);
  return base.copyWith(
    scaffoldBackgroundColor: dark ? const Color(0xFF0A0C0B) : const Color(0xFFF3F2EE),
    extensions: [k],
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? const Color(0xFF0A0C0B) : const Color(0xFFF3F2EE),
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600, color: scheme.onSurface),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999))),
    bottomSheetTheme: const BottomSheetThemeData(
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    ),
    listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.symmetric(horizontal: 16)),
    navigationBarTheme: NavigationBarThemeData(indicatorColor: scheme.primary.withValues(alpha: 0.18), height: 68),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
