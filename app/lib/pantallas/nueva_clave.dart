import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../sesion.dart';
import '../tema.dart';

/// Se abre desde el enlace del correo "recuperar contraseña".
class NuevaClavePantalla extends StatefulWidget {
  const NuevaClavePantalla({super.key});
  @override
  State<NuevaClavePantalla> createState() => _Estado();
}

class _Estado extends State<NuevaClavePantalla> {
  final _form = GlobalKey<FormState>();
  final _clave = TextEditingController();
  final _repetir = TextEditingController();
  bool _ocultar = true;
  bool _guardando = false;
  String? _error;

  Future<void> _guardar() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await Sesion.cambiarClave(_clave.text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(behavior: SnackBarBehavior.floating, content: Text('Listo, tu contraseña se cambió.')),
      );
      context.go('/inicio');
    } catch (e) {
      if (mounted) setState(() => _error = mensajeError(e));
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  /// Sale de la sesión temporal del enlace y vuelve al inicio de sesión.
  Future<void> _volver() async {
    await Sesion.salir();
    Sesion.recuperando.value = false;
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final valido = Sesion.enlaceValido;
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Align(alignment: Alignment.centerLeft, child: Logo(tam: 40)),
                    const SizedBox(height: 32),
                    Text(
                      valido ? 'Crea tu nueva contraseña' : 'El enlace ya no sirve',
                      style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -.5),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      valido
                          ? 'Escríbela dos veces. Desde ahora entrarás con esta contraseña.'
                          : 'Venció o ya se usó. Pide otro desde "¿Olvidaste tu contraseña?".',
                      style: t.bodyLarge?.copyWith(color: Tema.suave),
                    ),
                    const SizedBox(height: 24),
                    if (valido) ...[
                      TextFormField(
                        controller: _clave,
                        obscureText: _ocultar,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.newPassword],
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.lock_outline_rounded),
                          hintText: 'Nueva contraseña',
                          suffixIcon: IconButton(
                            onPressed: () => setState(() => _ocultar = !_ocultar),
                            icon: Icon(_ocultar ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                            tooltip: _ocultar ? 'Mostrar' : 'Ocultar',
                          ),
                        ),
                        validator: (v) => (v ?? '').length < 6 ? 'Mínimo 6 caracteres' : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _repetir,
                        obscureText: _ocultar,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _guardar(),
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.lock_outline_rounded),
                          hintText: 'Repite la contraseña',
                        ),
                        validator: (v) => v != _clave.text ? 'Las contraseñas no coinciden' : null,
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 14),
                        Text(_error!, style: const TextStyle(color: Color(0xFFB4232A))),
                      ],
                      const SizedBox(height: 22),
                      _guardando
                          ? const Center(
                              child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()),
                            )
                          : BotonDegradado(texto: 'Guardar contraseña', onTap: _guardar),
                      const SizedBox(height: 8),
                    ],
                    TextButton(
                      onPressed: _guardando ? null : _volver,
                      child: Text(valido ? 'Cancelar' : 'Volver a iniciar sesión'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
