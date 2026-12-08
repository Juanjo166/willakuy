import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../config.dart';
import '../sesion.dart';
import '../tema.dart';

class LoginPantalla extends StatefulWidget {
  const LoginPantalla({this.registro = false, this.destino, super.key});
  final bool registro;
  final String? destino;
  @override
  State<LoginPantalla> createState() => _Estado();
}

class _Estado extends State<LoginPantalla> {
  late bool _registro = widget.registro;
  final _form = GlobalKey<FormState>();
  final _nombre = TextEditingController();
  final _email = TextEditingController();
  final _clave = TextEditingController();
  bool _ocultar = true;
  bool _cargando = false;
  String? _error;

  String get _destino => widget.destino ?? '/inicio';

  Future<void> _enviar() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      if (_registro) {
        final confirmar = await Sesion.registrarse(_nombre.text.trim(), _email.text, _clave.text);
        if (confirmar) {
          setState(() => _error = null);
          if (mounted) {
            await showDialog(
              context: context,
              builder: (_) => AlertDialog(
                title: const Text('Revisa tu correo'),
                content: Text('Te enviamos un enlace a ${_email.text} para confirmar tu cuenta.'),
                actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Entendido'))],
              ),
            );
          }
          setState(() => _registro = false);
          return;
        }
      } else {
        await Sesion.entrar(_email.text, _clave.text);
      }
      if (mounted) context.go(_destino);
    } catch (e) {
      setState(() => _error = mensajeError(e));
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _olvide() => showDialog<void>(
        context: context,
        builder: (_) => _DialogoRecuperar(email: _email.text.trim()),
      );

  Future<void> _invitado() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      await Sesion.entrarComoInvitado();
      if (mounted) context.go(_destino);
    } catch (e) {
      setState(() => _error = mensajeError(e));
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width >= 900;
    final formulario = Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: _formulario(context),
        ),
      ),
    );
    // En Android, "atrás" en el login vuelve a la landing en vez de cerrar la app.
    return PopScope(
      canPop: context.canPop(),
      onPopInvokedWithResult: (salio, _) {
        if (!salio) context.go('/');
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: ancho
          ? Row(children: [
              const Expanded(child: _PanelLateral()),
              Expanded(child: formulario),
            ])
          : SafeArea(child: formulario),
      ),
    );
  }

  Widget _formulario(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Form(
      key: _form,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Align(
          alignment: Alignment.centerLeft,
          child: InkWell(onTap: () => context.go('/'), child: const Logo(tam: 40)),
        ),
        const SizedBox(height: 32),
        Text(_registro ? 'Crea tu cuenta' : 'Bienvenido de nuevo',
            style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -.5)),
        const SizedBox(height: 6),
        Text(
          _registro
              ? 'Guarda tus convocatorias y recibe avisos en todos tus dispositivos.'
              : 'Ingresa para ver tus convocatorias y avisos.',
          style: t.bodyLarge?.copyWith(color: Tema.suave),
        ),
        const SizedBox(height: 24),
        // Selector Iniciar sesión / Crear cuenta
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: Tema.fondo, borderRadius: BorderRadius.circular(30)),
          child: Row(children: [
            for (final (valor, texto) in [(false, 'Iniciar sesión'), (true, 'Crear cuenta')])
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() {
                    _registro = valor;
                    _error = null;
                  }),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: _registro == valor ? Colors.white : Colors.transparent,
                      borderRadius: BorderRadius.circular(26),
                      boxShadow: _registro == valor ? Tema.sombra : null,
                    ),
                    child: Text(texto,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: _registro == valor ? Tema.primario : Tema.suave)),
                  ),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 24),
        if (_registro) ...[
          TextFormField(
            controller: _nombre,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.person_outline_rounded), hintText: 'Nombre completo'),
            validator: (v) => (v ?? '').trim().length < 3 ? 'Escribe tu nombre' : null,
          ),
          const SizedBox(height: 14),
        ],
        TextFormField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.email],
          decoration: const InputDecoration(prefixIcon: Icon(Icons.mail_outline_rounded), hintText: 'Correo electrónico'),
          validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : 'Correo no válido',
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _clave,
          obscureText: _ocultar,
          textInputAction: TextInputAction.done,
          onFieldSubmitted: (_) => _enviar(),
          autofillHints: [_registro ? AutofillHints.newPassword : AutofillHints.password],
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.lock_outline_rounded),
            hintText: 'Contraseña',
            suffixIcon: IconButton(
              onPressed: () => setState(() => _ocultar = !_ocultar),
              icon: Icon(_ocultar ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              tooltip: _ocultar ? 'Mostrar' : 'Ocultar',
            ),
          ),
          validator: (v) => (v ?? '').length < 6 ? 'Mínimo 6 caracteres' : null,
        ),
        if (!_registro)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _cargando ? null : _olvide,
              child: const Text('¿Olvidaste tu contraseña?'),
            ),
          ),
        if (_error != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFFFEEEE), borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              const Icon(Icons.error_outline_rounded, color: Color(0xFFE5484D), size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(_error!, style: const TextStyle(color: Color(0xFFB4232A)))),
            ]),
          ),
        ],
        const SizedBox(height: 22),
        _cargando
            ? const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()))
            : BotonDegradado(texto: _registro ? 'Crear cuenta' : 'Ingresar', onTap: _enviar),
        const SizedBox(height: 20),
        const Row(children: [
          Expanded(child: Divider(color: Tema.borde)),
          Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('o', style: TextStyle(color: Tema.suave))),
          Expanded(child: Divider(color: Tema.borde)),
        ]),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: _cargando ? null : _invitado,
          icon: const Icon(Icons.person_rounded),
          label: const Text('Continuar como invitado'),
        ),
        const SizedBox(height: 10),
        const Text(
          'Como invitado puedes ver todo y seguir convocatorias en este dispositivo. '
          'Luego puedes crear tu cuenta sin perder nada.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Tema.suave, fontSize: 12, height: 1.5),
        ),
        if (Config.demo) ...[
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Tema.acento.withValues(alpha: .1), borderRadius: BorderRadius.circular(14)),
            child: const Text(
              'Modo demo: cualquier correo funciona. Usa uno que contenga "admin" '
              '(p. ej. admin@demo.pe) para entrar como administrador.',
              style: TextStyle(fontSize: 12, height: 1.5),
            ),
          ),
        ],
      ]),
    );
  }
}

