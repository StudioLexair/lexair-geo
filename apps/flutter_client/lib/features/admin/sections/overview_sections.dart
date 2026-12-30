import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../auth/auth_controller.dart';
import '../../auth/user_profile.dart';
import 'group_terms_dialog.dart';

import '../../../core/util/labels.dart';
import '../../../core/net/api_exception.dart';
import '../admin_repository.dart';
import '../admin_widgets.dart';

/// 1. Resumen: recuentos reales de la base de datos.
class DashboardSection extends StatelessWidget {
  const DashboardSection({super.key, required this.repo});
  final AdminRepository repo;

  @override
  Widget build(BuildContext context) => AsyncSection<Json>(
      changes: repo.api.dataChanges,
    title: 'Resumen',
    load: repo.dashboard,
    builder: (context, d, _) {
      Widget card(String label, Object? v, [IconData icon = Icons.analytics_outlined]) => SizedBox(
        width: 210,
        child: Card(
          child: ListTile(
            leading: Icon(icon),
            title: Text('${v ?? '—'}', style: Theme.of(context).textTheme.headlineSmall),
            subtitle: Text(label),
          ),
        ),
      );
      final byGroup = (d['by_group'] as Map<String, dynamic>?) ?? const {};
      final byPrecision = (d['by_precision'] as Map<String, dynamic>?) ?? const {};
      return ListView(padding: const EdgeInsets.all(16), children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          card('Personas visibles activas', d['persons_active'], Icons.people_outline),
          card('Personas visibles totales', d['persons_total'], Icons.groups_outlined),
          for (final e in byGroup.entries) card('Miembros · ${context.watch<AuthController>().user?.groupDisplay(e.key) ?? e.key}', e.value, Icons.label_outline),
          card('Ubicaciones visibles', d['locations_total'], Icons.place_outlined),
          card('Usuarios activos', d['users_active'], Icons.badge_outlined),
          card('Municipios', d['municipalities'], Icons.map_outlined),
          card('Direcciones/tramos', d['addresses'], Icons.signpost_outlined),
          card('Puntos de interés', d['pois'], Icons.place),
          card('Mis importaciones (7 días)', d['imports_7d'], Icons.upload_file),
        ]),
        if ((d['persons_synthetic'] as num? ?? 0) > 0)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('Atención: ${d['persons_synthetic']} registros son SINTÉTICOS (datos de prueba).',
                style: const TextStyle(color: Colors.orange)),
          ),
        const SizedBox(height: 16),
        Text('Ubicaciones por precisión', style: Theme.of(context).textTheme.titleMedium),
        for (final e in byPrecision.entries)
          ListTile(dense: true, leading: Icon(Icons.circle, size: 12, color: Labels.precisionColor(e.key)),
              title: Text(Labels.of(Labels.precision, e.key)), trailing: Text('${e.value}')),
      ]);
    },
  );
}

/// 2. Estado del servidor: API, PostgreSQL/PostGIS y servicio de mosaicos.
class ServerStatusSection extends StatefulWidget {
  const ServerStatusSection({super.key, required this.repo});
  final AdminRepository repo;

  @override
  State<ServerStatusSection> createState() => _ServerStatusSectionState();
}

