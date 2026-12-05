import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../datos.dart';
import '../tema.dart';
import '../widgets.dart';

class AvisosPantalla extends StatefulWidget {
  const AvisosPantalla({super.key});
  @override
  State<AvisosPantalla> createState() => _Estado();
}

class _Estado extends State<AvisosPantalla> {
  late Future<List<Map<String, dynamic>>> _futuro = Datos.avisos();

  void _recargar() => setState(() => _futuro = Datos.avisos());

  Future<void> _marcarTodos(List<Map<String, dynamic>> items) async {
    for (final a in items.where((a) => a['leido'] != true)) {
      await Datos.marcarLeido(a['id']);
    }
    _recargar();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () async => _recargar(),
        child: FutureBuilder(
          future: _futuro,
          builder: (context, snap) {
            final items = snap.data ?? [];
            final nuevos = items.where((a) => a['leido'] != true).toList();
            final leidos = items.where((a) => a['leido'] == true).toList();
            return ListView(
              padding: EdgeInsets.zero,
              children: [
                CabeceraGradiente(
                  titulo: 'Avisos',
                  subtitulo: !snap.hasData
                      ? 'Cargando…'
                      : (nuevos.isEmpty
                          ? 'Estás al día'
                          : 'Tienes ${nuevos.length} aviso${nuevos.length == 1 ? '' : 's'} sin leer'),
                  abajo: nuevos.isEmpty
                      ? null
                      : FilledButton.icon(
                          style: FilledButton.styleFrom(
                              backgroundColor: Colors.white, foregroundColor: Tema.primario),
                          onPressed: () => _marcarTodos(items),
                          icon: const Icon(Icons.done_all_rounded, size: 18),
                          label: const Text('Marcar todo como leído'),
                        ),
                ),
                Contenido(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                    child: Builder(builder: (context) {
                      if (snap.hasError) return Vacio('Error: ${snap.error}');
                      if (!snap.hasData) return const Cargando();
                      if (items.isEmpty) return const _SinAvisos();
                      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if (nuevos.isNotEmpty) ...[
                          const _Seccion('Nuevos'),
                          for (final a in nuevos) _TarjetaAviso(a, onTap: () => _abrir(a)),
                          const SizedBox(height: 16),
                        ],
                        if (leidos.isNotEmpty) ...[
                          const _Seccion('Anteriores'),
                          for (final a in leidos) _TarjetaAviso(a, onTap: () => _abrir(a)),
                        ],
                      ]);
                    }),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _abrir(Map<String, dynamic> a) async {
    await Datos.marcarLeido(a['id']);
    final conv = a['documentos']?['convocatoria_id'];
    if (!mounted) return;
    _recargar();
    if (conv != null) context.push('/inicio/convocatoria/$conv');
  }
}

class _Seccion extends StatelessWidget {
  const _Seccion(this.texto);
  final String texto;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(texto, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
      );
}

class _TarjetaAviso extends StatelessWidget {
  const _TarjetaAviso(this.a, {required this.onTap});
  final Map<String, dynamic> a;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final leido = a['leido'] == true;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TarjetaSuave(
        onTap: onTap,
        child: Row(children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              gradient: leido ? null : Tema.degradado,
              color: leido ? Tema.fondo : null,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(Icons.notifications_active_rounded, color: leido ? Tema.suave : Colors.white),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a['mensaje'],
                  style: TextStyle(
                      fontWeight: leido ? FontWeight.w500 : FontWeight.w700,
                      color: leido ? Tema.suave : Tema.texto,
                      height: 1.35)),
              const SizedBox(height: 4),
              Text(fecha(a['creado_en']), style: const TextStyle(fontSize: 12, color: Tema.suave)),
            ]),
          ),
          if (!leido)
            Container(
              width: 10,
              height: 10,
              margin: const EdgeInsets.only(left: 8),
              decoration: const BoxDecoration(color: Tema.acento, shape: BoxShape.circle),
            )
          else
            const Icon(Icons.chevron_right_rounded, color: Tema.suave),
        ]),
      ),
    );
  }
}

class _SinAvisos extends StatelessWidget {
  const _SinAvisos();
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Center(
          child: Column(children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(color: Tema.primario.withValues(alpha: .08), shape: BoxShape.circle),
              child: const Icon(Icons.notifications_none_rounded, size: 40, color: Tema.primario),
            ),
            const SizedBox(height: 18),
            const Text('Aún no tienes avisos', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            const SizedBox(height: 6),
            const Text('Sigue una convocatoria y te avisaremos\ncuando publiquen documentos nuevos.',
                textAlign: TextAlign.center, style: TextStyle(color: Tema.suave, height: 1.5)),
            const SizedBox(height: 20),
            BotonDegradado(texto: 'Ver convocatorias', onTap: () => context.go('/inicio')),
          ]),
        ),
      );
}
