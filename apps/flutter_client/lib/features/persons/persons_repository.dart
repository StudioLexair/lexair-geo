import 'dart:typed_data';

import '../../core/net/api_client.dart';
import '../auth/user_profile.dart';
import 'photo_cache.dart';
import 'person.dart';

class NearbyResult {
  const NearbyResult({required this.origin, required this.radiusM, required this.page,
      required this.distancesRounded});
  final Person origin;
  final int radiusM;
  final PageResult<Person> page;
  final bool distancesRounded;
}

/// Página de la cola de verificación con los conteos de ambos estados.
class VerificationQueuePage {
  const VerificationQueuePage({required this.page, required this.pending, required this.rejected});
  final PageResult<Person> page;
  final int pending;
  final int rejected;
}

/// Resultado de verificar/rechazar en lote.
class VerifyBatchResult {
  const VerifyBatchResult({required this.updated, required this.skipped});
  final int updated;
  final int skipped;
}

class RadiusOptions {
  const RadiusOptions({required this.presets, required this.customAllowed, required this.maxCustom});
  final List<int> presets;
  final bool customAllowed;
  final int maxCustom;
}

/// Coincidencia orientativa por nombre; no demuestra que sea la misma persona.
class PersonSuggestion {
  const PersonSuggestion({required this.id, required this.code, required this.givenNames,
    required this.familyNames, required this.isActive});
  final String id;
  final String code;
  final String givenNames;
  final String familyNames;
  final bool isActive;

  factory PersonSuggestion.fromJson(Map<String, dynamic> j) => PersonSuggestion(
    id: j['id'] as String, code: j['code'] as String,
    givenNames: j['givenNames'] as String, familyNames: j['familyNames'] as String,
    isActive: j['isActive'] == true,
  );
}

/// Elemento de revisión devuelto por el servidor para una acción en lote.
class BatchPerson {
  const BatchPerson({required this.id, required this.code, required this.name,
    required this.active, required this.revision});
  final String id;
  final String code;
  final String name;
  final bool active;
  final String revision;

  factory BatchPerson.fromJson(Map<String, dynamic> j) => BatchPerson(
    id: j['id'] as String, code: j['code'] as String, name: j['name'] as String,
    active: j['active'] as bool, revision: j['revision'] as String,
  );
}

class PersonsRepository {
  PersonsRepository(this._api);
  final ApiClient _api;

  /// Cambios confirmados por este cliente; no incluye otros puestos.
  Stream<void> get dataChanges => _api.dataChanges;

  Future<PageResult<Person>> search({
    String? q,
    String? groups,
    int? municipalityId,
    String status = 'active',
    String? validation,
    String? onPass,
    int page = 1,
    int pageSize = 50,
  }) async {
    final j = await _api.getJson('/persons', {
      'q': q, 'groups': groups, 'municipalityId': municipalityId, 'status': status,
      'validation': validation, 'onPass': onPass, 'page': page, 'pageSize': pageSize,
    });
    return PageResult.fromJson(j, Person.fromJson);
  }

  /// Solo por nombre y dentro de las fichas visibles al usuario.
  Future<List<PersonSuggestion>> suggestDuplicates(String givenNames, String familyNames) async {
    final j = await _api.postJson('/persons/duplicate-suggestions', {
      'givenNames': givenNames, 'familyNames': familyNames,
    });
    return ((j['items'] as List<dynamic>?) ?? const [])
        .cast<Map<String, dynamic>>().map(PersonSuggestion.fromJson).toList();
  }

  /// La revisión no escribe; el servidor vuelve a autorizar al confirmar.
  Future<List<BatchPerson>> previewActiveBatch(List<String> ids, bool active) async {
    final j = await _api.postJson('/persons/batch-preview', {'ids': ids, 'active': active});
    final items = (j['items'] as List<dynamic>).cast<Map<String, dynamic>>()
        .map(BatchPerson.fromJson).toList();
    if (j['active'] != active || items.length != ids.length ||
        items.map((p) => p.id).toSet().length != ids.length ||
        items.any((p) => !ids.contains(p.id) || p.active == active || p.revision.isEmpty)) {
      throw const FormatException('Revisión de lote incoherente');
    }
    return items;
  }

  Future<int> applyActiveBatch(List<BatchPerson> items, bool active) async {
    final j = await _api.postJson('/persons/batch-active', {
      'active': active,
      'items': [for (final p in items) {'id': p.id, 'revision': p.revision}],
    });
    final updated = (j['updated'] as num).toInt();
    if (updated != items.length) throw const FormatException('Resultado de lote incoherente');
    return updated;
  }

  /// Historial limitado a metadatos de auditoría; no contiene valores anteriores.
  Future<Map<String, dynamic>> history(String personId, {String? beforeId}) =>
      _api.getJson('/persons/$personId/history', {'beforeId': beforeId});

