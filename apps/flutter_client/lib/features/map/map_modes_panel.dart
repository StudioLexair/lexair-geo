import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../auth/auth_controller.dart';
import 'workspace_controller.dart';

/// Modos de vista del mapa base (4 por defecto) bajo la barra de dibujo, a
/// la izquierda. Antes iba centrado arriba y se solapaba con las
/// herramientas de dibujo y con el aviso de dibujo, tapándolos. Los estilos
/// vienen del paquete cartográfico instalado en el servidor: nada fijo en
/// el cliente. Con modo oscuro activo se resalta. En ventanas estrechas se
/// muestran solo los iconos (con su nombre como tooltip).
class MapModesPanel extends StatelessWidget {
  const MapModesPanel({super.key});

  static const _icons = {
    'standard': Icons.map_outlined,
    'dark': Icons.dark_mode_outlined,
    'high_contrast': Icons.contrast,
    'topographic': Icons.terrain_outlined,
    'satellite': Icons.satellite_alt_outlined,
  };

  static const _labels = {
    'standard': 'Estándar',
    'dark': 'Oscuro',
    'high_contrast': 'Al contraste',
    'topographic': 'Relieve',
    'satellite': 'Satélite',
  };

  @override
  Widget build(BuildContext context) {
    final ws = context.watch<WorkspaceController>();
    final styles = ws.package?.styles ?? const [];
    if (styles.isEmpty) return const SizedBox.shrink();
    final shown = styles.take(4).toList();
    final canDraw = context.watch<AuthController>().user?.can('zones.write') ?? false;
    final showLabels = MediaQuery.sizeOf(context).width >= 980;
    return Positioned(
      // Bajo la barra de dibujo (48 px + margen) si existe; si no, arriba.
      top: canDraw ? 68 : 12,
      left: 12,
      child: Material(
        color: Colors.white.withValues(alpha: 0.96),
        elevation: 2,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final s in shown)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: _ModeButton(
                  key: Key('map-mode-${s.id}'),
                  selected: ws.styleId == s.id,
                  icon: _icons[s.kind] ?? Icons.map_outlined,
                  label: s.name.isNotEmpty ? s.name : (_labels[s.kind] ?? s.id),
                  showLabel: showLabels,
                  onTap: () => ws.setStyle(s.id),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({super.key, required this.selected, required this.icon, required this.label,
      required this.onTap, this.showLabel = true});
  final bool selected;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: showLabel ? 10 : 8, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? LexairColors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 16, color: selected ? Colors.white : LexairColors.ink),
            if (showLabel) ...[
              const SizedBox(width: 5),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected ? Colors.white : LexairColors.ink)),
            ],
          ]),
        ),
      ),
    );
  }
}
