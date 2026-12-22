import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';

import '../../core/net/api_exception.dart';
import '../persons/person.dart';
import 'quality_repository.dart';

/// Comparación preliminar; la consulta opcional al servidor no modifica datos
/// y tampoco es una vista previa completa ni autorización de fusión.
class DuplicateComparisonDialog extends StatefulWidget {
  const DuplicateComparisonDialog({super.key, required this.pair, required this.repo});

  final DuplicatePair pair;
  final QualityRepository repo;

  @override
  State<DuplicateComparisonDialog> createState() => _DuplicateComparisonDialogState();
}

class _DuplicateComparisonDialogState extends State<DuplicateComparisonDialog> {
  bool _loading = false;
  bool _onlyReviewFields = false;
  String? _reviewError;
  String? _survivorId;
  Map<String, dynamic>? _review;

  Future<void> _loadReview() async {
    setState(() { _loading = true; _review = null; _reviewError = null; });
    try {
      final result = await widget.repo.preliminaryReview(
        widget.pair.a.id, widget.pair.b.id, survivorId: _survivorId,
      );
      if (mounted) setState(() => _review = result);
    } on ApiException catch (e) {
      if (mounted) setState(() => _reviewError = e.userMessage);
    } catch (_) {
      if (mounted) setState(() => _reviewError = 'No se pudo obtener el diagnóstico.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  static String _value(String? value) {
    final v = value?.trim() ?? '';
    return v.isEmpty ? 'Sin dato visible' : v;
  }

  String _groups(Person person) {
    if (person.groups.isEmpty) return 'Sin ${context.watch<AuthController?>()?.user?.groupTerms.lowerPlural ?? 'grupos'} visibles';
    final groups = [...person.groups]..sort();
    return groups.join(', ');
  }

  Widget _field(String label, String a, String b, {bool? different, String? comparisonLabel}) {
    final valuesDiffer = different ?? (a != b);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFE3E9EB))),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold))),
          if (comparisonLabel != null || valuesDiffer)
            Flexible(child: Text(comparisonLabel ?? 'Valores distintos', textAlign: TextAlign.end,
                style: const TextStyle(fontSize: 11, color: Color(0xFF925D0C)))),
        ]),
        const SizedBox(height: 6),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: SelectableText('A: $a')),
          const SizedBox(width: 16),
          Expanded(child: SelectableText('B: $b')),
        ]),
      ]),
    );
  }

  static const _flagLabels = <String, String>{
    'both-photos': 'Ambas fichas tienen foto: revisar y conservar las dos.',
    'both-locations': 'Ambas fichas tienen ubicación: revisar ambas.',
    'both-inmates': 'Ambas fichas tienen registro de interno: revisar ambos.',
    'related-passes': 'Hay pases relacionados: revisar todas sus referencias.',
    'related-zones': 'Hay zonas relacionadas: revisar sus membresías.',
    'different-groups': 'Los grupos son distintos: revisar permisos y membresías.',
    'different-consent': 'El consentimiento o su fecha son distintos.',
    'different-visibility': 'La visibilidad de las fichas es distinta.',
    'different-retention': 'El plazo de conservación es distinto.',
  };

  static const _fieldLabels = <String, String>{
    'code': 'Código', 'given_names': 'Nombres', 'family_names': 'Apellidos',
    'phone': 'Teléfono', 'notes': 'Notas', 'cdr': 'CDR', 'defense_zone': 'Zona de defensa',
    'is_synthetic': 'Datos sintéticos', 'visibility': 'Visibilidad',
    'consent_status': 'Consentimiento', 'consent_recorded_at': 'Fecha de consentimiento',
    'data_source': 'Origen', 'retention_until': 'Conservación hasta',
  };

  Widget _planSummary(Map<String, dynamic> plan) {
    String presence(String key) => switch (plan[key]) {
      'none' => 'Ninguna de las dos',
      'survivor-only' => 'Solo la ficha propuesta',
      'other-only' => 'Solo la otra ficha',
      'both' => 'Ambas: conservación por resolver',
      _ => 'No disponible',
    };
    final groups = ((plan['groupsToReview'] as List<dynamic>?) ?? const []).join(', ');
    final proposed = _survivorId == widget.pair.a.id ? 'A' : 'B';
    return Column(key: const Key('quality-hypothetical-plan'),
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Simulación: ficha $proposed propuesta como principal',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        const Text('No se ejecuta ninguna operación y no se ha decidido qué conservar.',
            style: TextStyle(fontSize: 12)),
        Text('${context.watch<AuthController?>()?.user?.groupTerms.plural ?? 'Grupos'} a revisar: ${groups.isEmpty ? 'ninguno visible' : groups}'),
        Text('Foto: ${presence('photo')}'),
        Text('Ubicación: ${presence('location')}'),
        Text('Interno: ${presence('inmate')}'),
        const Text('Las zonas y pases se revisan por separado; un pase cruzado puede '
            'aparecer en ambos conteos.', style: TextStyle(fontSize: 12)),
      ]);
  }

  static const _comparisonLabels = <String, String>{
    'both-missing': 'Sin datos en ambas',
    'only-a': 'Solo A tiene dato',
    'only-b': 'Solo B tiene dato',
    'different': 'Valores distintos',
  };

  Widget _reviewSummary(Map<String, dynamic> data) {
    String describe(String side) {
      final entry = data[side] as Map<String, dynamic>;
      String yes(String key) => entry[key] == true ? 'sí' : 'no';
      return '$side · Foto: ${yes('hasPhoto')} · Ubicación: ${yes('hasLocation')} · '
          'Interno: ${yes('hasInmate')} · Zonas: ${entry['zoneCount']} · '
          'Pases relacionados: ${entry['relatedPassCount']}';
    }
    final flags = ((data['reviewFlags'] as List<dynamic>?) ?? const []).cast<String>();
    final fields = ((data['fields'] as List<dynamic>?) ?? const []).cast<Map<String, dynamic>>();
    final plan = data['plan'];
    String display(Object? value) => value == null || (value is String && value.trim().isEmpty)
        ? 'Sin dato' : value.toString();
    // El servidor anterior no envía comparison; no ocultar sus campos por defecto.
    bool needsReview(Map<String, dynamic> field) => switch (field['comparison']) {
      'same' || 'both-missing' => false,
      _ => true,
    };
    final reviewCount = fields.where(needsReview).length;
    return Column(key: const Key('quality-server-review-result'),
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Diagnóstico parcial del servidor', style: TextStyle(fontWeight: FontWeight.bold)),
        Text(describe('a')),
        Text(describe('b')),
        const Text('No compara el contenido de fotos, ubicaciones, zonas, internos ni pases. '
            'No habilita una fusión y puede quedar desactualizado.', style: TextStyle(fontSize: 12)),
        if (plan is Map<String, dynamic> && plan['hypothetical'] == true && plan['canExecute'] == false) ...[
          const SizedBox(height: 8),
          _planSummary(plan),
        ],
        if (flags.isNotEmpty) ...[
          const SizedBox(height: 8),
          const Text('Aspectos que requieren revisión', style: TextStyle(fontWeight: FontWeight.bold)),
          for (final flag in flags) Text('• ${flag == 'different-groups' ? 'Los ${context.watch<AuthController?>()?.user?.groupTerms.lowerPlural ?? 'grupos'} son distintos: revisar permisos y membresías.' : (_flagLabels[flag] ?? flag)}'),
        ],
        const SizedBox(height: 8),
        const Text('Datos en el momento de la consulta al servidor',
            style: TextStyle(fontWeight: FontWeight.bold)),
        Text('$reviewCount de ${fields.length} campos visibles requieren revisión',
            key: const Key('quality-review-field-count')),
        FilterChip(
          key: const Key('quality-review-only-differences'),
          label: const Text('Mostrar solo campos por revisar'),
          selected: _onlyReviewFields,
          onSelected: (selected) => setState(() => _onlyReviewFields = selected),
        ),
        const Text('La comparación es exacta, sin normalizar nombres o teléfonos. '
            'No verifica la identidad ni revisa fotos, ubicaciones o relaciones.',
            style: TextStyle(fontSize: 12)),
        if (_onlyReviewFields && reviewCount == 0)
          const Text('No hay campos visibles por revisar en esta comparación parcial.'),
        for (final field in fields.where((field) => !_onlyReviewFields || needsReview(field)))
          _field(_fieldLabels[field['field']] ?? field['field'].toString(),
              display(field['a']), display(field['b']), different: field['different'] == true,
              comparisonLabel: _comparisonLabels[field['comparison']]),
      ]);
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.pair.a;
    final b = widget.pair.b;
    return AlertDialog(
      key: const Key('quality-compare-dialog'),
      title: const Text('Comparar fichas'),
      content: SizedBox(
        width: 600,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Comparación preliminar y de solo lectura. No modifica ni fusiona fichas.'),
            const SizedBox(height: 8),
            const Text(
              'Muestra solo datos visibles cargados en el informe, que pueden haber cambiado. '
              'No incluye fotos, pases, zonas ni todos los datos. Abra las fichas para revisarlas.',
              key: Key('quality-compare-limitations'),
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 8),
            const Text('Proponer ficha principal (solo para simular):',
                style: TextStyle(fontWeight: FontWeight.bold)),
            Wrap(spacing: 8, children: [
              for (final entry in [('a', a), ('b', b)])
                ChoiceChip(
                  key: Key('quality-simulate-${entry.$1}'),
                  label: Text('${entry.$1.toUpperCase()}: ${entry.$2.code}'),
                  selected: _survivorId == entry.$2.id,
                  onSelected: _loading ? null : (selected) => setState(() {
                    _survivorId = selected ? entry.$2.id : null;
                    _review = null;
                    _reviewError = null;
                  }),
                ),
            ]),
            const Text('La elección no guarda cambios ni confirma una fusión.', style: TextStyle(fontSize: 12)),
            OutlinedButton.icon(
              key: const Key('quality-server-review'),
              onPressed: _loading ? null : _loadReview,
              icon: const Icon(Icons.fact_check_outlined),
              label: Text(_loading ? 'Consultando…' : 'Consultar diagnóstico del servidor'),
            ),
            const Text('Solo superadministrador. Consulta parcial y de solo lectura.',
                style: TextStyle(fontSize: 12)),
            if (_reviewError != null)
              Text(_reviewError!, key: const Key('quality-server-review-error'),
                  style: const TextStyle(color: Colors.red)),
            if (_review != null) _reviewSummary(_review!),
            const SizedBox(height: 8),
            const Text('Datos cargados anteriormente en el informe',
                style: TextStyle(fontWeight: FontWeight.bold)),
            _field('Código', _value(a.code), _value(b.code)),
            _field('Nombres', _value(a.givenNames), _value(b.givenNames)),
            _field('Apellidos', _value(a.familyNames), _value(b.familyNames)),
            _field('Teléfono', _value(a.phone), _value(b.phone)),
            _field('Dirección visible', _value(a.location?.addressText), _value(b.location?.addressText)),
            _field('${context.watch<AuthController?>()?.user?.groupTerms.plural ?? 'Grupos'} visibles', _groups(a), _groups(b)),
            _field('Origen', _value(a.dataSource), _value(b.dataSource)),
            _field('Consentimiento', _value(a.consentStatus), _value(b.consentStatus)),
          ]),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('quality-compare-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}
