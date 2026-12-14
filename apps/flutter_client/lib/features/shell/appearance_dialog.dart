import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_preferences.dart';

/// Personalización de la vista: color de acento, densidad y ancho del panel
/// lateral. Se guarda solo en este dispositivo (menú de cuenta del usuario).
Future<void> showAppearanceDialog(BuildContext context) async {
  AppPreferences? prefs;
  try {
    prefs = context.read<AppPreferences>();
  } catch (_) {
    prefs = null;
  }
  if (prefs == null) return;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => ChangeNotifierProvider<AppPreferences>.value(
      value: prefs!,
      child: const _AppearanceDialog(),
    ),
  );
}

class _AppearanceDialog extends StatelessWidget {
  const _AppearanceDialog();

  @override
  Widget build(BuildContext context) {
    final prefs = context.watch<AppPreferences>();
    return AlertDialog(
      title: const Text('Personalizar vista'),
      content: SizedBox(
        width: 430,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _label(context, 'Color de acento'),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final a in LexairAccent.values)
                ChoiceChip(
                  key: Key('appearance-accent-${a.name}'),
                  avatar: CircleAvatar(radius: 7, backgroundColor: a.color),
                  label: Text(a.label),
                  selected: prefs.accent == a,
                  onSelected: (_) => unawaited(prefs.setAccent(a)),
                ),
            ]),
            const SizedBox(height: 16),
            _label(context, 'Densidad de los controles'),
            SegmentedButton<UiDensity>(
              key: const Key('appearance-density'),
              segments: [
                for (final d in UiDensity.values)
                  ButtonSegment(
                    value: d,
                    icon: Icon(d == UiDensity.compact ? Icons.compress : Icons.view_agenda_outlined, size: 16),
                    label: Text(d.label),
                  ),
              ],
              selected: {prefs.density},
              onSelectionChanged: (s) => unawaited(prefs.setDensity(s.first)),
              showSelectedIcon: false,
            ),
            const SizedBox(height: 16),
            _label(context, 'Ancho del panel lateral'),
            SegmentedButton<PanelWidthMode>(
              key: const Key('appearance-panel-width'),
              segments: [
                for (final w in PanelWidthMode.values)
                  ButtonSegment(value: w, label: Text(w.label)),
              ],
              selected: {prefs.panelWidth},
              onSelectionChanged: (s) => unawaited(prefs.setPanelWidth(s.first)),
              showSelectedIcon: false,
            ),
            const SizedBox(height: 12),
            Text(
              'Los cambios se aplican al instante y se guardan en este dispositivo.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Listo'),
        ),
      ],
    );
  }

  static Widget _label(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      );
}
