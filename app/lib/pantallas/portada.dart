import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show RealtimeChannel;

import '../datos.dart';
import '../riel.dart';
import '../sesion.dart';
import '../tema.dart';

/// Colores de la portada: tonos tierra que acompañan la foto del Arco.
class _C {
  static const tinta = Tema.tinta;
  static const suave = Color(0xFF5D554D);
  static const rojo = Tema.primario;
  static const crema = Tema.crema;
}

const _foto = Tema.foto;

/// Primera pantalla del landing: foto del Arco de Ayacucho de fondo,
/// navegación y tarjetas con efecto vidrio.
class Portada extends StatefulWidget {
  const Portada({required this.movil, super.key});
  final bool movil;

  @override
  State<Portada> createState() => _PortadaState();
}

class _PortadaState extends State<Portada> {
  List<Map<String, dynamic>>? _convocatorias;
  ({int documentos, int acervo})? _documentos;
  int _actual = 0;

  RealtimeChannel? _canal;
  Timer? _espera, _periodico;

  @override
  void initState() {
    super.initState();
    _recargar();
    // Se actualiza sola: al instante cuando cambia un documento o una convocatoria (Realtime)
    // y, por si se corta la conexión, cada 5 minutos.
    _canal = Datos.escucharPortada(() {
      _espera?.cancel(); // la importación cambia varias filas seguidas: se recarga una sola vez
      _espera = Timer(const Duration(seconds: 3), _recargar);
    });
    _periodico = Timer.periodic(const Duration(minutes: 5), (_) => _recargar());
  }

  @override
  void dispose() {
    _espera?.cancel();
    _periodico?.cancel();
    if (_canal != null) Datos.dejarDeEscuchar(_canal!);
    super.dispose();
  }

  void _recargar() {
    if (!mounted) return;
    _cargar();
    _cargarDocumentos();
  }

  Future<void> _cargar() async {
    try {
      final lista = await Datos.convocatorias();
      if (!mounted) return;
      // Sigue mostrando la misma convocatoria destacada aunque la lista cambie de orden
      final vista = _convocatorias?.isNotEmpty == true ? _convocatorias![_actual % _convocatorias!.length]['id'] : null;
      final i = lista.indexWhere((c) => c['id'] == vista);
      setState(() {
        _convocatorias = lista;
        _actual = i < 0 ? 0 : i;
      });
    } catch (_) {
      // Sin red: si ya había datos se conservan
      if (mounted && _convocatorias == null) setState(() => _convocatorias = const []);
    }
  }

  Future<void> _cargarDocumentos() async {
    try {
      final c = await Datos.cifrasDocumentos();
      if (mounted) setState(() => _documentos = c);
    } catch (_) {/* la cifra queda en "—" */}
  }

  void _mover(int paso) {
    final n = _convocatorias?.length ?? 0;
    if (n == 0) return;
    setState(() => _actual = (_actual + paso) % n);
  }

