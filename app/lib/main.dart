import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'pantallas/admin.dart';
import 'pantallas/avisos.dart';
import 'pantallas/convocatoria_detalle.dart';
import 'pantallas/convocatorias.dart';
import 'pantallas/documentos.dart';
import 'pantallas/landing.dart';
import 'pantallas/login.dart';
import 'pantallas/perfil.dart';
import 'pantallas/preguntar.dart';
import 'sesion.dart';
import 'tema.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es_PE');
  if (!Config.demo) {
    await Supabase.initialize(url: Config.supabaseUrl, publishableKey: Config.supabaseAnonKey);
  }
  await Sesion.iniciar();
  runApp(const WillakuyApp());
}

final _router = GoRouter(
  // En la web se abre la landing; en Android, directo a la app.
  initialLocation: kIsWeb ? '/' : '/inicio',
  refreshListenable: Sesion.usuario,
  redirect: (context, state) {
    final ruta = state.matchedLocation;
    final publica = ruta == '/' || ruta == '/login';
    if (!Sesion.activa && !publica) {
      return Uri(path: '/login', queryParameters: {'destino': state.uri.toString()}).toString();
    }
    if (Sesion.activa && ruta == '/login' && state.uri.queryParameters['registro'] == null) {
      return state.uri.queryParameters['destino'] ?? '/inicio';
    }
    if (ruta.startsWith('/perfil/admin') && !Sesion.esAdmin) return '/perfil';
    return null;
  },
  routes: [
    GoRoute(path: '/', builder: (_, _) => const LandingPantalla()),
    GoRoute(
      path: '/login',
      builder: (_, s) => LoginPantalla(
        registro: s.uri.queryParameters['registro'] != null,
        destino: s.uri.queryParameters['destino'],
      ),
    ),
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => _Marco(shell: shell),
      branches: [
        StatefulShellBranch(routes: [
          GoRoute(
            path: '/inicio',
            builder: (_, _) => const ConvocatoriasPantalla(),
            routes: [
              GoRoute(
                path: 'convocatoria/:id',
                builder: (_, s) => ConvocatoriaDetallePantalla(id: s.pathParameters['id']!),
              ),
            ],
          ),
        ]),
        StatefulShellBranch(routes: [GoRoute(path: '/asistente', builder: (_, _) => const PreguntarPantalla())]),
        StatefulShellBranch(routes: [GoRoute(path: '/documentos', builder: (_, _) => const DocumentosPantalla())]),
        StatefulShellBranch(routes: [GoRoute(path: '/avisos', builder: (_, _) => const AvisosPantalla())]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: '/perfil',
            builder: (_, _) => const PerfilPantalla(),
            routes: [GoRoute(path: 'admin', builder: (_, _) => const AdminPantalla())],
          ),
        ]),
      ],
    ),
  ],
);

class WillakuyApp extends StatelessWidget {
  const WillakuyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp.router(
        title: 'Willakuy',
        debugShowCheckedModeBanner: false,
        theme: Tema.claro(),
        routerConfig: _router,
        locale: const Locale('es', 'PE'),
        supportedLocales: const [Locale('es', 'PE')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
      );
}

/// Barra inferior en móvil; columna de íconos a la izquierda en pantallas anchas.
class _Marco extends StatelessWidget {
  const _Marco({required this.shell});
  final StatefulNavigationShell shell;

  static const _destinos = [
    (Icons.home_outlined, Icons.home_rounded, 'Inicio'),
    (Icons.auto_awesome_outlined, Icons.auto_awesome_rounded, 'Asistente'),
    (Icons.description_outlined, Icons.description_rounded, 'Documentos'),
    (Icons.notifications_none_rounded, Icons.notifications_rounded, 'Avisos'),
    (Icons.person_outline_rounded, Icons.person_rounded, 'Perfil'),
  ];

  void _ir(int i) => shell.goBranch(i, initialLocation: i == shell.currentIndex);

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width >= 800;
    if (ancho) {
      return Scaffold(
        body: Row(children: [
          Container(
            width: 88,
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(right: BorderSide(color: Tema.borde)),
            ),
            child: Column(children: [
              const SizedBox(height: 20),
              InkWell(
                onTap: () => context.go('/'),
                borderRadius: BorderRadius.circular(12),
                child: const Logo(tam: 42, conTexto: false),
              ),
              const SizedBox(height: 32),
              for (var i = 0; i < _destinos.length - 1; i++)
                _ItemLateral(
                  icono: _destinos[i].$1,
                  iconoSel: _destinos[i].$2,
                  texto: _destinos[i].$3,
                  sel: shell.currentIndex == i,
                  onTap: () => _ir(i),
                ),
              const Spacer(),
              _AvatarLateral(sel: shell.currentIndex == 4, onTap: () => _ir(4)),
              const SizedBox(height: 20),
            ]),
          ),
          Expanded(child: shell),
        ]),
      );
    }
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: _ir,
        destinations: [
          for (final (i, s, t) in _destinos)
            NavigationDestination(icon: Icon(i), selectedIcon: Icon(s, color: Tema.primario), label: t),
        ],
      ),
    );
  }
}

class _ItemLateral extends StatelessWidget {
  const _ItemLateral({
    required this.icono,
    required this.iconoSel,
    required this.texto,
    required this.sel,
    required this.onTap,
  });
  final IconData icono, iconoSel;
  final String texto;
  final bool sel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Tooltip(
          message: texto,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(16),
            child: Column(children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: sel ? Tema.degradado : null,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: sel ? Tema.sombra : null,
                ),
                child: Icon(sel ? iconoSel : icono, color: sel ? Colors.white : Tema.suave),
              ),
              const SizedBox(height: 4),
              Text(texto,
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                      color: sel ? Tema.primario : Tema.suave)),
            ]),
          ),
        ),
      );
}

class _AvatarLateral extends StatelessWidget {
  const _AvatarLateral({required this.sel, required this.onTap});
  final bool sel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: Sesion.usuario,
        builder: (context, u, _) => Tooltip(
          message: u == null ? 'Perfil' : '${u.nombreVisible}${u.esAdmin ? ' · Administrador' : ''}',
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(shape: BoxShape.circle, gradient: sel ? Tema.degradado : null),
              child: CircleAvatar(
                radius: 21,
                backgroundColor: sel ? Colors.white : Tema.primario.withValues(alpha: .12),
                child: u == null || u.invitado
                    ? const Icon(Icons.person_rounded, color: Tema.primario)
                    : Text(u.iniciales, style: const TextStyle(fontWeight: FontWeight.w800, color: Tema.primario)),
              ),
            ),
          ),
        ),
      );
}