class _ServerStatusSectionState extends State<ServerStatusSection> {
  static const _interval = Duration(seconds: 1);
  Timer? _timer;
  Json? _last;
  DateTime? _lastSuccess;
  String? _error;
  bool _busy = false;
  int _generation = 0;
  bool _active = false;
  bool _refreshAfterFlight = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.of(context);
    if (active == _active) return;
    _active = active;
    _timer?.cancel();
    _timer = null;
    if (_active) {
      if (_busy) {
        _refreshAfterFlight = true;
      } else {
        unawaited(_refresh());
      }
      _timer = Timer.periodic(_interval, (_) => unawaited(_refresh()));
    } else {
      _refreshAfterFlight = false;
    }
  }

  @override
  void didUpdateWidget(covariant ServerStatusSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repo != widget.repo) {
      _generation++;
      _last = null;
      _lastSuccess = null;
      _error = null;
      _busy = false;
      _refreshAfterFlight = false;
      if (_active) unawaited(_refresh());
    }
  }

  Future<void> _refresh() async {
    if (!_active || _busy) return;
    final generation = _generation;
    setState(() => _busy = true);
    try {
      final result = await widget.repo.status();
      if (!mounted || generation != _generation) return;
      setState(() { _last = result; _lastSuccess = DateTime.now(); _error = null; });
    } on ApiException catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() => _error = e.isOffline
          ? 'No se pudo contactar con la API. Compruebe la conexión y el servidor.'
          : 'La API respondió con un error (HTTP ${e.statusCode}). No se pudo consultar su estado.');
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() => _error = 'No se pudo interpretar el estado del servidor.');
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _busy = false);
        final refreshAgain = _active && _refreshAfterFlight;
        _refreshAfterFlight = false;
        if (refreshAgain) unawaited(_refresh());
      }
    }
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = _last;
    final db = data?['database'];
    final tiles = data?['tiles'];
    final dbOk = db is Map ? db['ok'] : null;
    final tilesOk = tiles is Map ? tiles['ok'] : null;
    final lastTime = _lastSuccess;
    final formattedTime = lastTime == null ? null
        : '${fmtDate(lastTime.toIso8601String())}:${lastTime.second.toString().padLeft(2, '0')}';
    final status = _error != null ? _error!
        : data == null ? 'Comprobando el servidor…'
        : _busy ? 'Actualizando el estado; se muestra la última lectura.'
        : dbOk == false || tilesOk == false ? 'La API responde; hay servicios no disponibles.'
        : dbOk != true || tilesOk != true ? 'La API responde; falta información de algunos servicios.'
        : 'La API responde y los servicios consultados están disponibles.';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.fromLTRB(20, 16, 12, 8), child: Row(children: [
        Expanded(child: Text('Estado del servidor', style: Theme.of(context).textTheme.titleLarge)),
        IconButton(key: const Key('server-status-refresh'), tooltip: 'Actualizar ahora',
          onPressed: _busy ? null : () => unawaited(_refresh()), icon: const Icon(Icons.refresh)),
      ])),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(status, key: const Key('server-status-connection'),
            style: TextStyle(color: _error != null ? Colors.red : null)),
          Text(_lastSuccess == null ? 'Sin lecturas confirmadas.'
              : '${_error == null ? 'Última lectura' : 'Datos anteriores, no actuales'}: $formattedTime'),
          const Text('Se intenta actualizar cada segundo mientras esta pantalla está visible; no se superponen consultas.'),
        ],
      )),
      Expanded(child: data == null
        ? Center(child: _busy ? const CircularProgressIndicator() : const Text('Sin datos disponibles.'))
        : _ServerStatusMetrics(data: data)),
    ]);
  }
}

class _ServerStatusMetrics extends StatelessWidget {
  const _ServerStatusMetrics({required this.data});
  final Json data;

  @override
  Widget build(BuildContext context) {
      final s = data;
      Map<String, dynamic> asMap(Object? value) => value is Map<String, dynamic> ? value : const {};
      final api = asMap(s['api']);
      final db = asMap(s['database']);
      final tiles = asMap(s['tiles']);
      final memory = asMap(api['memory']);
      final pool = asMap(api['pool']);
      num? number(Object? value) => value is num ? value : num.tryParse('$value');
      String mb(Object? value) {
        final n = number(value);
        return n == null ? '—' : '${(n / 1048576).toStringAsFixed(1)} MiB';
      }
      Widget metric(String label, String value, IconData icon) => SizedBox(
        width: 210,
        child: Card(child: ListTile(leading: Icon(icon), title: Text(value), subtitle: Text(label))),
      );
      Widget proportion(String title, num? used, num? total, String detail) {
        final ratio = used != null && total != null && total > 0 && used >= 0
            ? (used / total).clamp(0.0, 1.0).toDouble() : null;
        return Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (ratio != null) ...[
              LinearProgressIndicator(value: ratio),
              const SizedBox(height: 8),
            ],
            Text(ratio != null ? detail : 'Sin datos suficientes para calcular la proporción'),
          ],
        )));
      }
      final total = number(pool['total']);
      final idle = number(pool['idle']);
      final busy = total != null && idle != null && idle <= total ? total - idle : null;
      final connections = number(db['connections']);
      final maxConnections = number(db['max_connections']);
      return ListView(padding: const EdgeInsets.all(16), children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          metric('API · tiempo activo', api['uptimeS'] == null ? '—' : '${api['uptimeS']} s', Icons.timer_outlined),
          metric('Base de datos', db['ok'] == true ? 'Disponible' : db['ok'] == false ? 'No disponible' : 'Sin datos', Icons.storage),
          metric('Mosaicos', tiles['ok'] == true ? 'Disponible' : tiles['ok'] == false ? 'No disponible' : 'Sin datos', Icons.map_outlined),
          metric('Latencia de base de datos', db['latencyMs'] == null ? '—' : '${db['latencyMs']} ms', Icons.speed),
          metric('Base de datos · tamaño', mb(db['size_bytes']), Icons.dataset_outlined),
          metric('Memoria API · proceso RSS', memory['rssMb'] == null ? '—' : '${memory['rssMb']} MiB', Icons.memory),
          metric('Memoria API · heap usado', memory['heapUsedMb'] == null ? '—' : '${memory['heapUsedMb']} MiB', Icons.memory),
          metric('Pool API · en espera', pool['waiting'] == null ? '—' : '${pool['waiting']}', Icons.hourglass_empty),
        ]),
        const SizedBox(height: 16),
        proportion('Conexiones ocupadas del pool API', busy, total,
          '${busy ?? '—'} ocupadas de ${total ?? '—'} · ${idle ?? '—'} libres'),
        const SizedBox(height: 8),
        proportion('Conexiones de esta base / límite del servidor', connections, maxConnections,
          '${connections ?? '—'} conexiones de esta base · límite global ${maxConnections ?? '—'}; otras bases también usan el límite'),
        const SizedBox(height: 16),
        ExpansionTile(title: const Text('Detalles técnicos'), children: [
          Padding(padding: const EdgeInsets.all(12), child: KeyValueTable(data: {
            'api': s['api'], 'database': s['database'], 'tiles': s['tiles'],
          }, labels: const {'api': 'API', 'database': 'Base de datos', 'tiles': 'Servicio de mosaicos'})),
        ]),
      ]);
  }
}

