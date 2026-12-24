import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';

import '../../core/net/api_exception.dart';
import 'persons_repository.dart';

/// Auditoría limitada: no es un historial completo ni incluye valores previos.
class PersonHistoryPanel extends StatefulWidget {
  const PersonHistoryPanel({super.key, required this.personId, required this.repo});
  final String personId;
  final PersonsRepository repo;

  @override
  State<PersonHistoryPanel> createState() => _PersonHistoryPanelState();
}

class _PersonHistoryPanelState extends State<PersonHistoryPanel> {
  Future<Map<String, dynamic>>? _history;
  String? _beforeId;
  static const _actions = {
    'person.create': 'Ficha creada', 'person.update': 'Edición de datos',
    'person.deactivate': 'Ficha desactivada', 'person.reactivate': 'Ficha reactivada',
    'person.groups_set': 'Grupos modificados', 'person.photo.set': 'Foto actualizada',
    'person.photo.delete': 'Foto eliminada', 'person.import': 'Ficha importada o actualizada',
    'location.set': 'Ubicación actualizada', 'location.verify': 'Ubicación revisada',
    'location.delete': 'Ubicación eliminada',
  };
  static const _fields = {
    'givenNames': 'nombres', 'familyNames': 'apellidos', 'phone': 'teléfono',
    'notes': 'notas', 'cdr': 'CDR', 'defenseZone': 'zona de defensa',
    'visibility': 'visibilidad', 'consentStatus': 'consentimiento',
    'dataSource': 'fuente', 'retentionUntil': 'fecha de retención',
  };

  @override
  Widget build(BuildContext context) => Card(child: Padding(
    padding: const EdgeInsets.all(12),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Historial de la ficha', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 4),
      const Text('Muestra acciones y campos registrados, que pueden incluir datos sin cambios. No guarda valores anteriores ni incluye todos los cambios.'),
      TextButton.icon(
        key: const Key('person-history-load'), icon: const Icon(Icons.history),
        label: Text(_history == null ? 'Consultar historial' : 'Actualizar historial'),
        onPressed: () => setState(() { _beforeId = null; _history = widget.repo.history(widget.personId); }),
      ),
      if (_history != null) FutureBuilder<Map<String, dynamic>>(
        future: _history,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const LinearProgressIndicator();
          if (snap.hasError) {
            final error = snap.error;
            return Text(error is ApiException ? error.userMessage : 'No se pudo cargar el historial.');
          }
          final result = snap.data ?? const <String, dynamic>{};
          final items = (result['items'] as List<dynamic>?) ?? const [];
          if (items.isEmpty) return const Text('No hay acciones registradas de este tipo.');
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_beforeId == null ? 'Acciones más recientes (hasta 100).' : 'Acciones anteriores (hasta 100).'),
            if (_beforeId != null)
              TextButton(key: const Key('person-history-recent'),
                onPressed: () => setState(() { _beforeId = null; _history = widget.repo.history(widget.personId); }),
                child: const Text('Volver a las más recientes')),
            if (result['nextBeforeId'] is String)
              TextButton(key: const Key('person-history-older'),
                onPressed: () => setState(() {
                  _beforeId = result['nextBeforeId'] as String;
                  _history = widget.repo.history(widget.personId, beforeId: _beforeId);
                }), child: const Text('Ver acciones anteriores')),
            for (final raw in items)
              if (raw is Map<String, dynamic>)
                ListTile(
                  dense: true,
                  title: Text(raw['action'] == 'person.groups_set'
                      ? '${context.watch<AuthController?>()?.user?.groupTerms.plural ?? 'Grupos'} modificados'
                      : (_actions[raw['action']] ?? 'Acción registrada')),
                  subtitle: Text([
                    '${raw['occurredAt'] ?? 'Fecha desconocida'} · ${raw['actor'] ?? 'Usuario desconocido'}',
                    if (raw['fields'] is List && (raw['fields'] as List).isNotEmpty)
                      'Campos registrados: ${(raw['fields'] as List).map((f) => _fields[f] ?? 'otro').join(', ')}',
                  ].join('\n')),
                ),
          ]);
        },
      ),
    ]),
  ));
}
