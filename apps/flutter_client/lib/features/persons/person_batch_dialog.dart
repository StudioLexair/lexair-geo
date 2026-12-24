import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/net/api_exception.dart';
import 'persons_repository.dart';

/// Revisa explícitamente cada ficha antes de cualquier escritura. Al salir,
/// devuelve true si se intentó escribir para refrescar la lista incluso si la
/// conexión se perdió y el resultado es desconocido.
Future<bool> showPersonBatchDialog(BuildContext context, PersonsRepository repo,
    List<String> ids, bool active) async =>
  await showDialog<bool>(context: context, barrierDismissible: false,
    builder: (_) => _PersonBatchDialog(repo: repo, ids: ids, active: active)) ?? false;

class _PersonBatchDialog extends StatefulWidget {
  const _PersonBatchDialog({required this.repo, required this.ids, required this.active});
  final PersonsRepository repo;
  final List<String> ids;
  final bool active;

  @override
  State<_PersonBatchDialog> createState() => _PersonBatchDialogState();
}

class _PersonBatchDialogState extends State<_PersonBatchDialog> {
  List<BatchPerson>? _items;
  String? _error;
  bool _loading = true;
  bool _busy = false;
  bool _attempted = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    unawaited(_preview());
  }

  Future<void> _preview() async {
    try {
      final items = await widget.repo.previewActiveBatch(widget.ids, widget.active);
      if (mounted) setState(() { _items = items; _loading = false; });
    } on ApiException catch (e) {
      if (mounted) setState(() { _error = e.userMessage; _loading = false; });
    } catch (_) {
      if (mounted) setState(() { _error = 'No se pudo revisar la selección. No se ha enviado ningún cambio.'; _loading = false; });
    }
  }

  Future<void> _apply() async {
    if (_busy || _items == null || _attempted) return;
    setState(() { _busy = true; _attempted = true; });
    try {
      await widget.repo.applyActiveBatch(_items!, widget.active);
      if (mounted) setState(() { _done = true; _busy = false; });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
        _error = e.statusCode == 409
          ? 'No se aplicó el lote: alguna ficha cambió o dejó de estar disponible. Vuelva a revisar.'
          : 'No se pudo confirmar el resultado. Revise las fichas antes de volver a intentarlo.';
        _busy = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
        _error = 'No se pudo confirmar el resultado. Revise las fichas antes de volver a intentarlo.';
        _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final verb = widget.active ? 'Reactivar' : 'Desactivar';
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(_done ? 'Resultado del lote' : 'Revisar: $verb fichas'),
        content: SizedBox(width: 480, child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (_loading) const LinearProgressIndicator(),
            if (_items != null) ...[
              Text(_done ? '${_items!.length} de ${_items!.length} fichas actualizadas.'
                  : 'Se ${widget.active ? 'reactivarán' : 'desactivarán'} ${_items!.length} fichas. No se eliminan.'),
              const SizedBox(height: 8),
              SizedBox(height: 220, child: ListView.builder(
                key: const Key('batch-review-list'), shrinkWrap: true,
                itemCount: _items!.length,
                itemBuilder: (_, i) => ListTile(dense: true,
                  title: Text(_items![i].name), subtitle: Text(_items![i].code),
                  trailing: _done ? Text(widget.active ? 'Activa' : 'Inactiva') : null),
              )),
            ],
            if (_error != null) ...[const SizedBox(height: 8), Text(_error!, key: const Key('batch-error'))],
            if (_busy) ...[const SizedBox(height: 8), const LinearProgressIndicator()],
          ])),
        actions: [
          TextButton(key: const Key('batch-close'), onPressed: _busy ? null : () => Navigator.pop(context, _attempted),
            child: Text(_done || _error != null ? 'Cerrar' : 'Cancelar')),
          if (!_done && !_attempted)
            FilledButton(key: const Key('batch-confirm'), onPressed: _loading || _items == null ? null : _apply,
              child: Text('Confirmar $verb')),
        ],
      ),
    );
  }
}
