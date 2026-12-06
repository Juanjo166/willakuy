import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../avisos_datos.dart';
import '../tema.dart';
import '../widgets.dart';

class AvisosPantalla extends StatefulWidget {
  const AvisosPantalla({super.key});
  @override
  State<AvisosPantalla> createState() => _Estado();
}

class _Estado extends State<AvisosPantalla> {
  late Future<List<Map<String, dynamic>>> _futuro = Avisos.lista();

  @override
  void initState() {
    super.initState();
    // Si llega un aviso con la pantalla abierta, se agrega a la lista.
    Avisos.recibido.addListener(_recargar);
  }

  @override
  void dispose() {
    Avisos.recibido.removeListener(_recargar);
    super.dispose();
  }

  void _recargar() {
    if (mounted) setState(() => _futuro = Avisos.lista());
  }

  Future<void> _marcarTodos() async {
    await Avisos.marcarTodos();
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
                          style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Tema.tinta),
                          onPressed: _marcarTodos,
                          icon: const Icon(Icons.done_all_rounded, size: 18),
                          label: const Text('Marcar todo como leído'),
                        ),
                ),
                Contenido(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const _TarjetaIntereses(),
                      const SizedBox(height: 24),
                      Builder(builder: (context) {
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
                    ]),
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
    if (a['leido'] != true) await Avisos.marcarLeido(a['id']);
    final conv = a['convocatoria_id'] ?? a['documentos']?['convocatoria_id'];
    if (!mounted) return;
    _recargar();
    if (conv != null) context.push('/inicio/convocatoria/$conv');
  }
}

/// "¿De qué convocatorias nuevas te avisamos?"
class _TarjetaIntereses extends StatefulWidget {
  const _TarjetaIntereses();
  @override
  State<_TarjetaIntereses> createState() => _TarjetaInteresesEstado();
}

class _TarjetaInteresesEstado extends State<_TarjetaIntereses> {
  Intereses? _i;

  @override
  void initState() {
    super.initState();
    Avisos.intereses().then((i) => mounted ? setState(() => _i = i) : null).catchError((_) {});
  }

  String get _resumen {
    final i = _i;
    if (i == null) return 'Cargando…';
    if (i.entidades.isEmpty && i.tipos.isEmpty) return 'Todas las convocatorias nuevas';
    final partes = [
      i.entidades.isEmpty ? 'Todas las entidades' : i.entidades.join(', '),
      i.tipos.isEmpty ? 'todos los tipos' : i.tipos.map((t) => tiposConvocatoria[t] ?? t).join(', '),
    ];
    return partes.join(' · ');
  }

  Future<void> _editar() async {
    final nuevo = await showModalBottomSheet<Intereses>(
      useRootNavigator: true, // por encima de la barra inferior
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _HojaIntereses(inicial: _i ?? (entidades: const [], tipos: const [])),
    );
    if (nuevo == null) return;
    setState(() => _i = nuevo);
    try {
      await Avisos.guardarIntereses(nuevo);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          behavior: SnackBarBehavior.floating,
          shape: StadiumBorder(),
          content: Text('Listo. Te avisaremos de las convocatorias nuevas que elegiste.'),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => TarjetaSuave(
        onTap: _i == null ? null : _editar,
        child: Row(children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(color: Tema.acento.withValues(alpha: .14), borderRadius: BorderRadius.circular(14)),
            child: const Icon(Icons.tune_rounded, color: Tema.acento),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Convocatorias nuevas que te avisamos', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(_resumen, style: const TextStyle(fontSize: 13, color: Tema.suave, height: 1.35)),
            ]),
          ),
          const SizedBox(width: 8),
          TextButton(onPressed: _i == null ? null : _editar, child: const Text('Elegir')),
        ]),
      );
}

class _HojaIntereses extends StatefulWidget {
  const _HojaIntereses({required this.inicial});
  final Intereses inicial;
  @override
  State<_HojaIntereses> createState() => _HojaInteresesEstado();
}

class _HojaInteresesEstado extends State<_HojaIntereses> {
  late final _entidades = {...widget.inicial.entidades};
  late final _tipos = {...widget.inicial.tipos};

  Widget _grupo(String titulo, Iterable<(String, String)> opciones, Set<String> sel) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(titulo, style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(sel.isEmpty ? 'Ninguna marcada: recibes todas.' : '${sel.length} elegida${sel.length == 1 ? '' : 's'}',
            style: const TextStyle(fontSize: 12, color: Tema.suave)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (valor, texto) in opciones)
            FilterChip(
              label: Text(texto),
              selected: sel.contains(valor),
              onSelected: (s) => setState(() => s ? sel.add(valor) : sel.remove(valor)),
            ),
        ]),
      ]);

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('¿De qué convocatorias nuevas te avisamos?',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            const Text('Las convocatorias que sigues te avisan siempre de documentos, cambios y fechas próximas.',
                style: TextStyle(color: Tema.suave, height: 1.4)),
            const SizedBox(height: 22),
            _grupo('Entidad', entidadesConvocatoria.map((e) => (e, e)), _entidades),
            const SizedBox(height: 22),
            _grupo('Tipo de convocatoria', tiposConvocatoria.entries.map((e) => (e.key, e.value)), _tipos),
            const SizedBox(height: 28),
            Row(children: [
              TextButton(
                onPressed: () => setState(() {
                  _entidades.clear();
                  _tipos.clear();
                }),
                child: const Text('Recibir todas'),
              ),
              const Spacer(),
              FilledButton(
                onPressed: () => Navigator.pop<Intereses>(
                    context, (entidades: _entidades.toList(), tipos: _tipos.toList())),
                child: const Text('Guardar'),
              ),
            ]),
          ]),
        ),
      );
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

/// Ícono y color según el tipo de aviso.
(IconData, Color) _estilo(String? tipo) => switch (tipo) {
      'nueva' => (Icons.campaign_rounded, Tema.primario),
      'estado' => (Icons.sync_alt_rounded, Tema.violeta),
      'fecha' => (Icons.event_rounded, Tema.acento),
      _ => (Icons.description_rounded, Tema.celeste),
    };

class _TarjetaAviso extends StatelessWidget {
  const _TarjetaAviso(this.a, {required this.onTap});
  final Map<String, dynamic> a;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final leido = a['leido'] == true;
    final (icono, color) = _estilo(a['tipo']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TarjetaSuave(
        onTap: onTap,
        child: Row(children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: leido ? Tema.fondo : color.withValues(alpha: .14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icono, color: leido ? Tema.suave : color),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a['mensaje'] ?? '',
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
        padding: const EdgeInsets.symmetric(vertical: 24),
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
            const Text(
                'Te avisaremos de convocatorias nuevas.\nSigue una convocatoria para saber de sus documentos,\ncambios y fechas próximas.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Tema.suave, height: 1.5)),
            const SizedBox(height: 20),
            BotonDegradado(texto: 'Ver convocatorias', onTap: () => context.go('/inicio')),
          ]),
        ),
      );
}
