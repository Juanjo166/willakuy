import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../datos.dart';
import '../push.dart';
import '../tema.dart';
import '../widgets.dart';

class ConvocatoriaDetallePantalla extends StatefulWidget {
  const ConvocatoriaDetallePantalla({required this.id, super.key});
  final String id;
  @override
  State<ConvocatoriaDetallePantalla> createState() => _Estado();
}

class _Estado extends State<ConvocatoriaDetallePantalla> {
  late final _futuro = Datos.convocatoria(widget.id);
  bool? _sigue;

  @override
  void initState() {
    super.initState();
    Datos.sigue(widget.id).then((v) => mounted ? setState(() => _sigue = v) : null).catchError((_) {});
  }

  Future<void> _alternar() async {
    final nuevo = !(_sigue ?? false);
    setState(() => _sigue = nuevo);
    try {
      await Datos.seguir(widget.id, nuevo);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          shape: const StadiumBorder(),
          content: Text(nuevo
              ? 'Te avisaremos de documentos nuevos, cambios y fechas próximas.'
              : 'Dejaste de seguir esta convocatoria.'),
        ));
        if (nuevo) await Push.ofrecer(context); // una sola vez: ¿activar notificaciones?
      }
    } catch (_) {
      setState(() => _sigue = !nuevo);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: FutureBuilder(
        future: _futuro,
        builder: (context, snap) {
          if (snap.hasError) return Vacio('No se pudo cargar: ${snap.error}');
          if (!snap.hasData) return const Cargando();
          final c = snap.data!;
          final docs = List<Map<String, dynamic>>.from(c['documentos'] ?? [])
            ..sort((a, b) => '${b['fecha_publicacion']}'.compareTo('${a['fecha_publicacion']}'));
          final crono = List<Map<String, dynamic>>.from(c['cronograma'] ?? []);
          // Cronograma del documento más reciente que lo tenga
          final docCrono = docs.firstWhere(
              (d) => crono.any((r) => r['documento_id'] == d['id']),
              orElse: () => {});
          final filas = crono.where((r) => r['documento_id'] == docCrono['id']).toList()
            ..sort((a, b) => (a['orden'] ?? 0).compareTo(b['orden'] ?? 0));
          final hoy = DateTime.now().toIso8601String().substring(0, 10);
          final siguiente = filas.indexWhere((f) => '${f['termino'] ?? f['inicio']}'.compareTo(hoy) >= 0);

          return ListView(
            padding: EdgeInsets.zero,
            children: [
              CabeceraGradiente(
                atras: true,
                arriba: Row(children: [
                  _EtiquetaBlanca(c['estado']),
                  const SizedBox(width: 8),
                  const Icon(Icons.account_balance_rounded, size: 16, color: Colors.white70),
                  const SizedBox(width: 4),
                  Text(c['entidad'], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                ]),
                titulo: c['titulo'],
                subtitulo: 'Actualizado el ${fecha(c['actualizado_en'])} · ${docs.length} documentos',
                abajo: Wrap(spacing: 10, runSpacing: 10, children: [
                  if (_sigue != null)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: Colors.white, foregroundColor: Tema.primario),
                      onPressed: _alternar,
                      icon: Icon(_sigue! ? Icons.notifications_active_rounded : Icons.notifications_none_rounded),
                      label: Text(_sigue! ? 'Siguiendo' : 'Seguir convocatoria'),
                    ),
                  if (c['fuente_url'] != null)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white, side: const BorderSide(color: Colors.white70)),
                      onPressed: () => abrir(c['fuente_url']),
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: const Text('Fuente oficial'),
                    ),
                ]),
              ),
              Contenido(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (filas.isNotEmpty) ...[
                      const _Titulo('Cronograma vigente'),
                      TarjetaSuave(
                        padding: const EdgeInsets.fromLTRB(18, 18, 18, 6),
                        child: Column(children: [
                          for (var i = 0; i < filas.length; i++)
                            _PasoLinea(
                              fila: filas[i],
                              ultimo: i == filas.length - 1,
                              estado: siguiente == -1 || i < siguiente
                                  ? _Paso.hecho
                                  : (i == siguiente ? _Paso.actual : _Paso.pendiente),
                            ),
                        ]),
                      ),
                      if (docCrono['reemplaza_id'] != null || docCrono['numero'] != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Row(children: [
                            const Icon(Icons.info_outline_rounded, size: 16, color: Tema.suave),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Según ${docCrono['numero'] ?? docCrono['titulo']}'
                                '${docCrono['reemplaza_id'] != null ? ', que reprograma el cronograma anterior' : ''}.',
                                style: const TextStyle(color: Tema.suave, fontSize: 13),
                              ),
                            ),
                          ]),
                        ),
                      const SizedBox(height: 28),
                    ],
                    const _Titulo('Documentos oficiales'),
                    for (final d in docs)
                      Padding(padding: const EdgeInsets.only(bottom: 10), child: TarjetaDocumento(d)),
                    const SizedBox(height: 12),
                    _PreguntarBanner(titulo: c['titulo']),
                  ]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _EtiquetaBlanca extends StatelessWidget {
  const _EtiquetaBlanca(this.estado);
  final String estado;
  @override
  Widget build(BuildContext context) {
    final texto = switch (estado) { 'abierta' => 'Abierta', 'en_proceso' => 'En proceso', _ => 'Cerrada' };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: .2), borderRadius: BorderRadius.circular(20)),
      child: Text(texto, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
    );
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto);
  final String texto;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(texto, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
      );
}

