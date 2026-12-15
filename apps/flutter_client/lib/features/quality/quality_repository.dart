import '../../core/net/api_client.dart';
import '../persons/person.dart';

/// Conteo con etiqueta (pendientes por municipio u origen).
class NameCount {
  const NameCount(this.name, this.n);
  final String name;
  final int n;
}

/// Resumen de calidad de datos (VIG-31) sobre las personas visibles:
/// conteos y desgloses de las ubicaciones pendientes.
class QualitySummary {
  const QualitySummary({
    required this.total,
    required this.withLocation,
    required this.validated,
    required this.pending,
    required this.rejected,
    required this.missingPhone,
    required this.missingAddress,
    required this.missingPhoto,
    required this.noLocation,
    required this.duplicatePairs,
    required this.pendingByMunicipality,
    required this.pendingBySource,
    required this.pendingByAgeLt8,
    required this.pendingByAge8to30,
    required this.pendingByAgeGt30,
    required this.failedImportJobs30d,
    required this.importErrorRows30d,
  });

  final int total;
  final int withLocation;
  final int validated;
  final int pending;
  final int rejected;
  final int missingPhone;
  final int missingAddress;
  final int missingPhoto;
  final int noLocation;
  final int duplicatePairs;
  final List<NameCount> pendingByMunicipality;
  final List<NameCount> pendingBySource;
  final int pendingByAgeLt8;
  final int pendingByAge8to30;
  final int pendingByAgeGt30;
  /// Nulo cuando la cuenta no tiene permiso para consultar importaciones.
  final int? failedImportJobs30d;
  final int? importErrorRows30d;

  static int _int(Map<String, dynamic> j, String key) => (j[key] as num?)?.toInt() ?? 0;

  factory QualitySummary.fromJson(Map<String, dynamic> j) {
    List<NameCount> counts(String key, String nameField) =>
        ((j[key] as List<dynamic>?) ?? const [])
            .cast<Map<String, dynamic>>()
            .map((e) => NameCount(e[nameField] as String? ?? '—', (e['n'] as num?)?.toInt() ?? 0))
            .toList();
    final age = (j['pendingByAge'] as Map<String, dynamic>?) ?? const {};
    return QualitySummary(
      total: _int(j, 'total'),
      withLocation: _int(j, 'withLocation'),
      validated: _int(j, 'validated'),
      pending: _int(j, 'pending'),
      rejected: _int(j, 'rejected'),
      missingPhone: _int(j, 'missingPhone'),
      missingAddress: _int(j, 'missingAddress'),
      missingPhoto: _int(j, 'missingPhoto'),
      noLocation: _int(j, 'noLocation'),
      duplicatePairs: _int(j, 'duplicatePairs'),
      pendingByMunicipality: counts('pendingByMunicipality', 'name'),
      pendingBySource: counts('pendingBySource', 'coordSource'),
      pendingByAgeLt8: _int(age, 'lt8'),
      pendingByAge8to30: _int(age, '8to30'),
      pendingByAgeGt30: _int(age, 'gt30'),
      failedImportJobs30d: (j['failedImportJobs30d'] as num?)?.toInt(),
      importErrorRows30d: (j['importErrorRows30d'] as num?)?.toInt(),
    );
  }
}

/// Pareja de fichas probablemente duplicadas (VIG-09, modo informe).
class DuplicatePair {
  const DuplicatePair({required this.score, required this.reasons, required this.a, required this.b});
  final int score;

  /// Códigos de motivos: same-phone, similar-name, similar-address,
  /// similar-code, same-municipality.
  final List<String> reasons;
  final Person a;
  final Person b;
}

/// Cliente de los endpoints de calidad (`/quality/*`), de solo lectura.
class QualityRepository {
  QualityRepository(this._api);

  final ApiClient _api;

  Future<QualitySummary> summary() =>
      _api.getJson('/quality/summary').then(QualitySummary.fromJson);

  /// Diagnóstico parcial y de solo lectura; no autoriza ni ejecuta una fusión.
  Future<Map<String, dynamic>> preliminaryReview(String a, String b, {String? survivorId}) =>
      _api.getJson('/quality/duplicates/review', {
        'a': a, 'b': b, 'survivor': survivorId,
      });

  Future<PageResult<Person>> personsByKind(String kind, {int page = 1, int pageSize = 50}) async {
    final j = await _api.getJson('/quality/persons', {
      'kind': kind,
      'page': page,
      'pageSize': pageSize,
    });
    return PageResult.fromJson(j, Person.fromJson);
  }

  Future<PageResult<DuplicatePair>> duplicates({int page = 1, int pageSize = 50}) async {
    final j = await _api.getJson('/quality/duplicates', {'page': page, 'pageSize': pageSize});
    return PageResult.fromJson(
      j,
      (e) => DuplicatePair(
        score: (e['score'] as num?)?.toInt() ?? 0,
        reasons: ((e['reasons'] as List<dynamic>?) ?? const []).cast<String>(),
        a: Person.fromJson(e['a'] as Map<String, dynamic>),
        b: Person.fromJson(e['b'] as Map<String, dynamic>),
      ),
    );
  }
}
