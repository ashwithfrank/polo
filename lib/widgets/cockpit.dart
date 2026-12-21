import 'package:flutter/material.dart';

import 'haptics.dart';
import 'motion.dart';

/// A framed panel with a label, like a section of an aircraft control panel.
class CockpitPanel extends StatelessWidget {
  const CockpitPanel({
    super.key,
    required this.title,
    required this.children,
    this.index = 0,
    this.margin = const EdgeInsets.fromLTRB(16, 8, 16, 8),
  });

  final EdgeInsets margin;

  final String title;
  final List<Widget> children;

  /// Panels arrive one after another when the screen opens.
  final int index;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Reveal(
      index: index,
      child: Container(
        margin: margin,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 14, 10),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: scheme.primary.withValues(alpha: 0.5), blurRadius: 6)],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title.toUpperCase(),
                      style: TextStyle(
                        color: scheme.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.6,
                      ),
                    ),
                  ),
                  _Screw(color: scheme.outlineVariant),
                  const SizedBox(width: 6),
                  _Screw(color: scheme.outlineVariant),
                ],
              ),
            ),
            Divider(height: 1, color: scheme.outlineVariant),
            const SizedBox(height: 4),
            ...children,
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }
}

class _Screw extends StatelessWidget {
  const _Screw({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 9,
    height: 9,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: color, width: 1.5),
    ),
    child: Center(child: Container(width: 5, height: 1.5, color: color)),
  );
}

/// A chunky rocker switch with a small light that glows when it is on.
class RockerSwitch extends StatelessWidget {
  const RockerSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = onChanged != null;
    final d = motion(context, 180);
    return Semantics(
      toggled: value,
      enabled: enabled,
      child: GestureDetector(
        onTap: enabled
            ? () {
          Haptics.select();
          onChanged!(!value);
        }
            : null,
        child: AnimatedContainer(
          duration: d,
          curve: Curves.easeOutCubic,
          width: 60,
          height: 34,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: value ? scheme.primary : scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: value ? scheme.primary : scheme.outline.withValues(alpha: 0.5)),
          ),
          child: Stack(
            children: [
              // The light on the side the lever has left.
              AnimatedAlign(
                duration: d,
                alignment: value ? Alignment.centerLeft : Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: AnimatedContainer(
                    duration: d,
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: value ? Colors.white : scheme.outline.withValues(alpha: 0.5),
                      boxShadow: value
                          ? [BoxShadow(color: Colors.white.withValues(alpha: 0.8), blurRadius: 6)]
                          : null,
                    ),
                  ),
                ),
              ),
              AnimatedAlign(
                duration: d,
                curve: Curves.easeOutBack,
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: enabled ? scheme.surface : scheme.surface.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(7),
                    boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 3, offset: Offset(0, 1))],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < 3; i++)
                        Container(
                          width: 1.5,
                          height: 12,
                          margin: const EdgeInsets.symmetric(horizontal: 1.5),
                          color: scheme.outline.withValues(alpha: 0.6),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fill and outline shared by every panel-style surface in the app.
Color panelFill(ColorScheme scheme) => scheme.surfaceContainerLow;

ShapeBorder panelShape(ColorScheme scheme, double radius) => RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(radius),
  side: BorderSide(color: scheme.outlineVariant),
);

/// Switch for the Home screen look. false keeps Home plain (tiles without
/// outlines, ordinary section titles); true gives Home the full panel style.
/// Settings, Storage and Tools keep their panels either way.
const bool kPanelHome = false;

Color homeFill(ColorScheme scheme) =>
    kPanelHome ? scheme.surfaceContainerLow : scheme.surfaceContainerHighest;

ShapeBorder homeShape(ColorScheme scheme, double radius) => kPanelHome
    ? panelShape(scheme, radius)
    : RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));

/// A section title on Home: the panel-style label, or a plain title.
class HomeLabel extends StatelessWidget {
  const HomeLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    if (kPanelHome) return CockpitLabel(text);
    return Text(text, style: Theme.of(context).textTheme.titleSmall);
  }
}

/// A section title in the panel style: a small light, a spaced-out label and
/// a thin line that runs to the edge.
class CockpitLabel extends StatelessWidget {
  const CockpitLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: scheme.primary,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: scheme.primary.withValues(alpha: 0.5), blurRadius: 5)],
          ),
        ),
        const SizedBox(width: 9),
        Text(
          text.toUpperCase(),
          style: TextStyle(
            color: scheme.primary,
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.5,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: Container(height: 1, color: scheme.outlineVariant)),
      ],
    );
  }
}

/// A settings row with a rocker switch, taking any widgets as title and subtitle.
class SwitchTile extends StatelessWidget {
  const SwitchTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.contentPadding,
  });

  final Widget title;
  final Widget? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: contentPadding,
      title: title,
      subtitle: subtitle,
      trailing: RockerSwitch(value: value, onChanged: onChanged),
      onTap: onChanged == null
          ? null
          : () {
        Haptics.select();
        onChanged!(!value);
      },
    );
  }
}

/// A settings row with a rocker switch.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: RockerSwitch(value: value, onChanged: onChanged),
      onTap: () {
        Haptics.select();
        onChanged(!value);
      },
    );
  }
}

/// One choice out of several, shown with a light that glows for the chosen one.
class LightChoiceRow extends StatelessWidget {
  const LightChoiceRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: AnimatedContainer(
        duration: motion(context, 200),
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: selected ? scheme.primary : Colors.transparent,
          border: Border.all(color: selected ? scheme.primary : scheme.outline, width: 2),
          boxShadow: selected
              ? [BoxShadow(color: scheme.primary.withValues(alpha: 0.55), blurRadius: 9)]
              : null,
        ),
      ),
      title: Text(title),
      subtitle: Text(subtitle),
      onTap: () {
        Haptics.select();
        onTap();
      },
    );
  }
}
