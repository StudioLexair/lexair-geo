import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:latlong2/latlong.dart';

import '../../core/net/api_exception.dart';
import '../geocoding/geocoding_repository.dart';
import '../passes/pass.dart';
import '../passes/passes_repository.dart';
import '../personnel/personnel.dart';
import '../personnel/personnel_repository.dart';
import '../persons/person.dart';
import '../persons/persons_repository.dart';
import '../views/saved_view.dart';
import '../zones/zone.dart';
import '../zones/zones_repository.dart';
import 'map_repository.dart';
import 'map_drawing.dart';

enum ToolTab { persons, addresses, zones, verification, quality }

enum ZoneDetailState { loading, available, forbidden, error }

/// Estado del espacio de trabajo GIS: estilo de mapa, capas (personas, zonas
/// dibujadas, pases activos, personal), persona/zona seleccionada,
/// proximidad, marcador provisional y herramienta de dibujo activa.
class WorkspaceController extends ChangeNotifier {
  WorkspaceController({
    required this.maps,
    required this.persons,
    required this.geocoding,
    required ZonesRepository zones,
    required PersonnelRepository personnel,
    required PassesRepository passes,
  })  : zonesRepo = zones,
        personnelRepo = personnel,
        passesRepo = passes;

  final MapRepository maps;
  final PersonsRepository persons;
  final GeocodingRepository geocoding;
  final ZonesRepository zonesRepo;
  final PersonnelRepository personnelRepo;
  final PassesRepository passesRepo;

  MapPackageInfo? package;
  String? styleId;
  String? mapError;

  List<MapFeature> features = const [];
  bool loadingFeatures = false;

  /// Frescura de la agregación del mapa: modo ('points' es en vivo,
  /// 'clusters' puede ir por detrás hasta el siguiente refresco).
  String mapPointsMode = 'clusters';
  DateTime? clustersAggregatedAt;
  bool clustersPending = false;
  bool mapTruncated = false;
  String groupFilter = 'all';
  bool showPersons = true;
  Timer? _debounce;
  ({double w, double s, double e, double n, double z})? _lastView;

  // --- Capas de operación de pases -----------------------------------------
  List<Zone> zones = const [];
  bool showZones = true;
  bool loadingZones = false;

  List<PassMarker> passMarkers = const [];
  MarkerStyle passMarkerStyle = const MarkerStyle();
  bool showPasses = true;
  bool passesHidden = false; // sin permiso de ubicación exacta
  int hiddenPassCount = 0;

  List<Personnel> personnelMarkers = const [];
  bool showPersonnel = false;

  Zone? selectedZone;
  List<ZonePerson> zonePersons = const [];
  List<ZonePersonnelItem> zonePersonnel = const [];
  List<Pass> zonePasses = const [];
  bool loadingZoneDetail = false;
  ZoneDetailState zonePersonsState = ZoneDetailState.loading;
  ZoneDetailState zonePersonnelState = ZoneDetailState.loading;
  ZoneDetailState zonePassesState = ZoneDetailState.loading;
  int _zoneDetailGeneration = 0;

  ToolTab tab = ToolTab.persons;

  /// Panel lateral encogido a una tira de iconos (pruebas visuales: el panel
  /// fijo de 380 px tapaba buena parte del mapa).
  bool panelCollapsed = false;

  void setPanelCollapsed(bool v) {
    if (panelCollapsed == v) return;
    panelCollapsed = v;
    notifyListeners();
  }

  void togglePanel() => setPanelCollapsed(!panelCollapsed);

  Person? selected;
  NearbyResult? nearby;
  bool loadingNearby = false;
  String? nearbyError;

  /// Marcador provisional (búsqueda de dirección o selección en mapa).
  LatLng? provisional;
  GeocodeResult? provisionalSource;
  bool pickMode = false;

  /// Herramienta de dibujo de zonas (círculo, rectángulo, polígono).
  final drawing = DrawingController();

