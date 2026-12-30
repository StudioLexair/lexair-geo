import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/net/api_exception.dart';
import '../../core/util/labels.dart';
import '../auth/auth_controller.dart';
import '../map/workspace_controller.dart';
import '../../core/config/terminologia.dart';
import 'person.dart';
import 'person_batch_dialog.dart';
import 'person_detail_panel.dart';
import 'person_form_dialog.dart';

/// Búsqueda paginada de personas (nombre, apellidos, código, teléfono) con
/// filtro de grupo. Al elegir un resultado se abre el detalle.
class PersonSearchPanel extends StatefulWidget {
  const PersonSearchPanel({super.key});

  @override
  State<PersonSearchPanel> createState() => _PersonSearchPanelState();
}

class _PersonSearchPanelState extends State<PersonSearchPanel> {
  final _q = TextEditingController();
  Timer? _debounce;
  Timer? _changeTimer;
  StreamSubscription<void>? _changes;
  bool _active = true;
  bool _resultsDirty = false;
  int _inFlight = 0;
  PageResult<Person>? _result;
  String? _error;
  bool _loading = false;
  String _status = 'active';
  String _onPass = 'all'; // 'all': todos · 'true': en pase · 'false': sin pase
  bool _selecting = false;
  final Map<String, Person> _selected = {};
  int _searchSeq = 0;
  WorkspaceController? _workspace;
  bool _wasViewingPerson = false;

  @override
  void initState() {
    super.initState();
    _q.addListener(() {
      if (mounted) setState(() {});
    });
    unawaited(_run());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final workspace = context.read<WorkspaceController>();
    if (!identical(_workspace, workspace)) {
      _workspace?.removeListener(_onWorkspaceChanged);
      unawaited(_changes?.cancel());
      if (_workspace != null) {
        _searchSeq++;
        _result = null;
        _resultsDirty = true;
      }
      _workspace = workspace;
      _wasViewingPerson = workspace.selected != null;
      workspace.addListener(_onWorkspaceChanged);
      _changes = workspace.persons.dataChanges.listen((_) => _onDataChanged());
    }
    _active = TickerMode.of(context);
    if (!_active) {
      _changeTimer?.cancel();
    } else {
      _scheduleDataRefresh();
    }
  }

  void _onDataChanged() {
    if (!mounted) return;
    setState(() {
      _searchSeq++;
      _resultsDirty = true;
      _loading = false;
    });
    _scheduleDataRefresh();
  }

  void _scheduleDataRefresh() {
    if (!mounted || !_active || !_resultsDirty || _inFlight > 0 ||
        _selecting || _workspace?.selected != null) {
      return;
    }
    _changeTimer?.cancel();
    _changeTimer = Timer(const Duration(milliseconds: 50), _tryDataRefresh);
  }