enum _Paso { hecho, actual, pendiente }

class _PasoLinea extends StatelessWidget {
  const _PasoLinea({required this.fila, required this.ultimo, required this.estado});
  final Map<String, dynamic> fila;
  final bool ultimo;
  final _Paso estado;

  @override
  Widget build(BuildContext context) {
    final actual = estado == _Paso.actual;
    final hecho = estado == _Paso.hecho;
    final rango = fila['inicio'] == fila['termino'] || fila['termino'] == null
        ? fecha(fila['inicio'])
        : '${fecha(fila['inicio'])} – ${fecha(fila['termino'])}';
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 28,
          child: Column(children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: actual ? Tema.degradado : null,
                color: actual ? null : (hecho ? Tema.primario.withValues(alpha: .15) : Colors.white),
                border: actual ? null : Border.all(color: hecho ? Colors.transparent : Tema.borde, width: 2),
              ),
              child: hecho
                  ? const Icon(Icons.check_rounded, size: 14, color: Tema.primario)
                  : (actual ? const Icon(Icons.circle, size: 8, color: Colors.white) : null),
            ),
            if (!ultimo)
              Expanded(child: Container(width: 2, margin: const EdgeInsets.symmetric(vertical: 4), color: Tema.borde)),
          ]),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Container(
              padding: actual ? const EdgeInsets.all(12) : EdgeInsets.zero,
              decoration: actual
                  ? BoxDecoration(color: Tema.primario.withValues(alpha: .06), borderRadius: BorderRadius.circular(14))
                  : null,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (actual)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 4),
                    child: Text('PRÓXIMO PASO',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Tema.primario, letterSpacing: .8)),
                  ),
                Text(fila['actividad'],
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: hecho ? Tema.suave : Tema.texto,
                        decoration: hecho ? TextDecoration.lineThrough : null)),
                const SizedBox(height: 4),
                Row(children: [
                  Icon(Icons.calendar_today_rounded, size: 13, color: actual ? Tema.primario : Tema.suave),
                  const SizedBox(width: 4),
                  Text(rango,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: actual ? Tema.primario : Tema.suave)),
                  if (fila['responsable'] != null) ...[
                    const Text('  ·  ', style: TextStyle(color: Tema.suave)),
                    Flexible(
                      child: Text(fila['responsable'],
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, color: Tema.suave)),
                    ),
                  ],
                ]),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _PreguntarBanner extends StatelessWidget {
  const _PreguntarBanner({required this.titulo});
  final String titulo;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Tema.violeta.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(gradient: Tema.degradado, borderRadius: BorderRadius.circular(14)),
            child: const Icon(Icons.auto_awesome_rounded, color: Colors.white),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('¿Tienes dudas sobre esta convocatoria?', style: TextStyle(fontWeight: FontWeight.w700)),
              SizedBox(height: 2),
              Text('El asistente responde con los documentos oficiales.',
                  style: TextStyle(color: Tema.suave, fontSize: 13)),
            ]),
          ),
          TextButton(onPressed: () => context.go('/asistente'), child: const Text('Preguntar')),
        ]),
      );
}
