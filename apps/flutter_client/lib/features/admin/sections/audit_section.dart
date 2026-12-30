import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/state/connection_monitor.dart';
import '../../../core/net/api_exception.dart';
import '../admin_repository.dart';
import '../admin_widgets.dart';

/// 15. Auditoría (solo lectura, paginada y filtrable).
class AuditSection extends StatefulWidget {
  const AuditSection({super.key, required this.repo});
  final AdminRepository repo;

  @override
  State<AuditSection> createState() => _AuditSectionState();
}

class _AuditSectionState extends State<AuditSection> {
  final _action = TextEditingController();
  final _actor = TextEditingController();
  int _page = 1;
  int _generation = 0;
  String? _appliedAction;
  String? _appliedActor;
  Json? _data;
  String? _error;
  Timer? _timer;
  bool _active = false;
  bool _busy = false;
  bool _refreshAfterFlight = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.of(context);
    if (active == _active) return;
    _active = active;
    _timer?.cancel();
    if (active) {
      if (_busy) {
        _refreshAfterFlight = true;
      } else {
        unawaited(_refresh());
      }
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => unawaited(_refresh()));
    } else {
      _refreshAfterFlight = false;
    }
  }

  @override
  void didUpdateWidget(covariant AuditSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repo != widget.repo) {
      _generation++;
      _data = null;
      _error = null;
      if (_busy) {
        _refreshAfterFlight = true;
      } else if (_active) {
        unawaited(_refresh());
      }
    }
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    _action.dispose();
    _actor.dispose();
    super.dispose();
  }

  void _apply([int page = 1]) {
    String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    setState(() {
      _page = page;
      _appliedAction = opt(_action);
      _appliedActor = opt(_actor);
      _generation++;
      _data = null;
      _error = null;
    });
    if (_busy) {
      _refreshAfterFlight = true;
    } else {
      unawaited(_refresh());
    }
  }

  Future<void> _refresh() async {
    if (!_active || _busy) return;
    _busy = true;
    final generation = _generation;
    try {
      final result = await widget.repo.audit({
        'action': _appliedAction, 'actor': _appliedActor, 'page': _page, 'pageSize': 50,
      });
      if (mounted && generation == _generation) setState(() { _data = result; _error = null; });
    } on ApiException catch (e) {
      if (mounted && generation == _generation) {
        setState(() {
          if (e.isUnauthorized || e.isForbidden) _data = null;
          _error = e.userMessage;
        });
      }
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _error = 'No se pudo cargar la auditoría.');
    } finally {
      _busy = false;
      if (mounted && _active && _refreshAfterFlight) {
        _refreshAfterFlight = false;
        unawaited(_refresh());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final items = data == null ? <Json>[] : itemsOf(data);
    final total = (data?['total'] as num?)?.toInt() ?? 0;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
        child: Row(children: [
          Text('Auditoría', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(width: 24),
          SizedBox(width: 180, child: TextField(controller: _action, onSubmitted: (_) => _apply(),
              decoration: const InputDecoration(isDense: true, labelText: 'Acción (prefijo)'))),
          const SizedBox(width: 12),
          SizedBox(width: 160, child: TextField(controller: _actor, onSubmitted: (_) => _apply(),
              decoration: const InputDecoration(isDense: true, labelText: 'Usuario'))),
          IconButton(icon: const Icon(Icons.filter_alt_outlined), tooltip: 'Filtrar', onPressed: _apply),
          IconButton(icon: const Icon(Icons.refresh), tooltip: 'Actualizar auditoría', onPressed: () => _apply(_page)),
        ]),
      ),
      const _ConnectionEvents(),
      if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(
        data == null ? _error! : 'No se pudo actualizar; se muestran datos anteriores: $_error',
        style: const TextStyle(color: Colors.red))),
      Expanded(child: data == null
        ? Center(child: _error == null ? const CircularProgressIndicator() : const Text('Sin datos disponibles.'))
        : Column(children: [
            Expanded(child: ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final a = items[i];
                return ExpansionTile(
                  key: ValueKey('audit-${a['id']}'),
                  leading: Icon(a['success'] == false ? Icons.error_outline : Icons.check_circle_outline,
                      color: a['success'] == false ? Colors.red : Colors.green, size: 18),
                  title: Text('${a['action']}  ·  ${a['actor'] ?? 'sistema'}'),
                  subtitle: Text([
                    _dateWithSeconds(a['occurredAt']),
                    if (a['entityType'] != null) '${a['entityType']} ${a['entityId'] ?? ''}',
                    a['success'] == false ? 'Fallida' : 'Correcta',
                  ].join(' · ')),
                  children: [Padding(padding: const EdgeInsets.all(16), child: SelectableText([
                    if (a['ip'] != null) 'IP: ${a['ip']}',
                    if (a['details'] != null) 'Detalles: ${const JsonEncoder.withIndent('  ').convert(a['details'])}',
                  ].join('\n')))],
                );
              },
            )),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(icon: const Icon(Icons.chevron_left), onPressed: _page > 1 ? () => _apply(_page - 1) : null),
              Text('Página $_page · $total registro(s)${data['totalIsCapped'] == true ? '+' : ''}'),
              IconButton(icon: const Icon(Icons.chevron_right),
                  onPressed: _page * 50 < total ? () => _apply(_page + 1) : null),
            ]),
          ])),
    ]);
  }
}

String _dateWithSeconds(Object? iso) {
  final d = DateTime.tryParse('$iso')?.toLocal();
  if (d == null) return fmtDate(iso);
  return '${fmtDate(d.toIso8601String())}:${d.second.toString().padLeft(2, '0')}';
}

String _serviceName(ServiceState state) => switch (state) {
  ServiceState.ok => 'disponible',
  ServiceState.degraded => 'degradado',
  ServiceState.down => 'no disponible',
  ServiceState.unknown => 'sin verificar',
};

/// Diagnóstico local incluso si el servidor no se puede contactar. No se
/// mezcla con la auditoría protegida del servidor.
class _ConnectionEvents extends StatelessWidget {
  const _ConnectionEvents();

  @override
  Widget build(BuildContext context) {
    final monitor = context.watch<ConnectionMonitor>();
    final events = monitor.events;
    return ExpansionTile(
      key: const Key('connection-events'),
      title: Text('Conexión de este puesto · ${events.length} cambio(s)'),
      subtitle: Text(monitor.storageWarning ?? (monitor.hasEventStore
          ? 'Solo este puesto; se guardan hasta 1000 cambios. No es la auditoría del servidor.'
          : 'Solo memoria; hasta 1000 cambios. No es la auditoría del servidor.')),
      children: [
        if (events.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('Sin comprobaciones.'))
        else SizedBox(height: 180, child: ListView.builder(
          itemCount: events.length,
          itemBuilder: (_, i) {
            final e = events[i];
            return ListTile(dense: true,
              title: Text('${_dateWithSeconds(e.at.toIso8601String())} · Servidor: ${_serviceName(e.server)}'),
              subtitle: Text([
                'Base de datos: ${_serviceName(e.database)}',
                'Mapas: ${_serviceName(e.tiles)}',
                'Búsqueda: ${_serviceName(e.search)}',
                if (e.reason != null) e.reason!,
              ].join(' · ')),
            );
          },
        )),
      ],
    );
  }
}
