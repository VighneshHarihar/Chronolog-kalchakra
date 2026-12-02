import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../domain/models.dart';

/// Rebuilds every [period] (live timers).
class Ticking extends StatefulWidget {
  const Ticking({super.key, required this.builder, this.period = const Duration(seconds: 1)});
  final Widget Function(BuildContext context, int now) builder;
  final Duration period;
  @override
  State<Ticking> createState() => _TickingState();
}

class _TickingState extends State<Ticking> {
  Timer? _t;
  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(widget.period, (_) => setState(() {}));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, DateTime.now().millisecondsSinceEpoch);
}

/// A sheath mark: a coloured dot with the sheath's name for screen readers.
class KoshaDot extends StatelessWidget {
  const KoshaDot(this.kosha, {super.key, this.size = 10});
  final Kosha kosha;
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(
    label: kosha.en,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: context.k.kosha[kosha], shape: BoxShape.circle),
    ),
  );
}

/// Sheath · quality · focus, small.
class SnapMeta extends StatelessWidget {
  const SnapMeta({super.key, required this.kosha, required this.quality, this.focus, this.focusColor, this.extra});
  final Kosha kosha;
  final TimeQuality quality;
  final String? focus;
  final int? focusColor;
  final String? extra;
  @override
  Widget build(BuildContext context) {
    final style = context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant);
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            KoshaDot(kosha, size: 8),
            const SizedBox(width: 5),
            Text(kosha.en, style: style),
          ],
        ),
        Text(
          quality.en,
          style: style?.copyWith(color: quality == TimeQuality.sustain ? null : context.k.quality(quality), fontWeight: FontWeight.w600),
        ),
        if (focus != null)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: Color(focusColor ?? 0xFF8A9099), borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(width: 5),
              Text(focus!, style: style),
            ],
          ),
        if (extra != null) Text(extra!, style: style),
      ],
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(text.toUpperCase(), style: context.tt.labelMedium?.copyWith(letterSpacing: 1.1, color: context.cs.onSurfaceVariant)),
        ),
        ?trailing,
      ],
    ),
  );
}

void toast(BuildContext context, String message, {SnackBarAction? action}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), action: action));
}

/// Pick a time on the day of [base] (keeps the date, sets hour and minute).
Future<int?> pickTime(BuildContext context, int base, {String? help}) async {
  final d = DateTime.fromMillisecondsSinceEpoch(base);
  final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(d), helpText: help);
  if (t == null) return null;
  return DateTime(d.year, d.month, d.day, t.hour, t.minute).millisecondsSinceEpoch;
}