  @override
  Widget build(BuildContext context) {
    final tam = MediaQuery.sizeOf(context);
    final movil = widget.movil;
    final destacada = _Destacada(
      convocatorias: _convocatorias,
      actual: _actual,
      onMover: _mover,
      movil: movil,
    );

    final contenido = movil
        ? Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const _Nav(compacta: true),
              const SizedBox(height: 48),
              const _Texto(movil: true),
              const SizedBox(height: 40),
              destacada,
              const SizedBox(height: 14),
              const _TarjetaAsistente(),
            ]),
          )
        : Padding(
            padding: const EdgeInsets.fromLTRB(28, 22, 24, 22),
            child: Column(children: [
              _Nav(compacta: tam.width < 1050),
              Expanded(
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  // Espacio de la barra lateral, que se dibuja aparte en posición fija.
                  if (tam.width >= 1150) const SizedBox(width: 102),
                  const Expanded(
                    child: Padding(padding: EdgeInsets.only(top: 44), child: _Texto(movil: false)),
                  ),
                  const Padding(padding: EdgeInsets.only(top: 44), child: _Etiquetas()),
                ]),
              ),
              SizedBox(
                height: 176,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  if (tam.width >= 1150) const SizedBox(width: 102),
                  Expanded(flex: 125, child: destacada),
                  const SizedBox(width: 20),
                  Expanded(flex: 100, child: _Cifras(convocatorias: _convocatorias, documentos: _documentos)),
                  const SizedBox(width: 20),
                  const Expanded(flex: 58, child: _TarjetaAsistente()),
                ]),
              ),
            ]),
          );

    return Padding(
      padding: EdgeInsets.all(movil ? 10 : 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(movil ? 24 : 30),
        child: SizedBox(
          height: movil ? null : (tam.height - 32).clamp(720.0, 900.0),
          child: Stack(children: [
            Positioned.fill(
              child: Image.asset(_foto,
                  fit: BoxFit.cover, alignment: const Alignment(.45, -.2), filterQuality: FilterQuality.high),
            ),
            // Velo cálido para que el texto se lea sobre la foto.
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: movil
                      ? LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            _C.crema.withValues(alpha: .92),
                            _C.crema.withValues(alpha: .78),
                            _C.crema.withValues(alpha: .35),
                          ],
                          stops: const [0, .45, 1],
                        )
                      : LinearGradient(
                          colors: [
                            _C.crema.withValues(alpha: .97),
                            _C.crema.withValues(alpha: .86),
                            _C.crema.withValues(alpha: .3),
                            _C.crema.withValues(alpha: 0),
                          ],
                          stops: const [0, .32, .54, .72],
                        ),
                ),
              ),
            ),
            if (!movil)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [_C.crema.withValues(alpha: .5), _C.crema.withValues(alpha: 0)],
                      stops: const [0, .35],
                    ),
                  ),
                ),
              ),
            if (movil) contenido else Positioned.fill(child: contenido),
            // Barra lateral en la misma posición de pantalla que en los módulos
            // (se resta el margen de 16 que rodea la portada).
            if (!movil && tam.width >= 1150)
              Positioned(
                left: RielNavegacion.izquierda - 16,
                top: RielNavegacion.arriba - 16,
                child: RielNavegacion(actual: '/', onIr: (ruta) => context.go(ruta)),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Fondo translúcido con desenfoque.
class _Vidrio extends StatelessWidget {
  const _Vidrio({
    required this.child,
    this.radio = 28,
    this.padding = EdgeInsets.zero,
    this.opacidad = .74,
  });
  final Widget child;

  /// Cuánto tapa el fondo crema la foto (0 = transparente, 1 = sólido).
  final double opacidad;
  final double radio;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radio),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: _C.crema.withValues(alpha: opacidad),
              borderRadius: BorderRadius.circular(radio),
              border: Border.all(color: Colors.white.withValues(alpha: .5)),
            ),
            child: child,
          ),
        ),
      );
}

class _Circulo extends StatelessWidget {
  const _Circulo({required this.child, this.tam = 40, this.color = Colors.white, this.onTap, this.borde});
  final Widget child;
  final double tam;
  final Color color;
  final VoidCallback? onTap;
  final Color? borde;

  @override
  Widget build(BuildContext context) => Material(
        color: color,
        shape: CircleBorder(side: borde == null ? BorderSide.none : BorderSide(color: borde!, width: 1.5)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(width: tam, height: tam, child: Center(child: child)),
        ),
      );
}

class _Nav extends StatelessWidget {
  const _Nav({required this.compacta});
  final bool compacta;

  @override
  Widget build(BuildContext context) {
    final enlaces = [
      ('Inicio', '/'),
      ('Convocatorias', '/inicio'),
      ('Documentos', '/documentos'),
      ('Asistente', '/asistente'),
      ('Avisos', '/avisos'),
    ];
    final activa = Sesion.activa;
    return Row(children: [
      InkWell(
        onTap: () => context.go('/'),
        child: Row(children: [
          const Logo(tam: 36, conTexto: false),
          const SizedBox(width: 12),
          const Text('WILLAKUY',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, letterSpacing: 4.5, color: _C.tinta)),
        ]),
      ),
      const Spacer(),
      if (!compacta) ...[
        _Vidrio(
          radio: 40,
          padding: const EdgeInsets.all(5),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final (i, (texto, ruta)) in enlaces.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Material(
                  color: i == 0 ? _C.tinta : Colors.transparent,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => context.go(ruta),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                      child: Text(texto,
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: i == 0 ? Colors.white : _C.tinta)),
                    ),
                  ),
                ),
              ),
          ]),
        ),
        const Spacer(),
        _Circulo(
          tam: 44,
          color: _C.crema.withValues(alpha: .8),
          onTap: () => context.go('/inicio'),
          child: const Icon(Icons.search_rounded, size: 18, color: _C.tinta),
        ),
        const SizedBox(width: 14),
      ],
      Material(
        color: _C.tinta,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.go(activa ? '/perfil' : '/login'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 6, 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(activa ? 'Mi perfil' : 'Iniciar sesión',
                  style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w500)),
              const SizedBox(width: 12),
              Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                child: const Icon(Icons.arrow_forward_rounded, size: 16, color: _C.tinta),
              ),
            ]),
          ),
        ),
      ),
    ]);
  }
}