/// 12. Cartografía instalada (manifiesto del paquete MBTiles).
class CartographySection extends StatelessWidget {
  const CartographySection({super.key, required this.repo});
  final AdminRepository repo;

  @override
  Widget build(BuildContext context) => AsyncSection<Json>(
      changes: repo.api.dataChanges,
    title: 'Cartografía',
    load: repo.status,
    builder: (context, s, _) {
      final c = (s['cartography'] as Map<String, dynamic>?) ?? const {};
      return ListView(padding: const EdgeInsets.all(16), children: [
        if (c['isSynthetic'] == true)
          const Card(color: Color(0xFFFFF3E0), child: ListTile(
            leading: Icon(Icons.warning_amber),
            title: Text('Paquete SINTÉTICO de pruebas: no es cartografía real de Villa Clara.'),
          )),
        if (c['installed'] != true)
          const Text('No hay paquete cartográfico instalado. Consulte docs/MAP_DATA.md.'),
        KeyValueTable(data: c, labels: const {
          'installed': 'Instalado', 'name': 'Nombre', 'version': 'Versión', 'generatedAt': 'Generado',
          'sourceTimestamp': 'Fecha de los datos OSM', 'isSynthetic': 'Sintético', 'styles': 'Estilos',
          'missingFeatures': 'Capas no disponibles',
        }),
        const SizedBox(height: 16),
        const Text('Los paquetes se generan fuera del servidor de producción (scripts/maps) y se '
            'instalan con scripts/maps/install_map_package.sh.'),
      ]);
    },
  );
}

/// 16. Copias de seguridad: listado real del directorio de backups.
class BackupsSection extends StatelessWidget {
  const BackupsSection({super.key, required this.repo});
  final AdminRepository repo;

  @override
  Widget build(BuildContext context) => AsyncSection<Json>(
      changes: repo.api.dataChanges,
    title: 'Copias de seguridad',
    load: repo.status,
    builder: (context, s, _) {
      final b = (s['backups'] as Map<String, dynamic>?) ?? const {};
      final items = itemsOf(b);
      return ListView(padding: const EdgeInsets.all(16), children: [
        Text('Directorio: ${b['dir'] ?? '—'}'),
        const SizedBox(height: 8),
        const Text('Las copias se crean con scripts/backup_lexair_geo.sh (cron diario) y se restauran '
            'con scripts/restore_lexair_geo.sh, que exige confirmación explícita. Por seguridad la '
            'restauración no se puede lanzar desde la aplicación.'),
        const SizedBox(height: 12),
        if (items.isEmpty) const Text('No se encontraron copias.'),
        for (final i in items)
          ListTile(
            dense: true,
            leading: const Icon(Icons.archive_outlined),
            title: Text('${i['file']}'),
            subtitle: Text('${fmtDate(i['modifiedAt'])} · ${((i['sizeBytes'] as num) / 1048576).toStringAsFixed(1)} MB'),
          ),
      ]);
    },
  );
}

/// 5. Grupos A y B con sus miembros activos.
class GroupsSection extends StatelessWidget {
  const GroupsSection({super.key, required this.repo});
  final AdminRepository repo;

