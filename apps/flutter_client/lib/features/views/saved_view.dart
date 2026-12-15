import '../../core/net/api_client.dart';

/// Vista guardada del espacio de trabajo (VIG-15), sincronizada por
/// usuario en el servidor: cada cuenta guarda las suyas y las abre igual
/// en cualquier equipo. Los campos ausentes no se aplican al abrirla.
class SavedView {
  const SavedView({
    required this.name,
    this.id,
    this.groupFilter,
    this.styleId,
    this.tab,
    this.centerLat,
    this.centerLon,
    this.zoom,
    this.showPersons,
    this.showZones,
    this.showPasses,
    this.showPersonnel,
    this.panelCollapsed,
  });

  final String? id;
  final String name;
  final String? groupFilter;
  final String? styleId;

  /// Nombre de `ToolTab` (`persons`, `addresses`, `zones`, `verification`).
  final String? tab;
  final double? centerLat;
  final double? centerLon;
  final double? zoom;
  final bool? showPersons;
  final bool? showZones;
  final bool? showPasses;
  final bool? showPersonnel;
  final bool? panelCollapsed;

  Map<String, Object?> toPayloadJson() => {
        if (groupFilter != null) 'groupFilter': groupFilter,
        if (styleId != null) 'styleId': styleId,
        if (tab != null) 'tab': tab,
        if (centerLat != null && centerLon != null)
          'center': {'lat': centerLat, 'lon': centerLon},
        if (zoom != null) 'zoom': zoom,
        if (showPersons != null) 'showPersons': showPersons,
        if (showZones != null) 'showZones': showZones,
        if (showPasses != null) 'showPasses': showPasses,
        if (showPersonnel != null) 'showPersonnel': showPersonnel,
        if (panelCollapsed != null) 'panelCollapsed': panelCollapsed,
      };

  factory SavedView.fromJson(Map<String, dynamic> j) {
    final p = (j['payload'] as Map<String, dynamic>?) ?? const {};
    final center = p['center'] as Map<String, dynamic>?;
    return SavedView(
      id: j['id'] as String?,
      name: (j['name'] as String?) ?? 'Sin nombre',
      groupFilter: p['groupFilter'] as String?,
      styleId: p['styleId'] as String?,
      tab: p['tab'] as String?,
      centerLat: (center?['lat'] as num?)?.toDouble(),
      centerLon: (center?['lon'] as num?)?.toDouble(),
      zoom: (p['zoom'] as num?)?.toDouble(),
      showPersons: p['showPersons'] as bool?,
      showZones: p['showZones'] as bool?,
      showPasses: p['showPasses'] as bool?,
      showPersonnel: p['showPersonnel'] as bool?,
      panelCollapsed: p['panelCollapsed'] as bool?,
    );
  }
}

/// CRUD de las vistas guardadas del usuario autenticado (`/views`).
class SavedViewsRepository {
  SavedViewsRepository(this._api);

  final ApiClient _api;

  Future<List<SavedView>> list() async {
    final j = await _api.getJson('/views');
    return ((j['items'] as List<dynamic>?) ?? const [])
        .cast<Map<String, dynamic>>()
        .map(SavedView.fromJson)
        .toList();
  }

  Future<SavedView> create(SavedView view) async {
    final j = await _api.postJson('/views', {
      'name': view.name,
      'payload': view.toPayloadJson(),
    });
    return SavedView.fromJson(j);
  }

  Future<SavedView> update(SavedView view) async {
    final j = await _api.putJson('/views/${view.id}', {
      'name': view.name,
      'payload': view.toPayloadJson(),
    });
    return SavedView.fromJson(j);
  }

  Future<void> delete(String id) async {
    await _api.deleteJson('/views/$id');
  }
}
