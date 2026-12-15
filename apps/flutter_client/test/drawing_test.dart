import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:lexair_geo/features/map/map_drawing.dart';
import 'package:lexair_geo/features/map/workspace_controller.dart';
import 'package:lexair_geo/features/geocoding/geocoding_repository.dart';
import 'package:lexair_geo/features/map/map_repository.dart';
import 'package:lexair_geo/features/personnel/personnel_repository.dart';
import 'package:lexair_geo/features/passes/passes_repository.dart';
import 'package:lexair_geo/features/persons/person.dart';
import 'package:lexair_geo/features/persons/persons_repository.dart';
import 'package:lexair_geo/features/zones/zones_repository.dart';

import 'fakes.dart';

const _a = LatLng(22.40, -79.95);
const _b = LatLng(22.41, -79.94);
const _c = LatLng(22.39, -79.93);
const _d = LatLng(22.42, -79.92);

void main() {
  group('polígono: cierre manual, nunca automático', () {
    test('los toques añaden vértices pero no cierran al tercero', () {
      final d = DrawingController();
      d.start(DrawTool.polygon);
      expect(d.onMapTap(_a), isFalse);
      expect(d.onMapTap(_b), isFalse);
      expect(d.closePolygon(), isNull, reason: 'con 2 vértices aún no se puede cerrar');
      expect(d.onMapTap(_c), isFalse,
          reason: 'el tercer toque NO debe terminar el dibujo por sí solo');
      expect(d.tool, DrawTool.polygon, reason: 'sigue dibujando hasta que el usuario cierre');
      expect(d.ring.length, 3);
      expect(d.canFinish, isTrue);
    });

    test('tocar de nuevo el primer vértice tampoco cierra', () {
      final d = DrawingController();
      d.start(DrawTool.polygon);
      d.onMapTap(_a);
      d.onMapTap(_b);
      d.onMapTap(_c);
      d.onMapTap(_a); // gesto típico de «cerrar tocando el inicio»
      expect(d.tool, DrawTool.polygon);
      expect(d.ring.length, 4);
    });

    test('closePolygon devuelve la geometría solo cuando se pide', () {
      final d = DrawingController();
      d.start(DrawTool.polygon);
      for (final p in [_a, _b, _c, _d]) {
        d.onMapTap(p);
      }
      final spec = d.closePolygon();
      expect(spec, isNotNull);
      expect(spec!.kind, 'polygon');
      expect(spec.ring, [_a, _b, _c, _d]);
    });

    test('deshacer quita el último vértice antes de cerrar', () {
      final d = DrawingController();
      d.start(DrawTool.polygon);
      d.onMapTap(_a);
      d.onMapTap(_b);
      d.onMapTap(_c);
      d.undoVertex();
      expect(d.ring, [_a, _b]);
      expect(d.canFinish, isFalse);
    });

    test('la vista previa del polígono sigue al cursor sin cerrar', () {
      final d = DrawingController();
      d.start(DrawTool.polygon);
      d.onMapTap(_a);
      d.onMapTap(_b);
      d.onMapHover(_c);
      expect(d.pendingPoint, _c);
      expect(d.tool, DrawTool.polygon);
    });
  });

  group('WorkspaceController (pruebas visuales)', () {
    WorkspaceController controller() {
      final api = FakeApi().client();
      return WorkspaceController(
        maps: MapRepository(api),
        persons: PersonsRepository(api),
        geocoding: GeocodingRepository(api),
        zones: ZonesRepository(api),
        personnel: PersonnelRepository(api),
        passes: PassesRepository(api),
      );
    }

    test('el panel lateral se puede encoger y expandir', () {
      final ws = controller();
      expect(ws.panelCollapsed, isFalse);
      ws.togglePanel();
      expect(ws.panelCollapsed, isTrue);
      ws.setPanelCollapsed(false);
      expect(ws.panelCollapsed, isFalse);
      ws.dispose();
    });

    test('soltar el pin guarda la residencia en ese punto exacto', () async {
      final fake = FakeApi();
      // Respuesta: persona con la ubicación en el punto soltado.
      final body = {
        'id': 'p-1', 'code': 'TST-1', 'givenNames': 'Ficticia', 'familyNames': 'Prueba',
        'groups': ['B', 'ESTUDIANTES'], 'isActive': true, 'isSynthetic': true,
        'visibility': 'normal', 'consentStatus': 'not_required', 'dataSource': 'pruebas',
        'location': {
          'precisionLevel': 'unverified', 'validationStatus': 'pending',
          'addressGranularity': 'dwelling', 'coordSource': 'map_pick', 'exact': true,
          'lat': 22.4125, 'lon': -79.9385, 'addressText': 'Calle ficticia 1',
          'municipality': 'Santa Clara',
        },
      };
      fake.on('PUT /persons/p-1/location', body);
      fake.on('GET /geocoding/reverse', {
        'lat': 22.4125, 'lon': -79.9385, 'municipality': null, 'locality': null,
        'nearestAddress': {'id': 1, 'label': 'Calle ficticia 1', 'granularity': 'street', 'distanceM': 12},
      });
      final api = fake.client();
      final ws = WorkspaceController(
        maps: MapRepository(api),
        persons: PersonsRepository(api),
        geocoding: GeocodingRepository(api),
        zones: ZonesRepository(api),
        personnel: PersonnelRepository(api),
        passes: PassesRepository(api),
      );
      ws.selected = Person.fromJson({
        'id': 'p-1', 'code': 'TST-1', 'givenNames': 'Ficticia', 'familyNames': 'Prueba',
        'groups': ['B'], 'isActive': true, 'isSynthetic': true, 'visibility': 'normal',
        'consentStatus': 'not_required', 'dataSource': 'pruebas',
        'location': {
          'precisionLevel': 'general_area', 'validationStatus': 'pending',
          'addressGranularity': 'municipality', 'coordSource': 'geocoded_address',
          'exact': true, 'lat': 22.40, 'lon': -79.95, 'addressText': 'Calle ficticia 1',
        },
      });

      final updated = await ws.moveSelectedPinTo(const LatLng(22.4125, -79.9385));

      expect(fake.calls, contains('PUT /persons/p-1/location'));
      expect(updated.location?.point, const LatLng(22.4125, -79.9385));
      expect(updated.location?.coordSource, 'map_pick');
      expect(ws.selected?.location?.point, const LatLng(22.4125, -79.9385),
          reason: 'tras soltar, el pin queda donde se soltó');
      ws.dispose();
    });
  });
}
