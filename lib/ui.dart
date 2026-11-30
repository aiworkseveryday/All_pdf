import 'package:flutter/material.dart';

/// Bright, playful palette. Every colour has a darker "edge" used for the chunky 3D bottom.
class Duo {
  static const green = Color(0xFF58CC02);
  static const greenEdge = Color(0xFF46A302);
  static const blue = Color(0xFF1CB0F6);
  static const blueEdge = Color(0xFF1899D6);
  static const red = Color(0xFFFF4B4B);
  static const redEdge = Color(0xFFEA2B2B);
  static const orange = Color(0xFFFF9600);
  static const orangeEdge = Color(0xFFE08600);
  static const yellow = Color(0xFFFFC800);
  static const yellowEdge = Color(0xFFE5B400);
  static const purple = Color(0xFFCE82FF);
  static const purpleEdge = Color(0xFFA568CC);
  static const grey = Color(0xFFAFAFAF);
  static const greyEdge = Color(0xFF8F8F8F);

  static const font = 'Nunito';

  static Color edgeOf(Color c) => Color.lerp(c, Colors.black, 0.18)!;
}

/// Surface colours that differ between light and dark.
class DuoSurface {
  const DuoSurface._(this.bg, this.surface, this.alt, this.border, this.text, this.muted, this.greenSoft);
  final Color bg, surface, alt, border, text, muted, greenSoft;

  static const light = DuoSurface._(
    Color(0xFFFFFFFF),
    Color(0xFFFFFFFF),
    Color(0xFFF7F7F7),
    Color(0xFFE5E5E5),
    Color(0xFF3C3C3C),
    Color(0xFF777777),
    Color(0xFFD7FFB8),
  );
  static const dark = DuoSurface._(
    Color(0xFF131F24),
    Color(0xFF131F24),
    Color(0xFF202F36),
    Color(0xFF37464F),
    Color(0xFFF1F7FB),
    Color(0xFF8FA3AD),
    Color(0xFF1E3A12),
  );

  static DuoSurface of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

ThemeData duoTheme(Brightness b) {
  final s = b == Brightness.dark ? DuoSurface.dark : DuoSurface.light;
  final scheme = ColorScheme.fromSeed(seedColor: Duo.green, brightness: b).copyWith(
    primary: Duo.green,
    onPrimary: Colors.white,
    secondary: Duo.blue,
    error: Duo.red,
    surface: s.surface,
    onSurface: s.text,
    onSurfaceVariant: s.muted,
    outline: s.border,
    outlineVariant: s.border,
    surfaceContainerLowest: s.bg,
    surfaceContainerLow: s.alt,
    surfaceContainer: s.alt,
    surfaceContainerHigh: s.alt,
    surfaceContainerHighest: s.alt,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: Duo.font, brightness: b);
  final tt = base.textTheme.apply(bodyColor: s.text, displayColor: s.text);
  final round = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
  const bold = TextStyle(fontFamily: Duo.font, fontWeight: FontWeight.w800, fontSize: 15, letterSpacing: 0.4);
  return base.copyWith(
    scaffoldBackgroundColor: s.bg,
    textTheme: tt.copyWith(
      headlineSmall: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w900),
      titleLarge: tt.titleLarge?.copyWith(fontWeight: FontWeight.w900),
      titleMedium: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800),
      bodyLarge: tt.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
      bodyMedium: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
      bodySmall: tt.bodySmall?.copyWith(fontWeight: FontWeight.w600),
      labelLarge: tt.labelLarge?.copyWith(fontWeight: FontWeight.w800),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: s.bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: s.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(fontFamily: Duo.font, fontWeight: FontWeight.w900, fontSize: 20, color: s.text),
      shape: Border(bottom: BorderSide(color: s.border, width: 2)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Duo.green,
        foregroundColor: Colors.white,
        textStyle: bold,
        shape: round,
        minimumSize: const Size(64, 46),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: Duo.blue, textStyle: bold, shape: round),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: s.surface,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: s.border,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: s.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: s.border, width: 2),
      ),
      titleTextStyle: TextStyle(fontFamily: Duo.font, fontWeight: FontWeight.w900, fontSize: 21, color: s.text),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: s.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: s.border, width: 2),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: s.alt,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: s.border, width: 2),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: s.border, width: 2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Duo.blue, width: 2),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: b == Brightness.dark ? const Color(0xFF37464F) : const Color(0xFF3C3C3C),
      contentTextStyle: const TextStyle(fontFamily: Duo.font, fontWeight: FontWeight.w700, color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: Duo.green,
      thumbColor: Duo.green,
      trackHeight: 8,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: Duo.green),
  );
}

/// The signature chunky button: solid face, darker bottom edge, presses down when tapped.
class ChunkyButton extends StatefulWidget {
  const ChunkyButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color = Duo.green,
    this.edge,
    this.foreground = Colors.white,
    this.outlined = false,
    this.height = 50,
    this.expand = false,
  });

  /// A white button with a grey border, for secondary actions.
  const ChunkyButton.secondary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.foreground = Duo.blue,
    this.height = 50,
    this.expand = false,
  })  : color = Colors.transparent,
        edge = null,
        outlined = true;

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color color;
  final Color? edge;
  final Color foreground;
  final bool outlined;
  final double height;
  final bool expand;

  @override
  State<ChunkyButton> createState() => _ChunkyButtonState();
}

