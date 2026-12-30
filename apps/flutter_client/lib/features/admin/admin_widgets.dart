import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/net/api_exception.dart';
import '../../core/theme/app_theme.dart';

/// Carga asíncrona con recarga tras cambios confirmados de este cliente.
class AsyncSection<T> extends StatefulWidget {
  const AsyncSection({super.key, required this.load, required this.builder, this.title, this.actions, this.changes});
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, VoidCallback reload) builder;
  final String? title;
  final List<Widget> Function(VoidCallback reload)? actions;
  final Stream<void>? changes;

  @override
  State<AsyncSection<T>> createState() => _AsyncSectionState<T>();
}

class _AsyncSectionState<T> extends State<AsyncSection<T>> {
  StreamSubscription<void>? _subscription;
  Timer? _timer;
  late T _data;
  bool _hasData = false;
  bool _active = false;
  bool _busy = false;
  bool _dirty = true;
  int _generation = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  void _subscribe() {
    _subscription = widget.changes?.listen((_) => _reload());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active = TickerMode.of(context);
    if (!_active) {
      _timer?.cancel();
    } else {
      _schedule(Duration.zero);
    }
  }

  @override
  void didUpdateWidget(covariant AsyncSection<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.changes != widget.changes) {
      unawaited(_subscription?.cancel());
      _subscribe();
      _generation++;
      _dirty = true;
      _hasData = false;
      _error = null;
      _schedule(Duration.zero);
    }
  }

  void _reload() {
    if (!mounted) return;
    setState(() { _generation++; _dirty = true; });
    // Agrupa la señal y el reload explícito de la acción que acaba de guardar.
    _schedule(const Duration(milliseconds: 50));
  }

  void _schedule(Duration delay) {
    if (!mounted || !_active || !_dirty || _busy) return;
    _timer?.cancel();
    _timer = Timer(delay, _tryLoad);
  }

  void _tryLoad() {
    if (!mounted || !_active || !_dirty || _busy) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) {
      // El diálogo mantiene su formulario intacto hasta que se cierre.
      _schedule(const Duration(milliseconds: 250));
      return;
    }
    _dirty = false;
    _busy = true;
    final generation = _generation;
    unawaited(_load(generation));
  }

  Future<void> _load(int generation) async {
    try {
      final result = await widget.load();
      if (mounted && generation == _generation) {
        setState(() { _data = result; _hasData = true; _error = null; });
      }
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(() {
          if (error is ApiException && (error.isUnauthorized || error.isForbidden)) _hasData = false;
          _error = error is ApiException ? error.userMessage : 'No se pudo cargar la sección.';
        });
      }
    } finally {
      _busy = false;
      if (mounted) _schedule(const Duration(milliseconds: 50));
    }
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
            child: Row(children: [
              Expanded(child: Text(widget.title!, style: Theme.of(context).textTheme.titleLarge)),
              ...?widget.actions?.call(_reload),
              IconButton(tooltip: 'Recargar', icon: const Icon(Icons.refresh), onPressed: _reload),
            ]),
          ),
        if (_error != null && _hasData)
          Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text(
            'No se pudo actualizar; se muestran datos anteriores: $_error',
            style: const TextStyle(color: LexairColors.danger))),
        Expanded(child: _hasData
            ? widget.builder(context, _data, _reload)
            : Center(child: _error == null
                ? const CircularProgressIndicator()
                : Text(_error!, style: const TextStyle(color: LexairColors.danger)))),
      ],
    );
  }
}

/// Tabla clave/valor para objetos JSON del servidor (anidados con sangría).
class KeyValueTable extends StatelessWidget {
  const KeyValueTable({super.key, required this.data, this.labels = const {}});
  final Map<String, dynamic> data;
  final Map<String, String> labels;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    void walk(Map<String, dynamic> m, int depth) {
      for (final e in m.entries) {
        final v = e.value;
        final label = labels[e.key] ?? e.key;
        if (v is Map<String, dynamic>) {
          rows.add(_row(label, '', depth, bold: true));
          walk(v, depth + 1);
        } else {
          rows.add(_row(label, v is List ? v.join(', ') : '${v ?? '—'}', depth));
        }
      }
    }
    walk(data, 0);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }

  Widget _row(String k, String v, int depth, {bool bold = false}) => Padding(
    padding: EdgeInsets.fromLTRB(16.0 * depth, 3, 0, 3),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        width: 240,
        child: Text(k, style: TextStyle(color: LexairColors.muted, fontWeight: bold ? FontWeight.w600 : null)),
      ),
      Expanded(child: SelectableText(v)),
    ]),
  );
}

/// Muestra el resultado de una acción con un SnackBar; devuelve si tuvo éxito.
Future<bool> runAction(BuildContext context, Future<void> Function() f, String ok) async {
  final m = ScaffoldMessenger.of(context);
  try {
    await f();
    m.showSnackBar(SnackBar(content: Text(ok)));
    return true;
  } on ApiException catch (e) {
    m.showSnackBar(SnackBar(content: Text(e.userMessage), backgroundColor: LexairColors.danger));
    return false;
  }
}

/// Diálogo para mostrar UNA vez una contraseña temporal generada.
Future<void> showTemporaryPassword(BuildContext context, String username, String password) =>
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Contraseña temporal'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Entregue esta contraseña a «$username» por un canal seguro. '
              'No se volverá a mostrar y deberá cambiarse en el primer acceso.'),
          const SizedBox(height: 12),
          SelectableText(password, style: const TextStyle(fontFamily: 'NotoSansMono', fontSize: 18)),
        ]),
        actions: [FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Entendido'))],
      ),
    );

/// Formato de fecha ISO del servidor a hora local legible.
String fmtDate(Object? iso) {
  if (iso == null) return '—';
  final d = DateTime.tryParse('$iso')?.toLocal();
  if (d == null) return '$iso';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

void unawaitedFuture(Future<void> f) => unawaited(f);