  // --- Kardex (lista lateral de internos) ------------------------------------
  bool kardexOpen = false;
  bool kardexDragging = false;
  /// Posición global del puntero mientras se arrastra una ficha al mapa.
  Map<String, double>? kardexDragGlobal;
  /// Vista previa del punto de destino (el mapa actualiza al mover).
  LatLng? kardexDropPreview;
  /// Persona que se va a marcar con el próximo toque en el mapa.
  Person? pickForPerson;

  void setKardexOpen(bool v) {
    kardexOpen = v;
    notifyListeners();
  }

  void setKardexDragging(bool v) {
    kardexDragging = v;
    if (!v) kardexDropPreview = null;
    notifyListeners();
  }

  /// «Marcar en el mapa» del kardex: el próximo toque fija la residencia.
  void startPickFor(Person p) {
    pickForPerson = p;
    pickMode = false;
    selected = p;
    notifyListeners();
  }

  void clearPickFor() {
    pickForPerson = null;
    setProvisional(null);
  }

  /// Posición global del puntero durante el arrastre (la vista la convierte).
  void updateKardexDrag(Offset globalPosition) {
    kardexDragGlobal = {'x': globalPosition.dx, 'y': globalPosition.dy};
  }

  /// Vista previa del punto de destino durante el arrastre del kardex.
  void updateKardexPreview(LatLng? p) {
    if (p == kardexDropPreview) return;
    kardexDropPreview = p;
    notifyListeners();
  }

  /// Geometría terminada esperando «asignar área» (la vista abre el diálogo
  /// y la consume con [consumePendingZoneSpec] al cerrarlo).
  ZoneGeometrySpec? pendingZoneSpec;
  ZoneGeometrySpec? consumePendingZoneSpec() {
    final s = pendingZoneSpec;
    pendingZoneSpec = null;
    return s;
  }

  /// Solicitudes de centrado para el MapController (consumidas por la vista).
  final StreamController<(LatLng, double?)> _center = StreamController.broadcast();
  Stream<(LatLng, double?)> get centerRequests => _center.stream;

  Future<void> loadStyles() async {
    try {
      package = await maps.styles();
      styleId = package!.styles.isNotEmpty ? package!.styles.first.id : null;
      mapError = package!.installed ? null : 'No hay paquete cartográfico instalado en el servidor';
    } on ApiException catch (e) {
      mapError = e.message;
    }
    notifyListeners();
    await refreshZones();
  }

  void setStyle(String id) {
    styleId = id;
    notifyListeners();
  }

  void setTab(ToolTab t) {
    tab = t;
    notifyListeners();
    if (t == ToolTab.zones) refreshZones();
  }

  void centerOn(LatLng p, [double? zoom]) => _center.add((p, zoom));

  String? get _groupsParam => groupFilter == 'all' ? null : groupFilter;

  void setGroupFilter(String value) {
    groupFilter = value;
    notifyListeners();
    _refetch();
  }

  /// Vista actual (grupo, estilo, pestaña, centro/zoom y capas) con el
  /// nombre dado, lista para guardar en el servidor (VIG-15).
  SavedView captureView(String name) {
    final v = _lastView;
    return SavedView(
      name: name,
      groupFilter: groupFilter,
      styleId: styleId,
      tab: tab.name,
      centerLat: v == null ? null : (v.s + v.n) / 2,
      centerLon: v == null ? null : (v.w + v.e) / 2,
      zoom: v?.z,
      showPersons: showPersons,
      showZones: showZones,
      showPasses: showPasses,
      showPersonnel: showPersonnel,
      panelCollapsed: panelCollapsed,
    );
  }

  /// Aplica una vista guardada: los campos ausentes no se tocan y un
  /// estilo que el paquete cartográfico actual no trae se omite.
  void applySavedView(SavedView view) {
    if (view.styleId != null &&
        (package?.styles.any((s) => s.id == view.styleId) ?? false)) {
      styleId = view.styleId;
    }
    if (view.groupFilter != null) groupFilter = view.groupFilter!;
    if (view.showPersons != null) showPersons = view.showPersons!;
    if (view.showZones != null) showZones = view.showZones!;
    if (view.showPasses != null) showPasses = view.showPasses!;
    if (view.showPersonnel != null) showPersonnel = view.showPersonnel!;
    if (view.panelCollapsed != null) panelCollapsed = view.panelCollapsed!;
    ToolTab? targetTab;
    for (final t in ToolTab.values) {
      if (t.name == view.tab) targetTab = t;
    }
    if (targetTab != null) tab = targetTab;
    notifyListeners();
    _refetch();
    if (targetTab == ToolTab.zones) refreshZones();
    if (view.centerLat != null && view.centerLon != null) {
      centerOn(LatLng(view.centerLat!, view.centerLon!), view.zoom);
    }
  }

