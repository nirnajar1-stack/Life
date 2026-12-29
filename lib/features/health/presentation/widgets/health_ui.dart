import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_feedback.dart';
import '../../data/models/nutrients.dart';
import '../../domain/health_day.dart';
import '../health_format.dart';

/// Module accent layered on the app theme, like the other modules' colors.
class HealthColors {
  const HealthColors._();
  static const green = Color(0xFF244C40);
  static const mint = Color(0xFFE8F0EB);
  static const amber = Color(0xFFD9A45B);
  static const amberInk = Color(0xFF8A5A12);
  static const amberBg = Color(0xFFFBF0DF);
  static const over = Color(0xFFB4402F);
  static const muted = Color(0xFF5F6672);

  static Color of(Metric m) => switch (m) {
        Metric.calories => green,
        Metric.protein => const Color(0xFF2F6F8F),
        Metric.fiber => const Color(0xFF4C7A30),
        Metric.carbs => const Color(0xFFA86A1C),
        Metric.fat => const Color(0xFF9A5B6E),
      };
}

ThemeData healthTheme(ThemeData base) {
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(AppRadii.sm),
    borderSide: const BorderSide(color: Color(0xFFD9D3C8)),
  );
  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(
      primary: HealthColors.green,
      onPrimary: Colors.white,
      secondary: HealthColors.green,
      secondaryContainer: HealthColors.mint,
      onSecondaryContainer: HealthColors.green,
      primaryContainer: HealthColors.mint,
      onPrimaryContainer: HealthColors.green,
      onSurfaceVariant: HealthColors.muted,
      surfaceTint: Colors.transparent,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: HealthColors.green,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 46),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.sm)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: HealthColors.green,
        minimumSize: const Size(44, 44),
        side: const BorderSide(color: Color(0xFFCFC8BB)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.sm)),
      ),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: HealthColors.green,
      foregroundColor: Colors.white,
      elevation: 3,
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      isDense: true,
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
          borderSide: const BorderSide(color: HealthColors.green, width: 1.6)),
    ),
    chipTheme: base.chipTheme.copyWith(
      selectedColor: HealthColors.green,
      secondarySelectedColor: HealthColors.green,
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: HealthColors.green)),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: AppColors.surface),
    snackBarTheme: base.snackBarTheme.copyWith(
        behavior: SnackBarBehavior.floating, backgroundColor: const Color(0xFF1F2A26), actionTextColor: const Color(0xFFBFE0CC)),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: HealthColors.green,
        selectedForegroundColor: Colors.white,
        backgroundColor: Colors.white,
      ),
    ),
  );
}

class HealthTheme extends StatelessWidget {
  const HealthTheme({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) =>
      Theme(data: healthTheme(Theme.of(context)), child: child);
}

const hTitle = TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.ink, height: 1.3);
const hBold = TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.ink, height: 1.3);
const hMuted = TextStyle(fontSize: 13.5, color: HealthColors.muted, height: 1.35);
const hNum = TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink, fontFeatures: [FontFeature.tabularFigures()]);

class HCard extends StatelessWidget {
  const HCard({
    super.key,
    required this.child,
    this.title,
    this.trailing,
    this.onTap,
    this.padding = const EdgeInsets.all(16),
    this.color,
  });
  final Widget child;
  final String? title;
  final Widget? trailing;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Semantics(container: true, child: Material(
      color: color ?? AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.md),
        side: const BorderSide(color: AppColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: padding,
          child: title == null
              ? child
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 32),
                      child: Row(children: [
                        Expanded(child: Semantics(container: true, header: true, child: Text(title!, style: hTitle))),
                        if (trailing != null) trailing!,
                      ]),
                    ),
                    const SizedBox(height: 8),
                    child,
                  ],
                ),
        ),
      ),
    ));
  }
}

class HGap extends StatelessWidget {
  const HGap({super.key, required this.children, this.gap = 12});
  final List<Widget> children;
  final double gap;
  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) SizedBox(height: gap),
            children[i],
          ],
        ],
      );
}

/// One column on phones, two on desktop.
class HColumns extends StatelessWidget {
  const HColumns({super.key, required this.main, required this.side, this.mobile, this.flex = 3, this.bottom = 32});
  final List<Widget> main, side;
  final double bottom;
  final List<Widget>? mobile;
  final int flex;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= 820;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(wide ? 24 : 14, 8, wide ? 24 : 14, bottom),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wide ? 1200 : 640),
              child: wide
                  ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(flex: flex, child: HGap(gap: 16, children: main)),
                      const SizedBox(width: 16),
                      Expanded(flex: 2, child: HGap(gap: 16, children: side)),
                    ])
                  : HGap(children: mobile ?? [...main, ...side]),
            ),
          ),
        );
      });
}

