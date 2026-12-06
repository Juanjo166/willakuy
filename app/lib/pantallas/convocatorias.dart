import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../datos.dart';
import '../saludo.dart';
import '../tema.dart';
import '../widgets.dart';

class ConvocatoriasPantalla extends StatefulWidget {
  const ConvocatoriasPantalla({super.key});
  @override
  State<ConvocatoriasPantalla> createState() => _Estado();
}

class _Estado extends State<ConvocatoriasPantalla> {
  String? _estado;
  String _texto = '';
  late Future<List<Map<String, dynamic>>> _futuro = _cargar();
  final _fechas = Datos.proximasFechas();

  Future<List<Map<String, dynamic>>> _cargar() => Datos.convocatorias(estado: _estado, texto: _texto);
  void _recargar() => setState(() => _futuro = _cargar());

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () async => _recargar(),
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            // Cabecera con la foto del Arco
            Container(
              decoration: Tema.fotoOscura(radio: const BorderRadius.vertical(bottom: Radius.circular(32))),
              child: SafeArea(
                bottom: false,
                child: Contenido(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Saludo(
                          estilo: t.headlineMedium?.copyWith(
                              color: Colors.white, fontWeight: FontWeight.w300, letterSpacing: -.5)),
                      const SizedBox(height: 6),
                      Text('Convocatorias oficiales de educación en Ayacucho',
                          style: t.bodyLarge?.copyWith(color: Colors.white.withValues(alpha: .85))),
                      const SizedBox(height: 20),
                      TextField(
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search_rounded),
                          hintText: 'Buscar convocatoria o entidad',
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.all(Radius.circular(30)), borderSide: BorderSide.none),
                          enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.all(Radius.circular(30)), borderSide: BorderSide.none),
                        ),
                        onSubmitted: (v) {
                          _texto = v;
                          _recargar();
                        },
                      ),
                    ]),
                  ),
                ),
              ),
            ),
            Contenido(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _ProximasFechas(_fechas),
                  const SizedBox(height: 28),
                  Text('Convocatorias', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      for (final (valor, etiqueta) in [
                        (null, 'Todas'),
                        ('abierta', 'Abiertas'),
                        ('en_proceso', 'En proceso'),
                        ('cerrada', 'Cerradas'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(etiqueta),
                            selected: _estado == valor,
                            showCheckmark: false,
                            onSelected: (_) {
                              _estado = valor;
                              _recargar();
                            },
                          ),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 16),
                  FutureBuilder(
                    future: _futuro,
                    builder: (context, snap) {
                      if (snap.hasError) return Vacio('No se pudo cargar: ${snap.error}', icono: Icons.wifi_off);
                      if (!snap.hasData) return const Cargando();
                      final items = snap.data!;
                      if (items.isEmpty) return const Vacio('No hay convocatorias con ese filtro.');
                      return Column(children: [
                        for (final c in items)
                          Padding(padding: const EdgeInsets.only(bottom: 12), child: _Tarjeta(c)),
                      ]);
                    },
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProximasFechas extends StatelessWidget {
  const _ProximasFechas(this.futuro);
  final Future<List<Map<String, dynamic>>> futuro;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: futuro,
      builder: (context, snap) {
        final items = snap.data ?? [];
        if (items.isEmpty) return const SizedBox.shrink();
        final hoy = DateUtils.dateOnly(DateTime.now());
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Próximas fechas',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          SizedBox(
            height: 138,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, i) {
                final f = items[i];
                final d = DateTime.parse(f['inicio']);
                final faltan = d.difference(hoy).inDays;
                return InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => context.push('/inicio/convocatoria/${f['convocatoria_id']}'),
                  child: Container(
                    width: 230,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Tema.borde),
                      boxShadow: Tema.sombra,
                    ),
                    child: Row(children: [
                      Container(
                        width: 52,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: i == 0 ? null : Tema.primario.withValues(alpha: .08),
                          gradient: i == 0 ? Tema.degradado : null,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(children: [
                          Text('${d.day}',
                              style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: i == 0 ? Colors.white : Tema.primario)),
                          Text(DateFormat.MMM('es_PE').format(d).replaceAll('.', ''),
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: i == 0 ? Colors.white : Tema.primario)),
                        ]),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(f['actividad'],
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w700, height: 1.3)),
                            const SizedBox(height: 4),
                            Text(f['convocatorias']?['titulo'] ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, color: Tema.suave)),
                            const SizedBox(height: 6),
                            Text(
                              faltan <= 0 ? 'En curso' : (faltan == 1 ? 'Mañana' : 'En $faltan días'),
                              style: const TextStyle(
                                  fontSize: 12, color: Tema.acento, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ]),
                  ),
                );
              },
            ),
          ),
        ]);
      },
    );
  }
}

class _Tarjeta extends StatelessWidget {
  const _Tarjeta(this.c);
  final Map<String, dynamic> c;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Tema.borde),
          boxShadow: Tema.sombra),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => context.push('/inicio/convocatoria/${c['id']}'),
        child: Padding(
          padding: const EdgeInsets.all(18),
          // El estado va sobre el título: en el celular el título usa todo el ancho
          // y la entidad y la fecha se ven completas.
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                  color: Tema.primario.withValues(alpha: .08), borderRadius: BorderRadius.circular(15)),
              child: const Icon(Icons.work_rounded, color: Tema.primario),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                EstadoChip(c['estado']),
                const SizedBox(height: 8),
                Text(c['titulo'], style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, height: 1.3)),
                const SizedBox(height: 6),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(Icons.account_balance_rounded, size: 14, color: Tema.suave),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text('${c['entidad']} · ${fecha(c['actualizado_en'])}',
                        style: const TextStyle(color: Tema.suave, fontSize: 13)),
                  ),
                ]),
              ]),
            ),
            const SizedBox(width: 4),
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Icon(Icons.chevron_right_rounded, color: Tema.suave),
            ),
          ]),
        ),
      ),
    );
  }
}