  void _tryDataRefresh() {
    if (!mounted || !_active || !_resultsDirty || _inFlight > 0 ||
        _selecting || _workspace?.selected != null) {
      return;
    }
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) {
      _changeTimer = Timer(const Duration(milliseconds: 250), _tryDataRefresh);
      return;
    }
    _debounce?.cancel();
    unawaited(_run(page: _result?.page ?? 1));
  }

  void _onWorkspaceChanged() {
    if (!mounted) return;
    final viewingPerson = _workspace?.selected != null;
    final returnedToResults = _wasViewingPerson && !viewingPerson;
    _wasViewingPerson = viewingPerson;
    if (returnedToResults) {
      _debounce?.cancel();
      _changeTimer?.cancel();
      unawaited(_run(page: _result?.page ?? 1));
    }
  }

  @override
  void dispose() {
    _workspace?.removeListener(_onWorkspaceChanged);
    unawaited(_changes?.cancel());
    _changeTimer?.cancel();
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _run({int page = 1}) async {
    if (!mounted) return;
    final ws = context.read<WorkspaceController>();
    final seq = ++_searchSeq;
    _inFlight++;
    setState(() {
      _resultsDirty = false;
      _loading = true;
      _error = null;
      _result = null;
      _selected.clear();
    });
    try {
      final r = await ws.persons.search(
        q: _q.text.trim().isEmpty ? null : _q.text.trim(),
        groups: ws.groupFilter == 'all' ? null : ws.groupFilter,
        status: _status,
        onPass: _onPass == 'all' ? null : _onPass,
        page: page,
      );
      if (mounted && seq == _searchSeq) setState(() => _result = r);
    } on ApiException catch (e) {
      if (mounted && seq == _searchSeq) setState(() => _error = e.userMessage);
    } catch (e) {
      // Nada de fallos silenciosos: la búsqueda debe decir qué pasó.
      if (mounted && seq == _searchSeq) setState(() => _error = 'No se pudo buscar. Intente de nuevo.');
    } finally {
      _inFlight--;
      if (mounted && seq == _searchSeq) setState(() => _loading = false);
      if (mounted) _scheduleDataRefresh();
    }
  }

  void _onChanged(String _) {
    _searchSeq++;
    setState(() { _selected.clear(); _result = null; _loading = true; _error = null; });
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => unawaited(_run()));
  }

  void _togglePerson(Person person) {
    setState(() {
      if (_selected.containsKey(person.id)) {
        _selected.remove(person.id);
      } else if (_selected.length < 20) {
        _selected[person.id] = person;
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Máximo 20 fichas por lote.')));
      }
    });
  }

  Future<void> _reviewBatch() async {
    if (_selected.isEmpty) return;
    final active = !_selected.values.first.isActive;
    if (_selected.values.any((p) => p.isActive == active)) return;
    final attempted = await showPersonBatchDialog(context, context.read<WorkspaceController>().persons,
        _selected.keys.toList(), active);
    if (mounted && attempted) await _run(page: _result?.page ?? 1);
  }

  Future<void> _newPerson() async {
    final p = await showPersonFormDialog(context, null);
    if (p != null && mounted) {
      await context.read<WorkspaceController>().select(p);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ws = context.watch<WorkspaceController>();
    final user = context.watch<AuthController>().user;
    if (ws.selected != null) return const PersonDetailPanel();
    final r = _result;
    final canWrite = user?.can('persons.write') ?? false;
    final canBatch = canWrite && (user?.can('persons.read') ?? false);
    final mixedStates = _selected.values.map((p) => p.isActive).toSet().length > 1;
    final userGroups = user?.groups ?? const [];
    final groupCodes = {'all', for (final g in userGroups) g.code};
    final groupValue = groupCodes.contains(ws.groupFilter) ? ws.groupFilter : 'all';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Row(children: [
            Expanded(
              child: TextField(
                key: const Key('person-search'),
                controller: _q,
                onChanged: _onChanged,
                onSubmitted: (_) { _debounce?.cancel(); unawaited(_run()); },
                decoration: InputDecoration(
                  hintText: 'Nombre o código…',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _q.text.isEmpty
                      ? null
                      : IconButton(
                          key: const Key('person-search-clear'),
                          tooltip: 'Limpiar búsqueda',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () {
                            _q.clear();
                            unawaited(_run());
                          },
                        ),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              key: const Key('person-search-button'),
              icon: const Icon(Icons.search, size: 18),
              label: const Text('Buscar'),
              onPressed: _loading ? null : () => unawaited(_run()),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            spacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DropdownButton<String>(
                value: _status,
                isDense: true,
                underline: const SizedBox.shrink(),
                items: const [
                  DropdownMenuItem(value: 'active', child: Text('Activas')),
                  DropdownMenuItem(value: 'inactive', child: Text('Inactivas')),
                  DropdownMenuItem(value: 'all', child: Text('Todas')),
                ],
                onChanged: (v) {
                  setState(() => _status = v ?? 'active');
                  unawaited(_run());
                },
              ),
              DropdownButton<String>(
                value: _onPass,
                isDense: true,
                underline: const SizedBox.shrink(),
                items: [
                  const DropdownMenuItem(value: 'all', child: Text('Todos')),
                  DropdownMenuItem(value: 'true', child: Text('En ${T.paseSingular.toLowerCase()}')),
                  DropdownMenuItem(value: 'false', child: Text('Sin ${T.paseSingular.toLowerCase()}')),
                ],
                onChanged: (v) {
                  setState(() => _onPass = v ?? 'all');
                  unawaited(_run());
                },
              ),
              DropdownButton<String>(
                key: const Key('person-group-filter'),
                value: groupValue,
                isDense: true,
                underline: const SizedBox.shrink(),
                items: [
                  DropdownMenuItem(value: 'all', child: Text('Todos los ${user?.groupTerms.lowerPlural ?? 'grupos'}')),
                  for (final g in userGroups)
                    DropdownMenuItem(value: g.code, child: Text(user?.groupTerms.name(g.code, g.name) ?? g.name)),
                ],
                onChanged: (v) {
                  ws.setGroupFilter(v ?? 'all');
                  unawaited(_run());
                },
              ),
            ],
          ),
        ),
        if (canWrite)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: FilledButton.icon(
              key: const Key('person-new'),
              icon: const Icon(Icons.person_add_alt, size: 18),
              label: const Text('Nueva persona'),
              onPressed: _loading ? null : () => unawaited(_newPerson()),
            ),
          ),
        if (canBatch)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              OutlinedButton.icon(
                key: const Key('batch-select-mode'),
                onPressed: _loading ? null : () {
                  setState(() { _selecting = !_selecting; _selected.clear(); });
                  if (!_selecting) _scheduleDataRefresh();
                },
                icon: Icon(_selecting ? Icons.close : Icons.checklist),
                label: Text(_selecting ? 'Cancelar selección' : 'Seleccionar varias'),
              ),
              if (_selecting) ...[
                Text('${_selected.length}/20 seleccionadas · solo esta página'),
                FilledButton(
                  key: const Key('batch-review'),
                  onPressed: _selected.isEmpty || mixedStates || _loading || _resultsDirty ? null : _reviewBatch,
                  child: Text(_selected.isNotEmpty && !_selected.values.first.isActive
                      ? 'Revisar reactivación' : 'Revisar desactivación'),
                ),
                if (mixedStates) const Text('Seleccione fichas con el mismo estado.'),
              ],
            ]),
          ),
        if (_resultsDirty && _selecting) const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: Text('Hay cambios pendientes; cancele la selección para actualizar la lista.')),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        if (_error != null)
          Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        if (r != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Text('${r.totalIsCapped ? 'Más de ' : ''}${r.total} resultado(s)',
                style: Theme.of(context).textTheme.bodySmall),
          ),
        Expanded(
          child: r == null || r.items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_loading || _resultsDirty ? '' : 'Sin resultados para esta búsqueda.',
                          style: Theme.of(context).textTheme.bodySmall),
                      if (!_loading && !_resultsDirty && _error == null && canWrite) ...[
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          key: const Key('person-new-empty'),
                          icon: const Icon(Icons.person_add_alt, size: 18),
                          label: const Text('Crear persona nueva'),
                          onPressed: () => unawaited(_newPerson()),
                        ),
                      ],
                    ]),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                  itemCount: r.items.length,
                  itemBuilder: (_, i) => _PersonTile(person: r.items[i],
                    selected: _selecting && canBatch ? _selected.containsKey(r.items[i].id) : null,
                    onToggle: _selecting && canBatch ? () => _togglePerson(r.items[i]) : null),
                ),
        ),
        if (r != null && (r.page > 1 || r.hasMore))
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(
              tooltip: 'Anterior',
              icon: const Icon(Icons.chevron_left),
              onPressed: r.page > 1 ? () => _run(page: r.page - 1) : null,
            ),
            Text('Página ${r.page}'),
            IconButton(
              tooltip: 'Siguiente',
              icon: const Icon(Icons.chevron_right),
              onPressed: r.hasMore ? () => _run(page: r.page + 1) : null,
            ),
          ]),
      ],
    );
  }
}