  Future<void> _edit(BuildContext context, VoidCallback reload, {String? code, String? name}) async {
    final ok = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) =>
      _GroupDialog(repo: repo, code: code, name: name));
    if (ok == true && context.mounted) reload();
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthController>().user;
    final canManage = user?.can('groups.manage') ?? false;
    final terms = user?.groupTerms ?? const GroupTerms();
    return AsyncSection<List<Json>>(
      changes: repo.api.dataChanges,
      title: terms.plural, load: repo.groups,
      actions: (reload) => [
        if (user?.can('settings.manage') ?? false) IconButton(
          key: const Key('group-terms-configure'), tooltip: 'Personalizar denominación',
          icon: const Icon(Icons.translate), onPressed: () async {
            final changed = await showDialog<bool>(context: context, barrierDismissible: false,
                builder: (_) => GroupTermsDialog(repo: repo));
            if (changed == true && context.mounted) reload();
          }),
        if (canManage) FilledButton.icon(
          key: const Key('group-create'), onPressed: () => _edit(context, reload),
          icon: const Icon(Icons.add), label: Text('Crear ${terms.lowerSingular}'))],
      builder: (context, items, reload) => ListView(padding: const EdgeInsets.all(16), children: [
        Text('Los ${terms.lowerPlural} A y B son de origen y controlan acceso; sus nombres visibles se pueden cambiar sin alterar permisos. Los demás son clasificaciones adicionales.'),
        for (final g in items)
          ListTile(
            leading: CircleAvatar(backgroundColor: Labels.groupColor([g['code'] as String]),
              child: const Icon(Icons.group_outlined, color: Colors.white)),
            title: Text(terms.name(g['code'] as String, g['name'] as String)),
            subtitle: Text('Código: ${g['code']} · ${g['activeMembers']} activos'),
            trailing: canManage ? IconButton(key: Key('group-edit-${g['code']}'),
              tooltip: 'Cambiar nombre', icon: const Icon(Icons.edit_outlined),
              onPressed: () => _edit(context, reload, code: g['code'] as String, name: g['name'] as String)) : null,
          ),
      ]),
    );
  }
}

class _GroupDialog extends StatefulWidget {
  const _GroupDialog({required this.repo, this.code, this.name});
  final AdminRepository repo;
  final String? code;
  final String? name;
  @override
  State<_GroupDialog> createState() => _GroupDialogState();
}

class _GroupDialogState extends State<_GroupDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.name);
  bool _saving = false;
  String? _error;
  @override
  void dispose() { _name.dispose(); super.dispose(); }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.length < 2 || name.length > 60) {
      setState(() => _error = 'El nombre debe tener entre 2 y 60 caracteres');
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      if (widget.code == null) {
        await widget.repo.createGroup(name);
      } else {
        await widget.repo.renameGroup(widget.code!, name);
      }
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo guardar. Compruebe la conexión y revise la lista antes de reintentar.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.code == null ? 'Crear ${context.read<AuthController>().user?.groupTerms.lowerSingular ?? 'grupo'}' : 'Cambiar nombre de ${widget.code}'),
    content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
      if (widget.code != null) const Text('El código y los permisos se conservan.'),
      TextField(key: const Key('group-name'), controller: _name, autofocus: true,
        decoration: InputDecoration(labelText: 'Nombre visible *', errorText: _error)),
    ])),
    actions: [TextButton(onPressed: _saving ? null : () => Navigator.pop(context, false), child: const Text('Cancelar')),
      FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Guardando…' : 'Guardar'))],
  );
}

/// 17. Licencias y atribución (ODbL) y versión.
class AboutSection extends StatelessWidget {
  const AboutSection({super.key});

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(20), children: [
    Text('Acerca de LEXAIR GEO', style: Theme.of(context).textTheme.titleLarge),
    const SizedBox(height: 12),
    const Text('Studio Lexair. Plataforma GIS interna para Villa Clara, sin servicios en la nube.'),
    const SizedBox(height: 16),
    const Text('Datos cartográficos', style: TextStyle(fontWeight: FontWeight.w600)),
    const Text('© OpenStreetMap contributors. Los datos están disponibles bajo la Open Database '
        'License (ODbL) 1.0. Extracto de Geofabrik (Cuba). Las bases derivadas de OSM que se '
        'distribuyan deben ofrecerse bajo ODbL.'),
    const SizedBox(height: 16),
    OutlinedButton(
      onPressed: () => showLicensePage(context: context, applicationName: 'LEXAIR GEO'),
      child: const Text('Licencias de componentes de software'),
    ),
  ]);
}
