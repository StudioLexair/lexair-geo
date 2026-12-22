import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../core/net/api_exception.dart';
import '../auth/auth_controller.dart';
import '../auth/user_profile.dart';
import '../map/workspace_controller.dart';
import 'saved_view.dart';

/// Diálogo de vistas guardadas (VIG-15): guardar la vista actual con un
/// nombre, abrir una guardada en cualquier equipo con la misma cuenta y
/// borrar las que ya no sirven. Las vistas son del usuario en sesión.
Future<void> showSavedViewsDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const SavedViewsDialog(),
  );
}

class SavedViewsDialog extends StatefulWidget {
  const SavedViewsDialog({super.key});

  @override
  State<SavedViewsDialog> createState() => _SavedViewsDialogState();
}

class _SavedViewsDialogState extends State<SavedViewsDialog> {
  final _name = TextEditingController();
  List<SavedView> _views = const [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  SavedViewsRepository get _repo =>
      SavedViewsRepository(context.read<AppServices>().api);

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final views = await _repo.list();
      if (mounted) setState(() => _views = views);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudieron cargar las vistas guardadas.');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || _saving) return;
    final ws = context.read<WorkspaceController>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      await _repo.create(ws.captureView(name));
      _name.clear();
      messenger.showSnackBar(SnackBar(content: Text('Vista «$name» guardada')));
      await _reload();
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.userMessage)));
    } catch (_) {
      messenger.showSnackBar(
          const SnackBar(content: Text('No se pudo guardar la vista. Intente de nuevo.')));
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _delete(SavedView view) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Borrar «${view.name}»'),
        content: const Text('La vista se borra de su cuenta en todos los equipos.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const Key('saved-view-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Borrar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _repo.delete(view.id!);
      await _reload();
      messenger.showSnackBar(SnackBar(content: Text('Vista «${view.name}» borrada')));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.userMessage)));
    }
  }

  void _apply(SavedView view) {
    final ws = context.read<WorkspaceController>();
    final user = context.read<AuthController>().user;
    var toApply = view;
    var groupFellBack = false;
    final g = view.groupFilter;
    if (g != null && g != 'all') {
      final codes = {for (final grp in user?.groups ?? const []) grp.code};
      if (!codes.contains(g)) {
        toApply = SavedView(
          id: view.id,
          name: view.name,
          groupFilter: 'all',
          styleId: view.styleId,
          tab: view.tab,
          centerLat: view.centerLat,
          centerLon: view.centerLon,
          zoom: view.zoom,
          showPersons: view.showPersons,
          showZones: view.showZones,
          showPasses: view.showPasses,
          showPersonnel: view.showPersonnel,
          panelCollapsed: view.panelCollapsed,
        );
        groupFellBack = true;
      }
    }
    ws.applySavedView(toApply);
    final messenger = ScaffoldMessenger.of(context);
    final terms = context.read<AuthController>().user?.groupTerms ?? const GroupTerms();
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(content: Text(groupFellBack
        ? 'Vista «${view.name}» aplicada con todos los ${terms.lowerPlural} '
            '(su ${terms.lowerSingular} guardado ya no está disponible).'
        : 'Vista «${view.name}» aplicada')));
  }

  static String _summary(SavedView v, UserProfile? user) {
    final parts = <String>[
      v.groupFilter == null || v.groupFilter == 'all'
          ? 'Todos los ${user?.groupTerms.lowerPlural ?? 'grupos'}'
          : (user?.groupDisplay(v.groupFilter!) ?? 'Grupo ${v.groupFilter}'),
      switch (v.tab) {
        'addresses' => 'Dirección',
        'zones' => 'Zonas',
        'verification' => 'Verificar',
        _ => 'Personas',
      },
      if (v.zoom != null) 'zoom ${v.zoom!.toStringAsFixed(0)}',
      if (v.centerLat != null && v.centerLon != null)
        '${v.centerLat!.toStringAsFixed(3)}, ${v.centerLon!.toStringAsFixed(3)}',
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Vistas guardadas'),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: TextField(
                key: const Key('saved-view-name-field'),
                controller: _name,
                decoration: const InputDecoration(
                  labelText: 'Nombre de la vista actual',
                  hintText: 'p. ej. Guardia norte',
                ),
                onSubmitted: (_) => unawaited(_save()),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              key: const Key('saved-view-save'),
              icon: const Icon(Icons.bookmark_add_outlined),
              label: const Text('Guardar'),
              onPressed: _saving ? null : () => unawaited(_save()),
            ),
          ]),
          const SizedBox(height: 12),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_views.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text('Aún no hay vistas guardadas en su cuenta.',
                  key: Key('saved-views-empty')),
            )
          else
            Flexible(
              child: ListView.builder(
                key: const Key('saved-views-list'),
                shrinkWrap: true,
                itemCount: _views.length,
                itemBuilder: (context, i) {
                  final view = _views[i];
                  return ListTile(
                    key: Key('saved-view-row-${view.id}'),
                    leading: const Icon(Icons.bookmark_outlined),
                    title: Text(view.name),
                    subtitle: Text(_summary(view, context.watch<AuthController>().user),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      TextButton(
                        key: Key('saved-view-apply-${view.id}'),
                        onPressed: () => _apply(view),
                        child: const Text('Abrir'),
                      ),
                      IconButton(
                        key: Key('saved-view-delete-${view.id}'),
                        tooltip: 'Borrar vista',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => unawaited(_delete(view)),
                      ),
                    ]),
                  );
                },
              ),
            ),
        ]),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}