class HAsync<T> extends StatelessWidget {
  const HAsync(this.value, {super.key, required this.builder, required this.onRetry});
  final AsyncValue<T> value;
  final Widget Function(T) builder;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (value.hasValue && !(value.hasError && !value.isLoading)) return builder(value.requireValue);
    if (value.hasError && !value.isLoading) {
      return Center(
        child: AppErrorState(
            title: 'לא ניתן לטעון את הנתונים', error: healthError(value.error!), onRetry: onRetry),
      );
    }
    return const Center(
        child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()));
  }
}

class HTag extends StatelessWidget {
  const HTag(this.label, {super.key, this.fg = HealthColors.muted, this.bg = AppColors.surfaceAlt, this.icon});
  const HTag.estimated({super.key})
      : label = 'משוער', fg = HealthColors.amberInk, bg = HealthColors.amberBg, icon = Icons.auto_awesome;
  const HTag.verified({super.key})
      : label = 'מאומת', fg = HealthColors.green, bg = HealthColors.mint, icon = Icons.verified_outlined;
  final String label;
  final Color fg, bg;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 12, color: fg), const SizedBox(width: 3)],
          Text(label, style: TextStyle(fontSize: 12, color: fg, fontWeight: FontWeight.w600)),
        ]),
      );
}

/// A plain pill. Material chips can clip Hebrew labels on the web.
class HChip extends StatelessWidget {
  const HChip(this.label, {super.key, this.selected = false, required this.onTap, this.tinted = false});
  final String label;
  final bool selected, tinted;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? HealthColors.green : tinted ? HealthColors.mint : Colors.white,
          shape: StadiumBorder(
              side: BorderSide(color: selected ? HealthColors.green : tinted ? HealthColors.mint : const Color(0xFFD9D3C8))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Text(label,
                  style: TextStyle(
                      fontSize: 13.5,
                      height: 1.3,
                      fontWeight: FontWeight.w600,
                      color: selected ? Colors.white : tinted ? HealthColors.green : AppColors.ink)),
            ),
          ),
        ),
      );
}

class HChips extends StatelessWidget {
  const HChips(this.children, {super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Wrap(spacing: 6, runSpacing: 6, children: children);
}

/// Filters on one scrolling line on phones, wrapped on desktop.
class HChipRow extends StatelessWidget {
  const HChipRow(this.children, {super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => MediaQuery.sizeOf(context).width >= 900
      ? HChips(children)
      : SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final c in children) Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: c),
          ]),
        );
}

/// Rounded tinted icon that leads a list row.
class HIcon extends StatelessWidget {
  const HIcon(this.icon, {super.key, this.color = HealthColors.green, this.bg = HealthColors.mint});
  final IconData icon;
  final Color color, bg;
  @override
  Widget build(BuildContext context) => Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Icon(icon, size: 20, color: color),
      );
}

/// Primary action pinned within thumb reach.
class HBottomBar extends StatelessWidget {
  const HBottomBar({super.key, required this.child, this.error, this.inset = true});
  final bool inset;
  final Widget child;
  final String? error;
  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.card,
        elevation: 8,
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(14, 10, 14, inset ? 10 + MediaQuery.viewInsetsOf(context).bottom : 10),
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(error!, textAlign: TextAlign.center, style: const TextStyle(color: HealthColors.over)),
                    ),
                  child,
                ]),
              ),
            ),
          ),
        ),
      );
}

class HBar extends StatelessWidget {
  const HBar(this.ratio, {super.key, this.color = HealthColors.green, this.height = 8, this.track});
  final double ratio;
  final Color color;
  final double height;
  final Color? track;
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: Container(
          height: height,
          color: track ?? AppColors.surfaceAlt,
          alignment: AlignmentDirectional.centerStart,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: ratio.clamp(0, 1).toDouble()),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 450),
            curve: Curves.easeOutCubic,
            builder: (_, v, __) => FractionallySizedBox(
              widthFactor: v,
              heightFactor: 1,
              child: DecoratedBox(
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(height))),
            ),
          ),
        ),
      );
}

/// A labelled row with a bar; tappable rows drill down.
class HBarRow extends StatelessWidget {
  const HBarRow({super.key, required this.label, required this.value, required this.ratio, this.color, this.onTap});
  final String label, value;
  final double ratio;
  final Color? color;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Column(children: [
            Row(children: [
              Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 8),
              Text(value, style: hMuted),
              if (onTap != null) const Icon(Icons.chevron_right, size: 18, color: HealthColors.muted),
            ]),
            const SizedBox(height: 4),
            HBar(ratio, color: color ?? HealthColors.green, height: 6),
          ]),
        ),
      );
}

class HNotice extends StatelessWidget {
  const HNotice(this.text, {super.key, this.icon = Icons.info_outline, this.warn = false, this.action});
  final String text;
  final IconData icon;
  final bool warn;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final fg = warn ? HealthColors.amberInk : HealthColors.green;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: warn ? HealthColors.amberBg : HealthColors.mint,
          borderRadius: BorderRadius.circular(AppRadii.sm)),
      child: Row(children: [
        Icon(icon, color: fg, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: TextStyle(color: fg, height: 1.35))),
        if (action != null) action!,
      ]),
    );
  }
}

