import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/net/api_exception.dart';
import '../../auth/auth_controller.dart';
import '../admin_repository.dart';

/// Cambia únicamente etiquetas visuales; nunca códigos, permisos ni afiliaciones.
class GroupTermsDialog extends StatefulWidget {
  const GroupTermsDialog({super.key, required this.repo});
  final AdminRepository repo;
  @override
  State<GroupTermsDialog> createState() => _GroupTermsDialogState();
}

class _GroupTermsDialogState extends State<GroupTermsDialog> {
  late final _singular = TextEditingController(text: context.read<AuthController>().user?.groupTerms.singular ?? 'Grupo');
  late final _plural = TextEditingController(text: context.read<AuthController>().user?.groupTerms.plural ?? 'Grupos');
  bool _busy = false;
  String? _error;
  @override
  void dispose() { _singular.dispose(); _plural.dispose(); super.dispose(); }

  Future<void> _save() async {
    final single = _singular.text.trim();
    final plural = _plural.text.trim();
    if (single.isEmpty || plural.isEmpty || single.length > 30 || plural.length > 30) {
      setState(() => _error = 'Escriba ambos nombres, con un máximo de 30 caracteres.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    var saved = false;
    try {
      final auth = context.read<AuthController>();
      await widget.repo.putSetting('ui.group_terms', {'singular': single, 'plural': plural});
      saved = true;
      await auth.refreshProfile();
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _error = saved
            ? 'Se guardó, pero no se pudo actualizar la sesión. Cierre sesión y vuelva a entrar.'
            : e.userMessage);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = saved
            ? 'Se guardó, pero no se pudo actualizar la sesión. Cierre sesión y vuelva a entrar.'
            : 'No se pudo confirmar el cambio. Revise la conexión y la configuración.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Personalizar denominación'),
    content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Text('Solo cambia el texto visible. Los códigos A/B, permisos y pertenencias no cambian. '
          'Otros usuarios verán el cambio al actualizar su sesión.'),
      TextField(key: const Key('group-term-single'), controller: _singular, maxLength: 30,
        decoration: const InputDecoration(labelText: 'Singular (ej. Equipo)')),
      TextField(key: const Key('group-term-plural'), controller: _plural, maxLength: 30,
        decoration: const InputDecoration(labelText: 'Plural (ej. Equipos)')),
      if (_error != null) Text(_error!, key: const Key('group-terms-error'),
        style: TextStyle(color: Theme.of(context).colorScheme.error)),
    ])),
    actions: [
      TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancelar')),
      FilledButton(key: const Key('group-terms-save'), onPressed: _busy ? null : _save,
        child: Text(_busy ? 'Guardando…' : 'Guardar')),
    ],
  );
}
