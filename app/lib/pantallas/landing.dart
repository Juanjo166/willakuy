import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../sesion.dart';
import '../tema.dart';

/// Página de presentación (primera vista en la web).
class LandingPantalla extends StatelessWidget {
  const LandingPantalla({super.key});

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width;
    final movil = ancho < 900;
    return Scaffold(
      backgroundColor: Colors.white,
      body: SingleChildScrollView(
        child: Column(children: [
          _Barra(movil: movil),
          _Hero(movil: movil),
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

class _Barra extends StatelessWidget {
  const _Barra({required this.movil});
  final bool movil;
  @override
  Widget build(BuildContext context) => _Ancho(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Row(children: [
            const Logo(tam: 36),
            const Spacer(),
            if (!movil) ...[
              TextButton(onPressed: () => context.go('/inicio'), child: const Text('Convocatorias')),
              TextButton(onPressed: () => context.go('/documentos'), child: const Text('Documentos')),
              const SizedBox(width: 12),
            ],
            if (!Sesion.activa) ...[
              OutlinedButton(onPressed: () => context.go('/login'), child: const Text('Iniciar sesión')),
              const SizedBox(width: 8),
            ],
            FilledButton(onPressed: () => context.go('/asistente'), child: const Text('Abrir asistente')),
          ]),
        ),
      );
}

class _Hero extends StatelessWidget {
  const _Hero({required this.movil});
  final bool movil;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final texto = Column(
      crossAxisAlignment: movil ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
              color: Tema.primario.withValues(alpha: .08), borderRadius: BorderRadius.circular(30)),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.verified_rounded, size: 16, color: Tema.primario),
            SizedBox(width: 6),
            Text('Solo información oficial',
                style: TextStyle(color: Tema.primario, fontWeight: FontWeight.w700, fontSize: 13)),
          ]),
        ),
        const SizedBox(height: 20),
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'Convocatorias de educación en Ayacucho, '),
            WidgetSpan(
              alignment: PlaceholderAlignment.baseline,
              baseline: TextBaseline.alphabetic,
              child: ShaderMask(
                shaderCallback: (r) => Tema.degradado.createShader(r),
                child: Text('claras y al día.',
                    style: (movil ? t.headlineLarge : t.displayMedium)
                        ?.copyWith(fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: -1)),
              ),
            ),
          ]),
          textAlign: movil ? TextAlign.center : TextAlign.start,
          style: (movil ? t.headlineLarge : t.displayMedium)
              ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.15),
        ),
        const SizedBox(height: 20),
        Text(
          'Encuentra plazas de la DREA y las UGEL, revisa cronogramas actualizados y pregúntale al asistente. '
          'Cada respuesta viene con el documento oficial que la respalda.',
          textAlign: movil ? TextAlign.center : TextAlign.start,
          style: t.titleMedium?.copyWith(color: Tema.suave, height: 1.6, fontWeight: FontWeight.w400),
        ),
        const SizedBox(height: 32),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          alignment: WrapAlignment.center,
          children: [
            BotonDegradado(texto: 'Comenzar', icono: Icons.arrow_forward_rounded, onTap: () => context.go('/inicio')),
            OutlinedButton.icon(
              onPressed: () => context.go('/asistente'),
              icon: const Icon(Icons.auto_awesome_rounded, size: 18),
              label: const Text('Preguntar al asistente'),
            ),
          ],
        ),
      ],
    );

    return _Ancho(
      child: Padding(
        padding: EdgeInsets.only(top: movil ? 16 : 40),
        child: movil
            ? Column(children: [texto, const SizedBox(height: 40), const _Ilustracion(alto: 380)])
            : Row(children: [
                const Expanded(flex: 5, child: _Ilustracion(alto: 520)),
                const SizedBox(width: 64),
                Expanded(flex: 6, child: texto),
              ]),
      ),
    );
  }
}

/// Panel con degradado y una conversación de ejemplo flotando.
class _Ilustracion extends StatelessWidget {
  const _Ilustracion({required this.alto});
  final double alto;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: alto,
      decoration: BoxDecoration(gradient: Tema.degradado, borderRadius: BorderRadius.circular(32)),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        Positioned(right: -60, top: -60, child: _Circulo(220, .10)),
        Positioned(left: -40, bottom: -70, child: _Circulo(200, .08)),
        Positioned(right: 40, bottom: 90, child: _Circulo(70, .12)),
        Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Align(
              alignment: Alignment.centerRight,
              child: _Burbuja(
                color: Colors.white.withValues(alpha: .18),
                child: const Text('¿Cuándo es la entrevista del D.L. 276?',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              ),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: _Burbuja(
                color: Colors.white,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Row(mainAxisSize: MainAxisSize.min, children: [
                    Logo(tam: 22, conTexto: false),
                    SizedBox(width: 8),
                    Text('Asistente', style: TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                  const SizedBox(height: 10),
                  const Text('Se reprogramó para el 14/12/2026 por feriado regional.',
                      style: TextStyle(height: 1.4)),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                        color: Tema.fondo, borderRadius: BorderRadius.circular(12)),
                    child: const Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.description_rounded, size: 14, color: Tema.primario),
                      SizedBox(width: 6),
                      Text('Comunicado DEMO-2026-114 · pág. 1',
                          style: TextStyle(fontSize: 12, color: Tema.primario, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: _Burbuja(
                color: Colors.white,
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.notifications_active_rounded, color: Tema.acento, size: 20),
                  SizedBox(width: 8),
                  Text('Nuevo documento publicado', style: TextStyle(fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Circulo extends StatelessWidget {
  const _Circulo(this.d, this.a);
  final double d, a;
  @override
  Widget build(BuildContext context) => Container(
      width: d,
      height: d,
      decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: a)));
}

class _Burbuja extends StatelessWidget {
  const _Burbuja({required this.child, required this.color});
  final Widget child;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(maxWidth: 330),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 24, offset: Offset(0, 10))],
        ),
        child: child,
      );
}

class _Caracteristicas extends StatelessWidget {
  const _Caracteristicas({required this.movil});
  final bool movil;

  static const _items = [
    (Icons.work_rounded, 'Convocatorias en un lugar', 'DREA y UGEL de Ayacucho, con filtros por estado y entidad.', Tema.primario),
    (Icons.auto_awesome_rounded, 'Asistente con fuentes', 'Responde solo con documentos oficiales y te muestra cuál y en qué página.', Tema.violeta),
    (Icons.event_available_rounded, 'Cronogramas al día', 'Si un comunicado reprograma fechas, verás siempre el cronograma vigente.', Tema.celeste),
    (Icons.notifications_active_rounded, 'Avisos sin registro', 'Sigue una convocatoria y te avisamos cuando haya documentos nuevos.', Tema.acento),
  ];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return _Ancho(
      child: Column(children: [
        Text('Todo lo que necesitas para postular',
            textAlign: TextAlign.center, style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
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
                  Text(titulo, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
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
    ('1', 'Busca', 'Elige la convocatoria que te interesa.'),
    ('2', 'Pregunta', 'Consulta fechas, requisitos o resultados.'),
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
            Text(titulo, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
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
          Text('Así de simple', style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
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
          decoration: BoxDecoration(gradient: Tema.degradado, borderRadius: BorderRadius.circular(32)),
          child: Column(children: [
            Text('¿Tienes una duda sobre tu convocatoria?',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Text('Pregúntale a Willakuy. Gratis y sin crear cuenta.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white.withValues(alpha: .85), fontSize: 16)),
            const SizedBox(height: 28),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Tema.primario),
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