class _Texto extends StatelessWidget {
  const _Texto({required this.movil});
  final bool movil;

  @override
  Widget build(BuildContext context) {
    final grande = movil ? 46.0 : 76.0;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('DREA   —   UGEL   —   AYACUCHO',
            style: TextStyle(fontSize: 10.5, letterSpacing: 3.5, fontWeight: FontWeight.w500, color: _C.suave)),
        const SizedBox(height: 22),
        Text.rich(
          const TextSpan(children: [
            TextSpan(text: 'Documentos\noficiales, claros y '),
            TextSpan(text: 'al día', style: TextStyle(color: _C.rojo)),
          ]),
          style: TextStyle(
              fontSize: grande, fontWeight: FontWeight.w300, height: 1, letterSpacing: -grande * .03, color: _C.tinta),
        ),
        const SizedBox(height: 22),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 410),
          child: const Text(
            'Convocatorias, resoluciones, directivas y normas de la DREA y las UGEL de Ayacucho, '
            'con el documento oficial que respalda cada dato.',
            style: TextStyle(fontSize: 15, height: 1.6, color: _C.suave),
          ),
        ),
        const SizedBox(height: 28),
        Wrap(spacing: 18, runSpacing: 14, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Material(
            color: _C.tinta,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => context.go('/inicio'),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24, vertical: 15),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('Ver convocatorias',
                      style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w500)),
                  SizedBox(width: 12),
                  Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 16),
                ]),
              ),
            ),
          ),
          Material(
            color: Colors.transparent,
            shape: const StadiumBorder(side: BorderSide(color: _C.tinta)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => context.go('/documentos'),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                child: Text('Ver documentos',
                    style: TextStyle(color: _C.tinta, fontSize: 13.5, fontWeight: FontWeight.w500)),
              ),
            ),
          ),
          InkWell(
            onTap: () => context.go('/asistente'),
            borderRadius: BorderRadius.circular(30),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              _Circulo(
                tam: 42,
                color: Colors.transparent,
                borde: _C.tinta,
                child: Icon(Icons.auto_awesome_rounded, size: 17, color: _C.tinta),
              ),
              SizedBox(width: 12),
              Text('Preguntar al asistente',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: _C.tinta)),
            ]),
          ),
        ]),
      ]),
    );
  }
}

class _Etiquetas extends StatelessWidget {
  const _Etiquetas();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.only(left: 12),
        decoration: const BoxDecoration(border: Border(left: BorderSide(color: Colors.white, width: 1.5))),
        child: const Text(
          'OFICIAL\nACTUALIZADO\nGRATUITO\nCON FUENTE',
          style: TextStyle(
            fontSize: 10,
            height: 1.9,
            letterSpacing: 1.2,
            fontWeight: FontWeight.w600,
            color: Colors.white,
            shadows: [Shadow(color: Color(0x88000000), blurRadius: 8)],
          ),
        ),
      );
}

String _estado(String? e) => switch (e) {
      'abierta' => 'Abierta',
      'en_proceso' => 'En proceso',
      'cerrada' => 'Cerrada',
      _ => e ?? '',
    };

class _Destacada extends StatelessWidget {
  const _Destacada({required this.convocatorias, required this.actual, required this.onMover, required this.movil});
  final List<Map<String, dynamic>>? convocatorias;
  final int actual;
  final void Function(int) onMover;
  final bool movil;