class _PersonTile extends StatelessWidget {
  const _PersonTile({required this.person, this.selected, this.onToggle});
  final Person person;
  final bool? selected;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final loc = person.location;
    final addressParts = <String>[];
    for (final part in [loc?.addressText, loc?.locality, loc?.municipality]) {
      if (part != null && part.isNotEmpty && !addressParts.contains(part)) {
        addressParts.add(part);
      }
    }
    final address = addressParts.join(', ');
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        leading: CircleAvatar(
          radius: 16,
          backgroundColor: Labels.groupColor(person.groups),
          // «A», «B», «AB» o la inicial de cada grupo con nombre: nunca el
          // nombre completo dentro del círculo.
          child: Text(person.groups.map((g) => g.length <= 1 ? g : g[0]).join(),
              style: const TextStyle(color: Colors.white, fontSize: 11)),
        ),
        title: Text(person.fullName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(
          [
            person.code,
            if (loc == null) 'Sin ubicación' else if (address.isNotEmpty) address,
            if (!person.isActive) 'inactiva',
          ].whereType<String>().join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: selected != null
            ? Checkbox(key: Key('batch-person-${person.id}'), value: selected, onChanged: (_) => onToggle?.call())
            : loc == null ? null
            : Icon(Icons.place_outlined, size: 18, color: Labels.precisionColor(loc.precisionLevel)),
        onTap: onToggle ?? () => context.read<WorkspaceController>().select(person),
      ),
    );
  }
}