class _ChunkyButtonState extends State<ChunkyButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final s = DuoSurface.of(context);
    final enabled = widget.onPressed != null;
    const depth = 4.0;
    final face = !enabled ? s.border : (widget.outlined ? s.surface : widget.color);
    final edge = !enabled
        ? s.border
        : widget.outlined
            ? s.border
            : (widget.edge ?? Duo.edgeOf(widget.color));
    final fg = !enabled ? s.muted : widget.foreground;
    final pressed = _down && enabled;
    final label = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.icon != null) ...[Icon(widget.icon, color: fg, size: 22), const SizedBox(width: 8)],
        Flexible(
          child: Text(
            widget.label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: Duo.font,
              fontWeight: FontWeight.w900,
              fontSize: 15,
              letterSpacing: 0.8,
              color: fg,
            ),
          ),
        ),
      ],
    );
    return GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapCancel: () => setState(() => _down = false),
      onTapUp: enabled ? (_) => setState(() => _down = false) : null,
      onTap: widget.onPressed,
      child: SizedBox(
        height: widget.height + depth,
        child: Stack(children: [
          Positioned.fill(
            top: depth,
            child: DecoratedBox(
              decoration: BoxDecoration(color: edge, borderRadius: BorderRadius.circular(16)),
            ),
          ),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 60),
            left: 0,
            right: 0,
            top: pressed ? depth : 0,
            height: widget.height,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              decoration: BoxDecoration(
                color: face,
                borderRadius: BorderRadius.circular(16),
                border: widget.outlined ? Border.all(color: s.border, width: 2) : null,
              ),
              alignment: Alignment.center,
              child: label,
            ),
          ),
          // Sizes the stack to the label when not expanded.
          if (!widget.expand)
            Opacity(
              opacity: 0,
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: label),
            ),
        ]),
      ),
    );
  }
}

/// A rounded card with a 2px border and a thicker bottom edge.
class ChunkyCard extends StatefulWidget {
  const ChunkyCard({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(14)});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  @override
  State<ChunkyCard> createState() => _ChunkyCardState();
}

class _ChunkyCardState extends State<ChunkyCard> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final s = DuoSurface.of(context);
    return GestureDetector(
      onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: widget.onTap == null ? null : (_) => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 60),
        margin: EdgeInsets.only(top: _down ? 2 : 0),
        padding: widget.padding,
        decoration: BoxDecoration(
          color: _down ? s.alt : s.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border(
            top: BorderSide(color: s.border, width: 2),
            left: BorderSide(color: s.border, width: 2),
            right: BorderSide(color: s.border, width: 2),
            bottom: BorderSide(color: s.border, width: _down ? 2 : 4),
          ),
        ),
        child: widget.child,
      ),
    );
  }
}

/// A coloured rounded square with an icon and a darker bottom edge.
class IconBlock extends StatelessWidget {
  const IconBlock({super.key, required this.icon, required this.color, this.size = 48});
  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(size * 0.3),
        border: Border(bottom: BorderSide(color: Duo.edgeOf(color), width: size * 0.08)),
      ),
      child: Icon(icon, color: Colors.white, size: size * 0.55),
    );
  }
}

/// A colour swatch for pickers.
class ColorDot extends StatelessWidget {
  const ColorDot({super.key, required this.color, required this.selected, required this.onTap, this.size = 32});
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = DuoSurface.of(context);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        margin: const EdgeInsets.only(right: 10),
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: selected ? Duo.blue : s.border, width: selected ? 3 : 2),
        ),
        child: Container(
          width: size - 10,
          height: size - 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: selected ? const Icon(Icons.check_rounded, size: 16, color: Colors.white) : null,
        ),
      ),
    );
  }
}

const _cheers = ['Nice!', 'Great job!', 'Looking good!', 'Done!', 'Perfect!'];
int _cheerIndex = 0;

/// A quick bouncy "Nice!" badge in the middle of the screen.
void celebrate(BuildContext context, {String? text, IconData icon = Icons.check_rounded}) {
  final overlay = Overlay.maybeOf(context);
  if (overlay == null) return;
  final msg = text ?? _cheers[_cheerIndex++ % _cheers.length];
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => IgnorePointer(
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 1300),
          onEnd: () => entry.remove(),
          builder: (_, t, child) {
            // Pop in with an overshoot, hold, then fade away.
            final pop = Curves.elasticOut.transform((t / 0.35).clamp(0.0, 1.0));
            final fade = t < 0.75 ? 1.0 : 1 - (t - 0.75) / 0.25;
            return Opacity(opacity: fade, child: Transform.scale(scale: 0.4 + 0.6 * pop, child: child));
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 24, 14),
            decoration: BoxDecoration(
              color: Duo.green,
              borderRadius: BorderRadius.circular(22),
              border: const Border(bottom: BorderSide(color: Duo.greenEdge, width: 5)),
              boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 18, offset: Offset(0, 6))],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                padding: const EdgeInsets.all(4),
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                child: Icon(icon, color: Duo.green, size: 22),
              ),
              const SizedBox(width: 10),
              Text(
                msg,
                style: const TextStyle(
                  fontFamily: Duo.font,
                  fontWeight: FontWeight.w900,
                  fontSize: 22,
                  color: Colors.white,
                  decoration: TextDecoration.none,
                ),
              ),
            ]),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
}