  void toggleShowPersons(bool v) {
    showPersons = v;
    notifyListeners();
    if (v) _refetch();
  }

  void toggleShowZones(bool v) {
    showZones = v;
    if (v) refreshZones();
    notifyListeners();
  }

  void toggleShowPasses(bool v) {
    showPasses = v;
    notifyListeners();
    if (v) _refetch();
  }

  void toggleShowPersonnel(bool v) {
    showPersonnel = v;
    notifyListeners();
    if (v) _refetch();
  }

  String? get _bboxParam {
    final v = _lastView;
    if (v == null) return null;
    return [v.w, v.s, v.e, v.n].map((x) => x.toStringAsFixed(5)).join(',');
  }

  /// Llamado al mover el mapa; agrupa peticiones (debounce 350 ms).
  void onViewChanged(double w, double s, double e, double n, double zoom) {
    _lastView = (w: w, s: s, e: e, n: n, z: zoom);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _refetchAll);
  }

  /// Refresco inmediato de las capas visibles (filtros y toggles).
  void _refetch() {
    unawaited(_refetchAll());
  }

  Future<void> _refetchAll() async {
    await Future.wait([_refetchFeatures(), _refetchZones(), _refetchPasses(), _refetchPersonnel()]);
    notifyListeners();
  }

  /// Recarga inmediata de las personas del mapa (botón de refresco).
  Future<void> refreshFeatures() => _refetchFeatures();

  Future<void> _refetchFeatures() async {
    final v = _lastView;
    if (v == null || !showPersons) return;
    loadingFeatures = true;
    notifyListeners();
    try {
      final result = await maps.points(west: v.w, south: v.s, east: v.e, north: v.n, zoom: v.z,
          groups: _groupsParam);
      features = result.features;
      mapPointsMode = result.mode;
      clustersAggregatedAt = result.aggregatedAt;
      clustersPending = result.pendingChanges;
      mapTruncated = result.truncated;
      mapError = null;
    } on ApiException catch (e) {
      features = const [];
      clustersPending = false;
      mapTruncated = false;
      if (!e.isForbidden) mapError = e.message;
    }
    loadingFeatures = false;
    notifyListeners();
  }

  /// Zonas visibles en el bbox actual (recarga manual en cambios de datos).
  Future<void> refreshZones() async {
    if (!showZones) return;
    loadingZones = true;
    notifyListeners();
    try {
      zones = await zonesRepo.list(bbox: _bboxParam);
    } on ApiException catch (e) {
      if (!e.isForbidden) mapError = e.message;
    }
    loadingZones = false;
    notifyListeners();
  }

  Future<void> _refetchZones() async {
    if (!showZones || _lastView == null) return;
    try {
      zones = await zonesRepo.list(bbox: _bboxParam);
    } on ApiException catch (_) {
      // Silencioso: el error de personas ya se muestra.
    }
    notifyListeners();
  }

  /// Marcadores de internos con pase activo en el bbox actual.
  Future<void> _refetchPasses() async {
    final v = _lastView;
    if (v == null || !showPasses) return;
    try {
      final res = await passesRepo.map(west: v.w, south: v.s, east: v.e, north: v.n);
      if (res == null) {
        passesHidden = true;
        passMarkers = const [];
      } else {
        passesHidden = false;
        passMarkers = res.markers;
        passMarkerStyle = res.style;
      }
    } on ApiException catch (e) {
      if (e.isForbidden) {
        passesHidden = true;
        passMarkers = const [];
      }
    }
    notifyListeners();
  }

  /// Personal de la fuerza del bbox actual (capa opcional).
  Future<void> _refetchPersonnel() async {
    final v = _lastView;
    if (v == null || !showPersonnel) return;
    try {
      final j = await personnelRepo.list(bbox: _bboxParam, pageSize: 200);
      personnelMarkers = ((j['items'] as List<dynamic>?) ?? const [])
          .cast<Map<String, dynamic>>().map(Personnel.fromJson).toList();
    } on ApiException catch (_) {
      personnelMarkers = const [];
    }
    notifyListeners();
  }

  Future<void> select(Person p, {bool center = true}) async {
    _resetPinDrag();
    selected = p;
    nearby = null;
    nearbyError = null;
    notifyListeners();
    final point = p.location?.point;
    if (center && point != null) centerOn(point, 16);
  }

  Future<void> selectById(String id) async {
    try {
      await select(await persons.get(id));
    } on ApiException catch (e) {
      nearbyError = e.message;
      notifyListeners();
    }
  }

  void replaceSelected(Person p) {
    // La dirección calculada al arrastrar solo sirve para el mismo punto:
    // si la ficha pasa a otra persona o a otra coordenada, se descarta.
    if (selected?.id != p.id || p.location?.point != pinReverse?.point) {
      _clearPinReverseState();
    }
    selected = p;
    notifyListeners();
    unawaited(_refetchFeatures());
    unawaited(_refetchPasses());
  }

  /// Vista previa mientras se arrastra el pin de la persona seleccionada
  /// sobre el mapa (la posición guardada no cambia hasta soltar).
  LatLng? pinDragPreview;

  /// Foco de teclado del pin (flechas para ajustes finos, Enter/Esc).
  final FocusNode pinFocusNode = FocusNode(debugLabel: 'selected-person-pin');
  int pinFocusRequest = 0;

  /// Último movimiento de pin, restaurable desde el aviso al guardar mientras
  /// siga seleccionada la misma persona (solo memoria de la sesión).
  String? lastPinUndoPersonId;
  PersonLocation? lastPinUndoLocation;

  /// A partir de esta distancia el mapa pide confirmación antes de guardar.
  static const double largePinMoveWarningM = 100;

  void focusSelectedPin() {
    pinFocusRequest++;
    pinFocusNode.requestFocus();
    notifyListeners();
  }

  static double pinDistanceM(LatLng a, LatLng b) =>
      const Distance().as(LengthUnit.Meter, a, b);

  static LatLng offsetPinByMeters(LatLng base, {double northM = 0, double eastM = 0}) {
    const metersPerDegLat = 110574.0;
    final metersPerDegLon = 111320.0 * math.cos(base.latitude * math.pi / 180.0);
    final lat = (base.latitude + northM / metersPerDegLat).clamp(-90.0, 90.0);
    final lon = (base.longitude + eastM / metersPerDegLon).clamp(-180.0, 180.0);
    return LatLng(lat, lon);
  }

  /// Desplaza la vista previa del pin en metros (teclado). La dirección
  /// inversa se actualiza igual que al arrastrar con el ratón.
  void nudgeSelectedPin({double northM = 0, double eastM = 0}) {
    final base = pinDragPreview ?? selected?.location?.point;
    if (base == null) return;
    setPinDragPreview(offsetPinByMeters(base, northM: northM, eastM: eastM));
  }

  void cancelPinDrag() => setPinDragPreview(null);

  /// Dirección inversa del punto de arrastre, actualizada en vivo mientras
  /// se mueve el pin (con debounce para no saturar al servidor).
  ReverseGeocodeResult? pinReverse;
  bool pinReverseLoading = false;
  String? pinReverseError;

  /// Espera antes de pedir la dirección inversa tras el último movimiento
  /// del pin. Ajustable en pruebas.
  Duration pinReverseDelay = const Duration(milliseconds: 350);

  Timer? _pinReverseTimer;
  int _pinReverseSeq = 0;

  /// La dirección calculada corresponde al punto que se está arrastrando.
  bool get pinReverseIsFresh =>
      pinDragPreview != null && pinReverse?.point == pinDragPreview;

  void _clearPinReverseState() {
    _pinReverseTimer?.cancel();
    _pinReverseTimer = null;
    _pinReverseSeq++;
    pinReverse = null;
    pinReverseLoading = false;
    pinReverseError = null;
  }

  void _resetPinDrag() {
    pinDragPreview = null;
    pinFocusRequest = 0;
    lastPinUndoPersonId = null;
    lastPinUndoLocation = null;
    _clearPinReverseState();
  }

  void setPinDragPreview(LatLng? p) {
    if (pinDragPreview == p) return;
    pinDragPreview = p;
    if (p == null || selected == null) {
      _pinReverseTimer?.cancel();
      _pinReverseTimer = null;
      _pinReverseSeq++;
      pinReverseLoading = false;
      notifyListeners();
      return;
    }
    // El texto de la ficha se actualiza solo: se pide la dirección del nuevo
    // punto tras una breve pausa sin movimiento (arrastrar genera decenas
    // de eventos por segundo).
    pinReverseLoading = true;
    pinReverseError = null;
    notifyListeners();
    _pinReverseTimer?.cancel();
    _pinReverseTimer = Timer(pinReverseDelay, () => unawaited(_refreshPinReverse(p)));
  }

  Future<void> _refreshPinReverse(LatLng p) async {
    final seq = ++_pinReverseSeq;
    final personId = selected?.id;
    if (personId == null) return;
    try {
      final rev = await geocoding.reverse(p);
      // Respuesta tardía (el pin ya se movió a otro punto o a otra persona):
      // se descarta para no mostrar la dirección de otro lugar.
      if (seq != _pinReverseSeq || selected?.id != personId || pinDragPreview == null) return;
      pinReverse = rev;
      pinReverseError = null;
      pinReverseLoading = pinDragPreview != p;
      notifyListeners();
    } on ApiException catch (e) {
      if (seq != _pinReverseSeq || selected?.id != personId || pinDragPreview == null) return;
      pinReverseLoading = pinDragPreview != p;
      pinReverseError = pinDragPreview == p ? e.userMessage : null;
      notifyListeners();
    }
  }

  /// Guarda donde se soltó el pin: la residencia queda exactamente ahí
  /// (origen `map_pick`, precisión pendiente de verificar en la ficha).
  /// La dirección se recalcula en ese punto (calle cercana, localidad y
  /// municipio del catálogo) y se guarda junto a las coordenadas; si el
  /// catálogo no conoce el punto y el movimiento es mínimo, se conserva el
  /// texto anterior para no perder una dirección tecleada a mano. Si falla la
  /// consulta, existe una dirección anterior y el traslado supera 50 m (o no
  /// se conoce la distancia), se pide revisar el cambio a mano.
  Future<Person> moveSelectedPinTo(LatLng p) async {
    final sel = selected;
    if (sel == null) throw StateError('Sin persona seleccionada');
    final previousLocation = sel.location;
    _pinReverseTimer?.cancel();
    _pinReverseTimer = null;
    _pinReverseSeq++;
    final oldPoint = sel.location?.point;
    final movedLittle = oldPoint != null &&
        const Distance().as(LengthUnit.Meter, oldPoint, p) <= 50;
    final oldAddress = sel.location?.addressText?.trim() ?? '';

    ReverseGeocodeResult? rev;
    try {
      rev = await geocoding.reverse(p);
      pinReverse = rev;
      pinReverseError = null;
    } on ApiException catch (e) {
      pinReverseError = e.userMessage;
      if (!movedLittle && oldAddress.isNotEmpty) {
        pinReverseLoading = false;
        notifyListeners();
        throw ApiException(statusCode: e.statusCode, code: 'PIN_ADDRESS_REVIEW_REQUIRED',
            message: 'No se guardó el traslado: no se pudo consultar la dirección del nuevo punto. '
                'Revísela mediante «Cambiar ubicación».');
      }
    }

    final String? addressText = rev?.displayAddress ??
        (rev == null || movedLittle ? sel.location?.addressText : null);

    final updated = await persons.setLocation(sel.id, {
      'lat': p.latitude,
      'lon': p.longitude,
      'coordSource': 'map_pick',
      'precisionLevel': 'unverified',
      'addressGranularity': rev?.nearestAddress?.granularity ?? 'dwelling',
      'addressText': addressText,
      if (rev?.municipality?.id != null) 'municipalityId': rev!.municipality!.id,
      if (rev?.locality?.id != null) 'localityId': rev!.locality!.id,
      if (rev != null) 'geocodeConfidence': rev.confidence,
    });
    // Se conserva la ubicación anterior (solo en memoria) para poder
    // deshacer el movimiento desde el aviso de guardado.
    if (previousLocation?.point != null && previousLocation!.point != p) {
      lastPinUndoPersonId = sel.id;
      lastPinUndoLocation = previousLocation;
    }
    _clearPinReverseState();
    replaceSelected(updated);
    return updated;
  }

  /// Restaura la ubicación anterior al último movimiento del pin de la
  /// persona seleccionada. La precisión vuelve como pendiente de verificar
  /// (el API no acepta restaurar directamente «exacta verificada»).
  Future<Person> undoLastPinMove() async {
    final sel = selected;
    final loc = lastPinUndoLocation;
    if (sel == null || loc == null || loc.point == null || lastPinUndoPersonId != sel.id) {
      throw StateError('No hay un movimiento reciente para deshacer');
    }
    final updated = await persons.setLocation(sel.id, {
      'lat': loc.lat,
      'lon': loc.lon,
      'coordSource': loc.coordSource,
      'precisionLevel': loc.precisionLevel == 'exact_verified' ? 'high' : loc.precisionLevel,
      'addressGranularity': loc.addressGranularity,
      'addressText': loc.addressText,
      if (loc.municipalityId != null) 'municipalityId': loc.municipalityId,
      if (loc.localityId != null) 'localityId': loc.localityId,
    });
    lastPinUndoPersonId = null;
    lastPinUndoLocation = null;
    _clearPinReverseState();
    replaceSelected(updated);
    return updated;
  }

  void clearSelection() {
    _resetPinDrag();
    selected = null;
    nearby = null;
    notifyListeners();
  }

  Future<void> searchNearby(int radius, {int page = 1}) async {
    final p = selected;
    if (p == null) return;
    loadingNearby = true;
    nearbyError = null;
    notifyListeners();
    try {
      nearby = await persons.nearby(p.id, radius, groups: _groupsParam, page: page);
      final point = p.location?.point;
      if (point != null) centerOn(point, _zoomForRadius(radius));
    } on ApiException catch (e) {
      nearbyError = e.userMessage;
    }
    loadingNearby = false;
    notifyListeners();
  }

  static double _zoomForRadius(int r) =>
      r <= 100 ? 17.5 : r <= 250 ? 16.5 : r <= 500 ? 15.5 : r <= 1000 ? 14.5 : r <= 2000 ? 13.5 : 12;

  void setProvisional(LatLng? p, {GeocodeResult? source, bool center = false}) {
    provisional = p;
    provisionalSource = source;
    if (center && p != null) centerOn(p, const {'dwelling', 'poi'}.contains(source?.granularity) ? 18 : 16);
    notifyListeners();
  }

  void setPickMode(bool v) {
    pickMode = v;
    notifyListeners();
  }

  // --- Dibujo de zonas ------------------------------------------------------
  void startDrawing(DrawTool t) {
    selectedZone = null;
    drawing.start(t);
    notifyListeners();
  }

  void cancelDrawing() {
    drawing.cancel();
    notifyListeners();
  }

  void undoVertex() {
    drawing.undoVertex();
    notifyListeners();
  }

  /// Toque sobre el mapa: primero dibujo, luego selección de zona/persona.
  Future<void> onMapTap(LatLng p) async {
    if (drawing.isDrawing) {
      final finished = drawing.onMapTap(p);
      notifyListeners();
      if (finished) await onZoneDrawn();
      return;
    }
    if (pickMode || pickForPerson != null) {
      setProvisional(p);
      notifyListeners();
      return;
    }
    await selectZoneAt(p);
  }

  /// Vista previa del dibujo al mover el puntero (web/escritorio).
  void onMapHover(LatLng? p) {
    drawing.onMapHover(p);
    notifyListeners();
  }

  /// El dibujo terminó: deja la geometría lista para el diálogo de zona.
  Future<void> onZoneDrawn() async {
    pendingZoneSpec = drawing.finishSpec();
    if (pendingZoneSpec == null) drawing.cancel();
    notifyListeners();
  }

  /// Selección de zona por punto tocado: pregunta al servidor qué zonas hay.
  Future<void> selectZoneAt(LatLng p) async {
    try {
      final found = await zonesRepo.containing(p);
      if (found.isEmpty) {
        clearZoneSelection();
        return;
      }
      await selectZone(found.first, center: false);
    } on ApiException catch (e) {
      if (!e.isForbidden) mapError = e.message;
      notifyListeners();
    }
  }

  Future<void> selectZone(Zone z, {bool center = true}) async {
    final generation = ++_zoneDetailGeneration;
    selectedZone = z;
    zonePersons = const [];
    zonePersonnel = const [];
    zonePasses = const [];
    zonePersonsState = ZoneDetailState.loading;
    zonePersonnelState = ZoneDetailState.loading;
    zonePassesState = ZoneDetailState.loading;
    loadingZoneDetail = true;
    notifyListeners();
    if (center) {
      final c = z.isCircle ? z.center : _centroid(z.vertices);
      if (c != null) centerOn(c, 14);
    }
    var personsResult = <ZonePerson>[];
    var personnelResult = <ZonePersonnelItem>[];
    var passesResult = <Pass>[];
    Future<ZoneDetailState> load(Future<void> Function() action) async {
      try {
        await action();
        return ZoneDetailState.available;
      } on ApiException catch (e) {
        return e.isForbidden ? ZoneDetailState.forbidden : ZoneDetailState.error;
      } catch (_) {
        return ZoneDetailState.error;
      }
    }
    final states = await Future.wait([
      load(() async {
        final page = await zonesRepo.persons(z.id);
        personsResult = ((page['items'] as List<dynamic>?) ?? const [])
            .cast<Map<String, dynamic>>().map(ZonePerson.fromJson).toList();
      }),
      load(() async {
        final page = await zonesRepo.personnel(z.id);
        personnelResult = ((page['items'] as List<dynamic>?) ?? const [])
            .cast<Map<String, dynamic>>().map(ZonePersonnelItem.fromJson).toList();
      }),
      load(() async {
        final page = await zonesRepo.passes(z.id);
        passesResult = ((page['items'] as List<dynamic>?) ?? const [])
            .cast<Map<String, dynamic>>().map(Pass.fromJson).toList();
      }),
    ]);
    if (generation != _zoneDetailGeneration) return;
    zonePersons = personsResult;
    zonePersonnel = personnelResult;
    zonePasses = passesResult;
    zonePersonsState = states[0];
    zonePersonnelState = states[1];
    zonePassesState = states[2];
    loadingZoneDetail = false;
    notifyListeners();
  }

  void clearZoneSelection() {
    _zoneDetailGeneration++;
    loadingZoneDetail = false;
    selectedZone = null;
    zonePersons = const [];
    zonePersonnel = const [];
    zonePasses = const [];
    notifyListeners();
  }

  /// Recarga una zona tras editarla o asignar personas.
  Future<void> reloadZone(String id) async {
    await refreshZones();
    final z = zones.where((x) => x.id == id).firstOrNull ?? selectedZone;
    if (z != null) await selectZone(z, center: false);
  }

  static LatLng? _centroid(List<LatLng> verts) {
    if (verts.isEmpty) return null;
    var lat = 0.0;
    var lon = 0.0;
    for (final v in verts) {
      lat += v.latitude;
      lon += v.longitude;
    }
    return LatLng(lat / verts.length, lon / verts.length);
  }

  @override
  void dispose() {
    _zoneDetailGeneration++;
    _debounce?.cancel();
    _pinReverseTimer?.cancel();
    pinFocusNode.dispose();
    unawaited(_center.close());
    drawing.dispose();
    super.dispose();
  }
}