  Future<Person> get(String id) async => Person.fromJson(await _api.getJson('/persons/$id'));

  Future<Person> create(Map<String, dynamic> body) async =>
      Person.fromJson(await _api.postJson('/persons', body));

  Future<Person> update(String id, Map<String, dynamic> body) async =>
      Person.fromJson(await _api.patchJson('/persons/$id', body));

  /// Fotografía de la persona (jpeg/png/webp, máx. 3 MB).
  Future<void> uploadPhoto(String id, List<int> bytes, String mime) async {
    final r = await _api.putBytes('/persons/$id/photo', bytes, mime);
    PhotoCache.I.invalidate(id, Uint8List.fromList(bytes));
    assert(r.isNotEmpty);
  }

  Future<void> removePhoto(String id) async {
    await _api.deleteJson('/persons/$id/photo');
    PhotoCache.I.invalidate(id, null);
  }

  Future<Person> setActive(String id, bool active) async => Person.fromJson(
      await _api.postJson('/persons/$id/${active ? 'reactivate' : 'deactivate'}'));

  Future<Person> setGroups(String id, List<String> groups) async =>
      Person.fromJson(await _api.putJson('/persons/$id/groups', {'groups': groups}));

  /// Grupos que el usuario puede consultar (origen A/B y, si los hay, los
  /// creados con nombre). El formulario de persona los pide al abrirse para
  /// no quedarse con la foto fija de la sesión.
  Future<List<GroupInfo>> listGroups() async {
    final j = await _api.getJson('/groups');
    return ((j['items'] as List<dynamic>?) ?? const [])
        .cast<Map<String, dynamic>>()
        .map(GroupInfo.fromJson)
        .toList();
  }

  /// Crea (o devuelve si ya existe) un grupo con el nombre visible que
  /// escriba el usuario, p. ej. «Estudiantes». Requiere `groups.manage`.
  Future<GroupInfo> createGroup(String name) async =>
      GroupInfo.fromJson(await _api.postJson('/groups', {'name': name.trim()}));

  Future<Person> setLocation(String id, Map<String, dynamic> body) async =>
      Person.fromJson(await _api.putJson('/persons/$id/location', body));

  Future<Person> verifyLocation(String id, {String status = 'validated',
      String precision = 'exact_verified', String? reason}) async =>
      Person.fromJson(await _api.postJson('/persons/$id/location/verify', {
        'status': status,
        'precisionLevel': precision,
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      }));

  /// Cola de verificación (VIG-10): pendientes o rechazadas, lo más antiguo
  /// primero. Requiere `locations.verify`.
  Future<VerificationQueuePage> verificationQueue({
    String status = 'pending',
    int? municipalityId,
    String? coordSource,
    double? maxConfidence,
    String? q,
    int page = 1,
    int pageSize = 50,
  }) async {
    final j = await _api.getJson('/locations/verification-queue', {
      'status': status,
      'municipalityId': municipalityId,
      'coordSource': coordSource,
      'maxConfidence': maxConfidence,
      'q': q,
      'page': page,
      'pageSize': pageSize,
    });
    return VerificationQueuePage(
      page: PageResult.fromJson(j, Person.fromJson),
      pending: (j['pending'] as num?)?.toInt() ?? 0,
      rejected: (j['rejected'] as num?)?.toInt() ?? 0,
    );
  }

  /// Verifica o rechaza en bloque (máx. 100 por envío, VIG-10/VIG-16).
  Future<VerifyBatchResult> verifyBatch(List<String> ids,
      {String status = 'validated', String precision = 'exact_verified', String? reason}) async {
    final j = await _api.postJson('/locations/verify-batch', {
      'ids': ids,
      'status': status,
      'precisionLevel': precision,
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    });
    return VerifyBatchResult(
      updated: (j['updated'] as num?)?.toInt() ?? 0,
      skipped: (j['skipped'] as num?)?.toInt() ?? 0,
    );
  }

  Future<RadiusOptions> radii() async {
    final j = await _api.getJson('/proximity/radii');
    return RadiusOptions(
      presets: ((j['presets'] as List<dynamic>?) ?? const []).map((e) => (e as num).toInt()).toList(),
      customAllowed: j['customAllowed'] == true,
      maxCustom: (j['maxCustom'] as num?)?.toInt() ?? 0,
    );
  }

  Future<NearbyResult> nearby(String id, int radius, {String? groups, int page = 1,
      int pageSize = 50}) async {
    final j = await _api.getJson('/persons/$id/nearby',
        {'radius': radius, 'groups': groups, 'page': page, 'pageSize': pageSize});
    return NearbyResult(
      origin: Person.fromJson(j['origin'] as Map<String, dynamic>),
      radiusM: (j['radiusM'] as num).toInt(),
      page: PageResult.fromJson(j, Person.fromJson),
      distancesRounded: j['distancesRounded'] == true,
    );
  }
}
