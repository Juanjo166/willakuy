import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../riel.dart';
import '../tema.dart';
import 'portada.dart';

/// Página de presentación (primera vista en la web).
class LandingPantalla extends StatelessWidget {
  const LandingPantalla({super.key});

  // Barra inferior en móvil: la misma píldora que en los módulos.
  static const _destinos = [
    (Icons.home_outlined, Icons.home_rounded, 'Inicio', '/'),
    (Icons.grid_view_outlined, Icons.grid_view_rounded, 'Convocatorias', '/inicio'),
    (Icons.auto_awesome_outlined, Icons.auto_awesome_rounded, 'Asistente', '/asistente'),
    (Icons.description_outlined, Icons.description_rounded, 'Documentos', '/documentos'),
    (Icons.notifications_none_rounded, Icons.notifications_rounded, 'Avisos', '/avisos'),
  ];

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width;
    final movil = ancho < 900;
    return Scaffold(
      backgroundColor: Colors.white,
      bottomNavigationBar: movil
          ? BarraMovil(
              destinos: [for (final (i, s, t, _) in _destinos) (i, s, t)],
              actual: 0,
              onIr: (i) => context.go(_destinos[i].$4),
            )
          : null,
      body: SingleChildScrollView(
        child: Column(children: [
          Portada(movil: movil),
          const SizedBox(height: 72),
          _Caracteristicas(movil: movil),
          const SizedBox(height: 72),
          _Pasos(movil: movil),
          const SizedBox(height: 72),
          _Llamado(movil: movil),
          const _Pie(),
        ]),
      ),
    );
  }
}

class _Ancho extends StatelessWidget {
  const _Ancho({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1180),
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: child),
        ),
      );
}

class _Caracteristicas extends StatelessWidget {
  const _Caracteristicas({required this.movil});
  final bool movil;

  static const _items = [
    (Icons.work_rounded, 'Convocatorias en un lugar', 'DREA y UGEL de Ayacucho, siempre con el cronograma vigente.', Tema.primario),
    (Icons.auto_awesome_rounded, 'Asistente con fuentes', 'Responde solo con documentos oficiales y te muestra cuál y en qué página.', Tema.violeta),
    (Icons.gavel_rounded, 'Resoluciones y normas', 'Resoluciones y directivas de la DREA, la Ley de Reforma Magisterial y la norma de matrícula.', Tema.celeste),
    (Icons.notifications_active_rounded, 'Avisos sin registro', 'Sigue una convocatoria y te avisamos cuando haya documentos nuevos.', Tema.acento),
  ];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return _Ancho(
      child: Column(children: [
        Text('Todo lo que necesitas, en un solo lugar',
            textAlign: TextAlign.center,
            style: t.displaySmall?.copyWith(fontWeight: FontWeight.w300, letterSpacing: -1)),
        const SizedBox(height: 12),
        Text('Sin buscar en diez páginas distintas ni depender de rumores.',
            textAlign: TextAlign.center, style: t.titleMedium?.copyWith(color: Tema.suave)),
        const SizedBox(height: 40),
        Wrap(
          spacing: 20,
          runSpacing: 20,
          alignment: WrapAlignment.center,
          children: [
            for (final (icono, titulo, texto, color) in _items)
              Container(
                width: movil ? double.infinity : 265,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: Tema.borde),
                  boxShadow: Tema.sombra,
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(14)),
                    child: Icon(icono, color: color),
                  ),
                  const SizedBox(height: 18),
                  Text(titulo, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Text(texto, style: t.bodyMedium?.copyWith(color: Tema.suave, height: 1.5)),
                ]),
              ),
          ],
        ),
      ]),
    );
  }
}

class _Pasos extends StatelessWidget {
  const _Pasos({required this.movil});
  final bool movil;

  static const _pasos = [
    ('1', 'Busca', 'Encuentra la convocatoria, resolución o norma que te interesa.'),
    ('2', 'Pregunta', 'Consulta fechas, requisitos, trámites o resultados.'),
    ('3', 'Verifica', 'Abre el documento oficial citado.'),
  ];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final hijos = [
      for (final (n, titulo, texto) in _pasos)
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            Container(
              width: 56,
              height: 56,
              alignment: Alignment.center,
              decoration: const BoxDecoration(gradient: Tema.degradado, shape: BoxShape.circle),
              child: Text(n, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(height: 14),
            Text(titulo, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(texto, textAlign: TextAlign.center, style: t.bodyMedium?.copyWith(color: Tema.suave)),
          ]),
        ),
    ];
    return Container(
      color: Tema.fondo,
      padding: const EdgeInsets.symmetric(vertical: 64),
      child: _Ancho(
        child: Column(children: [
          Text('Así de simple', style: t.displaySmall?.copyWith(fontWeight: FontWeight.w300, letterSpacing: -1)),
          const SizedBox(height: 32),
          movil
              ? Column(children: hijos)
              : Row(children: [for (final h in hijos) Expanded(child: h)]),
        ]),
      ),
    );
  }
}

class _Llamado extends StatelessWidget {
  const _Llamado({required this.movil});
  final bool movil;
  @override
  Widget build(BuildContext context) => _Ancho(
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.all(movil ? 32 : 56),
          decoration: Tema.fotoOscura(radio: BorderRadius.circular(32)),
          child: Column(children: [
            Text('¿Tienes una duda sobre un trámite o convocatoria?',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(color: Colors.white, fontWeight: FontWeight.w300, letterSpacing: -.5)),
            const SizedBox(height: 12),
            Text('Pregúntale a Willakuy. Gratis y sin crear cuenta.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white.withValues(alpha: .85), fontSize: 16)),
            const SizedBox(height: 28),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Tema.tinta),
              onPressed: () => context.go('/asistente'),
              icon: const Icon(Icons.auto_awesome_rounded, size: 18),
              label: const Text('Abrir asistente'),
            ),
          ]),
        ),
      );
}

class _Pie extends StatelessWidget {
  const _Pie();
  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Column(children: [
          Logo(tam: 28),
          SizedBox(height: 10),
          Text('Proyecto de servicio social universitario · UNSCH',
              style: TextStyle(color: Tema.suave, fontSize: 13)),
        ]),
      );
}
