import 'package:latlong2/latlong.dart';

import '../../core/net/api_client.dart';

class GeocodeResult {
  const GeocodeResult({required this.kind, required this.label, required this.point,
      required this.granularity, required this.suggestedPrecision, required this.confidence,
      required this.source, required this.isSynthetic, this.municipalityId, this.municipality,
      this.localityId, this.locality, this.note});

  final String kind;
  final String label;
  final LatLng point;
  final String granularity;
  final String suggestedPrecision;
  final double confidence;
  final String source;
  final bool isSynthetic;
  final int? municipalityId;
  final String? municipality;
  final int? localityId;
  final String? locality;
  final String? note;

  factory GeocodeResult.fromJson(Map<String, dynamic> j) => GeocodeResult(
    kind: j['kind'] as String,
    label: j['label'] as String,
    point: LatLng((j['lat'] as num).toDouble(), (j['lon'] as num).toDouble()),
    granularity: j['granularity'] as String,
    suggestedPrecision: j['suggestedPrecision'] as String,
    confidence: (j['confidence'] as num).toDouble(),
    source: (j['source'] as String?) ?? '',
    isSynthetic: j['isSynthetic'] == true,
    municipalityId: j['municipalityId'] as int?,
    municipality: j['municipality'] as String?,
    localityId: j['localityId'] as int?,
    locality: j['locality'] as String?,
    note: j['note'] as String?,
  );
}

/// Lugar administrativo devuelto por la geocodificación inversa del servidor:
/// el municipio que contiene el punto y/o la localidad más cercana (≤3 km).
class ReversePlace {
  const ReversePlace({required this.id, required this.name, this.kind, this.distanceM});
  final int id;
  final String name;
  final String? kind;
  final int? distanceM;

  factory ReversePlace.fromJson(Map<String, dynamic> j) => ReversePlace(
    id: (j['id'] as num).toInt(),
    name: j['name'] as String,
    kind: j['kind'] as String?,
    distanceM: (j['distanceM'] as num?)?.toInt(),
  );
}

/// Dirección del catálogo local más cercana al punto (≤300 m del servidor).
class ReverseAddress {
  const ReverseAddress({required this.id, required this.label, required this.granularity,
      this.distanceM});
  final int id;
  final String label;
  final String granularity;
  final int? distanceM;

  factory ReverseAddress.fromJson(Map<String, dynamic> j) => ReverseAddress(
    id: (j['id'] as num).toInt(),
    label: j['label'] as String,
    granularity: j['granularity'] as String,
    distanceM: (j['distanceM'] as num?)?.toInt(),
  );
}

/// Resultado tipado de `GET /geocoding/reverse`: todo lo que el servidor
/// puede decir sobre un punto sin inventar nada (cada pieza puede faltar).
class ReverseGeocodeResult {
  const ReverseGeocodeResult({required this.point, this.municipality, this.locality,
      this.nearestAddress});

  final LatLng point;
  final ReversePlace? municipality;
  final ReversePlace? locality;
  final ReverseAddress? nearestAddress;

  /// Dirección legible para mostrar y guardar: calle cercana, localidad y
  /// municipio, sin repetir piezas. `null` si el catálogo no dice nada del
  /// punto (entonces solo quedan las coordenadas).
  String? get displayAddress {
    final parts = <String>[];
    for (final p in [nearestAddress?.label, locality?.name, municipality?.name]) {
      if (p != null && p.isNotEmpty && !parts.contains(p)) parts.add(p);
    }
    return parts.isEmpty ? null : parts.join(', ');
  }

  /// Confianza orientativa según la cercanía de la pieza encontrada.
  /// La ubicación sigue «pendiente de verificar» hasta la acción Verificar.
  double get confidence {
    final d = nearestAddress?.distanceM;
    if (d != null) {
      if (d <= 10) return 0.98;
      if (d <= 30) return 0.95;
      if (d <= 100) return 0.85;
      if (d <= 200) return 0.7;
      return 0.55;
    }
    final ld = locality?.distanceM;
    if (ld != null) {
      if (ld <= 300) return 0.5;
      if (ld <= 1000) return 0.4;
      return 0.3;
    }
    return municipality != null ? 0.15 : 0.05;
  }

  factory ReverseGeocodeResult.fromJson(Map<String, dynamic> j) => ReverseGeocodeResult(
    point: LatLng((j['lat'] as num).toDouble(), (j['lon'] as num).toDouble()),
    municipality: j['municipality'] == null
        ? null
        : ReversePlace.fromJson(j['municipality'] as Map<String, dynamic>),
    locality: j['locality'] == null
        ? null
        : ReversePlace.fromJson(j['locality'] as Map<String, dynamic>),
    nearestAddress: j['nearestAddress'] == null
        ? null
        : ReverseAddress.fromJson(j['nearestAddress'] as Map<String, dynamic>),
  );
}

class Municipality {
  const Municipality({required this.id, required this.name, this.isSynthetic = false});
  final int id;
  final String name;
  final bool isSynthetic;
}

class GeocodingRepository {
  GeocodingRepository(this._api);
  final ApiClient _api;

  Future<List<GeocodeResult>> search(String q, {int? municipalityId}) async {
    final j = await _api.getJson('/geocoding/search', {'q': q, 'municipalityId': municipalityId});
    return ((j['items'] as List<dynamic>?) ?? const [])
        .map((e) => GeocodeResult.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// «¿Qué hay aquí?»: municipio del punto, localidad más cercana y dirección
  /// del catálogo más cercana. Es la base de la actualización automática de
  /// la dirección al mover el pin de una persona.
  Future<ReverseGeocodeResult> reverse(LatLng p) async {
    final j = await _api.getJson('/geocoding/reverse', {'lat': p.latitude, 'lon': p.longitude});
    return ReverseGeocodeResult.fromJson(j);
  }

  Future<List<Municipality>> municipalities() async {
    final j = await _api.getJson('/geocoding/municipalities');
    return ((j['items'] as List<dynamic>?) ?? const [])
        .cast<Map<String, dynamic>>()
        .map((m) => Municipality(id: m['id'] as int, name: m['name'] as String,
            isSynthetic: m['isSynthetic'] == true))
        .toList();
  }
}
