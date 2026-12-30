import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_preferences.dart';
import '../../core/theme/app_theme.dart';
import '../auth/auth_controller.dart';
import '../geocoding/address_search_panel.dart';
import '../map/map_view.dart';
import '../map/workspace_controller.dart';
import '../persons/person_search_panel.dart';
import '../persons/verification_queue_panel.dart';
import '../quality/quality_panel.dart';
import '../views/saved_views_dialog.dart';
import '../zones/zone_list_panel.dart';

/// Espacio de trabajo GIS: panel de herramientas a la izquierda y mapa.
/// El panel se puede encoger a una tira de iconos (botón ««») para ver el
/// mapa casi completo, y se expande tocando el icono de la pestaña.
/// Icono y etiqueta de cada pestaña. Al derivar la lista de
/// `ToolTab.values` con un `switch` exhaustivo, añadir un valor al enum
/// sin darle su pestaña es un error de compilación, no una pestaña muda.
extension _ToolTabUi on ToolTab {
  IconData get icon => switch (this) {
        ToolTab.persons => Icons.people_outline,
        ToolTab.addresses => Icons.signpost_outlined,
        ToolTab.zones => Icons.shape_line_outlined,
        ToolTab.verification => Icons.fact_check_outlined,
        ToolTab.quality => Icons.analytics_outlined,
      };

  String get label => switch (this) {
        ToolTab.persons => 'Personas',
        ToolTab.addresses => 'Dirección',
        ToolTab.zones => 'Zonas',
        ToolTab.verification => 'Verificar',
        ToolTab.quality => 'Calidad',
      };
}

class WorkspaceScreen extends StatelessWidget {
  const WorkspaceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ws = context.watch<WorkspaceController>();
    final user = context.watch<AuthController>().user;
    AppPreferences? prefs;
    try {
      prefs = context.watch<AppPreferences>();
    } catch (_) {
      prefs = null;
    }
    final screenWidth = MediaQuery.sizeOf(context).width;
    final desiredWidth = prefs?.panelWidth.width ?? (screenWidth > 1100 ? 380.0 : 320.0);
    // Nunca más de la mitad de la ventana: el mapa conserva siempre su sitio.
    final panelWidth = desiredWidth.clamp(260.0, (screenWidth * 0.55).clamp(260.0, 440.0));
    // En ventana estrecha o con panel normal las etiquetas se truncaban
    // («Direccio…»): solo van con panel amplio y ventana ancha; el resto
    // de casos quedan iconos con tooltip.
    final showLabels = panelWidth >= 400 && screenWidth > 1100;
    final canRead = user?.can('persons.read') ?? false;
    // El orden del IndexedStack es el orden del enum: si se añade una
    // pestaña, este assert salta hasta que tenga su panel.
    assert(const [
      PersonSearchPanel(),
      AddressSearchPanel(),
      ZoneListPanel(),
      VerificationQueuePanel(),
      QualityPanel(),
    ].length == ToolTab.values.length);
    return Row(children: [
      if (ws.panelCollapsed)
        Container(
          key: const Key('panel-collapsed'),
          width: 56,
          decoration: const BoxDecoration(
            color: LexairColors.panel,
            border: Border(right: BorderSide(color: LexairColors.border)),
          ),
          child: Column(children: [
            const SizedBox(height: 8),
            IconButton(
              key: const Key('panel-expand'),
              tooltip: 'Mostrar panel de Personas, Direcciones, Zonas, Verificar y Calidad',
              icon: const Icon(Icons.chevron_right),
              onPressed: () => ws.setPanelCollapsed(false),
            ),
            const Divider(height: 12),
            for (final tab in ToolTab.values)
              IconButton(
                key: Key('panel-tab-${tab.name}'),
                tooltip: tab.label,
                icon: Icon(tab.icon),
                color: ws.tab == tab ? LexairColors.primary : LexairColors.muted,
                style: IconButton.styleFrom(
                  backgroundColor: ws.tab == tab ? LexairColors.primary.withValues(alpha: 0.12) : null,
                ),
                onPressed: () {
                  ws.setTab(tab);
                  ws.setPanelCollapsed(false);
                },
              ),
          ]),
        )
      else
        Container(
          width: panelWidth,
          decoration: const BoxDecoration(
            color: LexairColors.panel,
            border: Border(right: BorderSide(color: LexairColors.border)),
            boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 10, offset: Offset(2, 0))],
          ),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
              child: Row(children: [
                Expanded(
                  child: SegmentedButton<ToolTab>(
                    style: SegmentedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      textStyle: const TextStyle(fontSize: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    segments: [
                      for (final tab in ToolTab.values)
                        ButtonSegment(
                          value: tab,
                          tooltip: tab.label,
                          icon: Icon(tab.icon, size: 16),
                          // Con el panel estrecho (320 px) las etiquetas se
                          // truncaban («Pers…», «Direc…»): solo iconos, con el
                          // nombre como tooltip. Con panel ancho van completas.
                          label: showLabels
                              ? Text(tab.label,
                                  maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis)
                              : null,
                        ),
                    ],
                    selected: {ws.tab},
                    onSelectionChanged: (s) => ws.setTab(s.first),
                    showSelectedIcon: false,
                  ),
                ),
                IconButton(
                  key: const Key('saved-views-open'),
                  tooltip: 'Vistas guardadas',
                  icon: const Icon(Icons.bookmarks_outlined),
                  onPressed: () => showSavedViewsDialog(context),
                ),
                IconButton(
                  key: const Key('panel-collapse'),
                  tooltip: 'Encoger el panel (deja solo iconos y más mapa)',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => ws.setPanelCollapsed(true),
                ),
              ]),
            ),
            const Divider(height: 1),
            Expanded(
              child: canRead
                  ? IndexedStack(
                      index: ws.tab.index,
                      children: [
                        TickerMode(enabled: ws.tab == ToolTab.persons, child: const PersonSearchPanel()),
                        TickerMode(enabled: ws.tab == ToolTab.addresses, child: const AddressSearchPanel()),
                        TickerMode(enabled: ws.tab == ToolTab.zones, child: const ZoneListPanel()),
                        TickerMode(enabled: ws.tab == ToolTab.verification, child: const VerificationQueuePanel()),
                        TickerMode(enabled: ws.tab == ToolTab.quality, child: const QualityPanel()),
                      ],
                    )
                  : const Center(child: Text('Su rol no permite consultar personas.')),
            ),
          ]),
        ),
      const Expanded(child: MapView()),
    ]);
  }
}