/// Recuperar contraseña en dos pasos: correo → código que llega por correo.
/// Funciona igual en la web y en Android (no depende de abrir un enlace).
class _DialogoRecuperar extends StatefulWidget {
  const _DialogoRecuperar({required this.email});
  final String email;
  @override
  State<_DialogoRecuperar> createState() => _DialogoRecuperarEstado();
}

class _DialogoRecuperarEstado extends State<_DialogoRecuperar> {
  late final _email = TextEditingController(text: widget.email);
  final _codigo = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _codigoEnviado = false;
  bool _ocupado = false;
  String? _error;

  Future<void> _hacer(Future<void> Function() accion) async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _ocupado = true;
      _error = null;
    });
    try {
      await accion();
    } catch (e) {
      if (mounted) setState(() => _error = mensajeError(e));
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _enviarCodigo() => _hacer(() async {
        await Sesion.recuperarClave(_email.text);
        if (mounted) setState(() => _codigoEnviado = true);
      });

  Future<void> _verificar() => _hacer(() async {
        await Sesion.verificarCodigo(_email.text, _codigo.text);
        // La sesión de recuperación lleva a "Crea tu nueva contraseña".
        // Supabase avisa la recuperación antes de terminar, así que el router
        // puede haber cerrado ya este cuadro (está saliendo con su animación).
        // Cerrarlo otra vez quitaba la pantalla nueva y todo quedaba en negro.
        if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.pop(context);
      });

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text('Recuperar contraseña'),
        content: Form(
          key: _form,
          child: SizedBox(
            width: 360,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(
                _codigoEnviado
                    ? 'Si ${_email.text.trim()} tiene una cuenta, te llegó un correo con un código. Escríbelo aquí.'
                    : 'Escribe el correo de tu cuenta y te enviaremos un código para crear una nueva contraseña.',
                style: const TextStyle(color: Tema.suave, height: 1.5),
              ),
              const SizedBox(height: 16),
              if (!_codigoEnviado)
                TextFormField(
                  controller: _email,
                  autofocus: widget.email.isEmpty,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  onFieldSubmitted: (_) => _enviarCodigo(),
                  decoration:
                      const InputDecoration(prefixIcon: Icon(Icons.mail_outline_rounded), hintText: 'Correo electrónico'),
                  validator: (v) =>
                      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : 'Correo no válido',
                )
              else ...[
                TextFormField(
                  controller: _codigo,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  textAlign: TextAlign.center,
                  maxLength: 8,
                  style: const TextStyle(fontSize: 24, letterSpacing: 8, fontWeight: FontWeight.w700),
                  onFieldSubmitted: (_) => _verificar(),
                  decoration: const InputDecoration(hintText: '000000', counterText: ''),
                  validator: (v) =>
                      RegExp(r'^\d{6,8}$').hasMatch((v ?? '').trim()) ? null : 'Escribe el código de 6 dígitos',
                ),
                Wrap(alignment: WrapAlignment.spaceBetween, children: [
                  TextButton(
                    onPressed: _ocupado
                        ? null
                        : () => setState(() {
                              _codigoEnviado = false;
                              _codigo.clear();
                              _error = null;
                            }),
                    child: const Text('Cambiar correo'),
                  ),
                  TextButton(onPressed: _ocupado ? null : _enviarCodigo, child: const Text('Reenviar código')),
                ]),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: Color(0xFFB4232A))),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: _ocupado ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
            onPressed: _ocupado ? null : (_codigoEnviado ? _verificar : _enviarCodigo),
            child: _ocupado
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text(_codigoEnviado ? 'Continuar' : 'Enviar código'),
          ),
        ],
      );
}

class _PanelLateral extends StatelessWidget {
  const _PanelLateral();
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.all(16),
        decoration: Tema.fotoOscura(radio: BorderRadius.circular(32)),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          Padding(
            padding: const EdgeInsets.all(48),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Logo(tam: 40, claro: true),
              const Spacer(),
              const Text('Información oficial,\nsin rumores.',
                  style: TextStyle(color: Colors.white, fontSize: 48, fontWeight: FontWeight.w300, height: 1.05, letterSpacing: -1.5)),
              const SizedBox(height: 16),
              Text('Convocatorias, cronogramas y documentos de la DREA y las UGEL de Ayacucho, con un asistente que cita sus fuentes.',
                  style: TextStyle(color: Colors.white.withValues(alpha: .85), fontSize: 16, height: 1.6)),
              const SizedBox(height: 32),
              for (final (icono, texto) in [
                (Icons.verified_rounded, 'Solo documentos oficiales'),
                (Icons.notifications_active_rounded, 'Avisos cuando hay novedades'),
                (Icons.auto_awesome_rounded, 'Respuestas con su fuente'),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: .18), borderRadius: BorderRadius.circular(10)),
                      child: Icon(icono, color: Colors.white, size: 18),
                    ),
                    const SizedBox(width: 12),
                    Text(texto, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                  ]),
                ),
              const Spacer(),
            ]),
          ),
        ]),
      );
}
