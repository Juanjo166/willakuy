import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../avisos_datos.dart';
import '../push.dart';
import '../sesion.dart';
import '../tema.dart';
import '../widgets.dart';

class PerfilPantalla extends StatelessWidget {
  const PerfilPantalla({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: Sesion.usuario,
      builder: (context, u, _) {
        if (u == null) return const Cargando();
        return Scaffold(
          body: ListView(padding: EdgeInsets.zero, children: [
            CabeceraGradiente(
              arriba: CircleAvatar(
                radius: 34,
                backgroundColor: Colors.white,
                child: u.invitado
                    ? const Icon(Icons.person_rounded, size: 34, color: Tema.primario)
                    : Text(u.iniciales,
                        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Tema.primario)),
              ),
              titulo: u.nombreVisible,
              subtitulo: u.invitado ? 'Navegando sin cuenta en este dispositivo' : u.email,
              abajo: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .2), borderRadius: BorderRadius.circular(20)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(u.esAdmin ? Icons.admin_panel_settings_rounded : Icons.badge_outlined, color: Colors.white, size: 16),
                  const SizedBox(width: 6),
                  Text(u.esAdmin ? 'Administrador' : (u.invitado ? 'Invitado' : 'Usuario'),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                ]),
              ),
            ),
            Contenido(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (u.invitado) ...[
                    _Opcion(
                      icono: Icons.person_add_alt_1_rounded,
                      color: Tema.primario,
                      titulo: 'Crea tu cuenta',
                      texto: 'Conserva tus seguimientos y avisos en cualquier dispositivo.',
                      destacado: true,
                      onTap: () => context.go('/login?registro=1&destino=/perfil'),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (u.esAdmin) ...[
                    _Opcion(
                      icono: Icons.dashboard_customize_rounded,
                      color: Tema.violeta,
                      titulo: 'Panel de administración',
                      texto: 'Sube documentos, procésalos con IA y gestiona convocatorias.',
                      destacado: true,
                      onTap: () => context.go('/perfil/admin'),
                    ),
                    const SizedBox(height: 12),
                  ],
                  _Opcion(
                    icono: Icons.notifications_active_rounded,
                    color: Tema.acento,
                    titulo: 'Mis avisos',
                    texto: 'Novedades de las convocatorias que sigues.',
                    onTap: () => context.go('/avisos'),
                  ),
                  const SizedBox(height: 12),
                  if (Push.disponible) ...[
                    const _AvisosPush(),
                    const SizedBox(height: 12),
                  ],
                  if (!u.invitado) ...[
                    _AvisosCorreo(email: u.email),
                    const SizedBox(height: 12),
                  ],
                  _Opcion(
                    icono: Icons.info_outline_rounded,
                    color: Tema.celeste,
                    titulo: 'Acerca de Willakuy',
                    texto: 'Proyecto de servicio social universitario · UNSCH',
                    onTap: () => context.go('/'),
                  ),
                  const SizedBox(height: 28),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFE5484D), side: const BorderSide(color: Color(0xFFF3C5C7))),
                    onPressed: () async {
                      await Sesion.salir();
                      if (context.mounted) context.go('/login');
                    },
                    icon: const Icon(Icons.logout_rounded),
                    label: Text(u.invitado ? 'Salir del modo invitado' : 'Cerrar sesión'),
                  ),
                ]),
              ),
            ),
          ]),
        );
      },
    );
  }
}

class _Opcion extends StatelessWidget {
  const _Opcion({
    required this.icono,
    required this.color,
    required this.titulo,
    required this.texto,
    required this.onTap,
    this.destacado = false,
  });
  final IconData icono;
  final Color color;
  final String titulo, texto;
  final VoidCallback onTap;
  final bool destacado;

  @override
  Widget build(BuildContext context) => TarjetaSuave(
        onTap: onTap,
        child: Row(children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              gradient: destacado ? Tema.degradado : null,
              color: destacado ? null : color.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icono, color: destacado ? Colors.white : color),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              const SizedBox(height: 2),
              Text(texto, style: const TextStyle(color: Tema.suave, fontSize: 13)),
            ]),
          ),
          const Icon(Icons.chevron_right_rounded, color: Tema.suave),
        ]),
      );
}

/// Interruptor para recibir los avisos también por correo.
class _AvisosCorreo extends StatefulWidget {
  const _AvisosCorreo({this.email});
  final String? email;
  @override
  State<_AvisosCorreo> createState() => _AvisosCorreoEstado();
}

class _AvisosCorreoEstado extends State<_AvisosCorreo> {
  bool? _activo;

  @override
  void initState() {
    super.initState();
    Avisos.correoActivo().then((v) => mounted ? setState(() => _activo = v) : null).catchError((_) {});
  }

  Future<void> _cambiar(bool v) async {
    setState(() => _activo = v);
    try {
      await Avisos.cambiarCorreo(v);
    } catch (e) {
      if (!mounted) return;
      setState(() => _activo = !v);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
    }
  }

  @override
  Widget build(BuildContext context) => TarjetaSuave(
        onTap: _activo == null ? null : () => _cambiar(!_activo!),
        child: Row(children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: Tema.primario.withValues(alpha: .12), borderRadius: BorderRadius.circular(14)),
            child: const Icon(Icons.mark_email_unread_rounded, color: Tema.primario),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Avisos por correo', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              const SizedBox(height: 2),
              Text(
                  _activo == false
                      ? 'Desactivado. Solo verás los avisos en la app.'
                      : 'Te enviamos un resumen a ${widget.email ?? 'tu correo'}.',
                  style: const TextStyle(color: Tema.suave, fontSize: 13)),
            ]),
          ),
          Switch(value: _activo ?? true, onChanged: _activo == null ? null : _cambiar),
        ]),
      );
}

/// Interruptor de notificaciones push en este dispositivo.
class _AvisosPush extends StatefulWidget {
  const _AvisosPush();
  @override
  State<_AvisosPush> createState() => _AvisosPushEstado();
}

class _AvisosPushEstado extends State<_AvisosPush> {
  bool? _activo;

  @override
  void initState() {
    super.initState();
    Push.activas().then((v) => mounted ? setState(() => _activo = v) : null).catchError((_) {});
  }

  Future<void> _cambiar(bool v) async {
    setState(() => _activo = v);
    try {
      var ok = true;
      if (v) {
        ok = await Push.activar();
      } else {
        await Push.desactivar();
      }
      if (!mounted) return;
      if (v && !ok) {
        setState(() => _activo = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Las notificaciones están bloqueadas. Actívalas en los ajustes del teléfono o del navegador.')));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _activo = !v);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(v ? Push.mensajeError(e) : 'No se pudo guardar: $e')));
    }
  }

  @override
  Widget build(BuildContext context) => TarjetaSuave(
        onTap: _activo == null ? null : () => _cambiar(!_activo!),
        child: Row(children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: Tema.primario.withValues(alpha: .12), borderRadius: BorderRadius.circular(14)),
            child: const Icon(Icons.notifications_active_rounded, color: Tema.primario),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Notificaciones', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              const SizedBox(height: 2),
              Text(
                  _activo == true
                      ? 'Te avisamos al instante en este dispositivo.'
                      : 'Desactivadas en este dispositivo.',
                  style: const TextStyle(color: Tema.suave, fontSize: 13)),
            ]),
          ),
          Switch(value: _activo ?? false, onChanged: _activo == null ? null : _cambiar),
        ]),
      );
}