class HField extends StatelessWidget {
  const HField(this.controller, this.label,
      {super.key, this.number = true, this.suffix, this.onChanged, this.hint});
  final TextEditingController controller;
  final String label;
  final bool number;
  final String? suffix, hint;
  final ValueChanged<String>? onChanged;
  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        onChanged: onChanged,
        keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
        decoration: InputDecoration(labelText: label, suffixText: suffix, hintText: hint),
      );
}

double? parseNumber(String s) {
  final v = double.tryParse(s.trim().replaceAll(',', '.'));
  return v == null || !v.isFinite || v < 0 ? null : v;
}

String fieldText(double? v) {
  if (v == null) return '';
  final r = (v * 100).round() / 100;
  return r == r.roundToDouble() ? r.round().toString() : r.toString();
}

/// Five nutrient inputs laid out two or three per row.
class HNutrientFields extends StatelessWidget {
  const HNutrientFields(this.controllers, {super.key});
  final Map<Metric, TextEditingController> controllers;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final per = c.maxWidth > 480 ? 3 : 2;
        final w = (c.maxWidth - 10 * (per - 1)) / per;
        return Wrap(spacing: 10, runSpacing: 12, children: [
          for (final m in Metric.values)
            SizedBox(
              width: m == Metric.calories && per == 2 ? c.maxWidth : w,
              child: HField(controllers[m]!, m.label,
                  key: Key('health-field-${m.name}'), suffix: healthUnit(m)),
            ),
        ]);
      });
}

class HUnitPicker extends StatelessWidget {
  const HUnitPicker({super.key, required this.value, required this.onChanged, this.units = healthServingUnits, this.label = 'יחידה'});
  final String value, label;
  final List<String> units;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
        key: ValueKey('$label$value${units.length}'),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final u in units) DropdownMenuItem(value: u, child: Text(healthServingUnitLabel(u))),
        ],
        onChanged: units.length < 2 ? null : (u) => onChanged(u ?? value),
      );
}

IconData mealIcon(String type) => switch (type) {
      'breakfast' => Icons.wb_twilight,
      'lunch' => Icons.wb_sunny_outlined,
      'dinner' => Icons.nights_stay_outlined,
      'snack' => Icons.cookie_outlined,
      _ => Icons.restaurant_outlined,
    };

const mealOrder = ['breakfast', 'lunch', 'dinner', 'snack', 'other'];

void hToast(BuildContext context, String text, {String? action, VoidCallback? onAction}) =>
    hToastOn(ScaffoldMessenger.of(context), text, action: action, onAction: onAction);

void hToastOn(ScaffoldMessengerState messenger, String text,
    {String? action, VoidCallback? onAction}) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text),
      duration: Duration(seconds: action == null ? 3 : 7),
      persist: false,
      action: action == null ? null : SnackBarAction(label: action, onPressed: onAction!),
    ));
}

Future<T?> hSheet<T>(BuildContext context, String title, Widget Function(BuildContext) builder) {
  Widget body(BuildContext ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(18, 8, 6, 4),
              child: Row(children: [
                Expanded(child: Text(title, style: hTitle)),
                IconButton(tooltip: 'סגירה', onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
              ]),
            ),
            Flexible(
              child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 20), child: builder(ctx)),
            ),
          ]),
        ),
      );
  if (MediaQuery.sizeOf(context).width >= 900) {
    return showDialog<T>(
      context: context,
      builder: (ctx) => HealthTheme(
        child: Dialog(
          backgroundColor: AppColors.surface,
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520), child: body(ctx)),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.surface,
    builder: (ctx) => HealthTheme(child: body(ctx)),
  );
}

Future<T?> hPush<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => HealthTheme(child: page)));

Future<bool> hConfirm(BuildContext context, String title, String text, String ok) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => HealthTheme(
        child: AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ביטול')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ok)),
          ],
        ),
      ),
    ) ??
    false;

Future<String?> hPickDay(BuildContext context, String iso, {String? help}) async {
  final today = healthDate(healthTodayIso());
  final initial = healthDate(iso);
  final picked = await showDatePicker(
    context: context,
    helpText: help,
    initialDate: DateTime(initial.year, initial.month, initial.day),
    firstDate: DateTime(2020),
    lastDate: initial.isAfter(today)
        ? DateTime(initial.year, initial.month, initial.day)
        : DateTime(today.year, today.month, today.day),
    builder: (_, child) => HealthTheme(child: child!),
  );
  return picked == null ? null : healthIso(picked);
}

/// Scrollable form page with a readable width.
class HFormPage extends StatelessWidget {
  const HFormPage({super.key, required this.title, required this.children, this.action, this.error});
  final String title;
  final List<Widget> children;
  final Widget? action;
  final String? error;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        bottomNavigationBar: action == null ? null : HBottomBar(error: error, child: action!),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          child: Center(
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640), child: HGap(children: children)),
          ),
        ),
      );
}