  @override
  Widget build(BuildContext context) {
    final lista = convocatorias;
    final c = (lista == null || lista.isEmpty) ? null : lista[actual % lista.length];
    String dos(int n) => n.toString().padLeft(2, '0');

    final Widget txt;
    if (lista == null) {
      txt = const Center(child: CircularProgressIndicator(strokeWidth: 2, color: _C.tinta));
    } else if (c == null) {
      txt = const Align(
        alignment: Alignment.centerLeft,
        child: Text('Pronto publicaremos convocatorias.', style: TextStyle(color: _C.suave)),
      );
    } else {
      txt = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Text('${c['titulo'] ?? ''}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500, height: 1.25, color: _C.tinta)),
          ),
          const SizedBox(width: 10),
          Text('${dos(actual % lista.length + 1)} / ${dos(lista.length)}',
              style: const TextStyle(fontSize: 10.5, letterSpacing: 1, color: _C.suave)),
        ]),
        const SizedBox(height: 6),
        Text('${c['entidad'] ?? ''} · ${_estado(c['estado'] as String?)}',
            style: const TextStyle(fontSize: 12, color: _C.suave)),
        const SizedBox(height: 8),
        InkWell(
          onTap: () => context.go('/inicio/convocatoria/${c['id']}'),
          child: const Text('Ver convocatoria →',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _C.tinta)),
        ),
        const Spacer(),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          _Circulo(
            tam: 38,
            color: Colors.white.withValues(alpha: .75),
            onTap: () => onMover(-1),
            child: const Icon(Icons.arrow_back_rounded, size: 16, color: _C.tinta),
          ),
          const SizedBox(width: 8),
          _Circulo(
            tam: 38,
            color: _C.tinta,
            onTap: () => onMover(1),
            child: const Icon(Icons.arrow_forward_rounded, size: 16, color: Colors.white),
          ),
        ]),
      ]);
    }

    return _Vidrio(
      opacidad: .4,
      padding: const EdgeInsets.all(13),
      child: SizedBox(
        height: 150,
        child: Row(children: [
          Container(
            width: movil ? 104 : 150,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              image: const DecorationImage(image: AssetImage(_foto), fit: BoxFit.cover, filterQuality: FilterQuality.high),
            ),
            padding: const EdgeInsets.all(12),
            alignment: Alignment.topLeft,
            child: const Text('DESTACADA',
                style: TextStyle(
                    fontSize: 8.5,
                    letterSpacing: 2,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                    shadows: [Shadow(color: Color(0x99000000), blurRadius: 6)])),
          ),
          const SizedBox(width: 16),
          Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(0, 6, 4, 2), child: txt)),
        ]),
      ),
    );
  }
}

class _Cifras extends StatelessWidget {
  const _Cifras({required this.convocatorias, required this.documentos});
  final List<Map<String, dynamic>>? convocatorias;
  final ({int documentos, int acervo})? documentos;

  @override
  Widget build(BuildContext context) {
    final l = convocatorias;
    final abiertas = l == null ? '—' : '${l.where((c) => c['estado'] != 'cerrada').length}';
    final d = documentos;
    final items = [
      (Icons.event_available_outlined, abiertas, 'Convocatorias vigentes'),
      (Icons.description_outlined, d == null ? '—' : '${d.documentos}', 'Documentos oficiales'),
      (Icons.gavel_rounded, d == null ? '—' : '${d.acervo}', 'Resoluciones, directivas y normas'),
    ];
    return _Vidrio(
      opacidad: .4,
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 8),
      child: Row(children: [
        for (final (i, (icono, valor, texto)) in items.indexed)
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                border: i == 0 ? null : const Border(left: BorderSide(color: Color(0x1A000000))),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icono, size: 22, color: _C.tinta),
                const SizedBox(height: 14),
                Text(valor, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w500, color: _C.tinta)),
                const SizedBox(height: 2),
                Text(texto, maxLines: 2, style: const TextStyle(fontSize: 11, color: _C.suave)),
              ]),
            ),
          ),
      ]),
    );
  }
}

class _TarjetaAsistente extends StatelessWidget {
  const _TarjetaAsistente();

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Material(
            color: const Color(0x991E1A16),
            child: InkWell(
              onTap: () => context.go('/asistente'),
              child: Container(
                height: 176,
                padding: const EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(color: _C.rojo, shape: BoxShape.circle),
                      child: const Icon(Icons.forum_rounded, color: Colors.white, size: 20),
                    ),
                    const Spacer(),
                    Container(
                      width: 34,
                      height: 34,
                      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                      child: const Icon(Icons.north_east_rounded, size: 16, color: _C.tinta),
                    ),
                  ]),
                  const Spacer(),
                  const Text('¿Tienes dudas?\nPregúntale al asistente',
                      style: TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w500, height: 1.25)),
                  const SizedBox(height: 6),
                  Text('Cada respuesta con su documento oficial.',
                      style: TextStyle(color: Colors.white.withValues(alpha: .7), fontSize: 11)),
                ]),
              ),
            ),
          ),
        ),
      );
}
