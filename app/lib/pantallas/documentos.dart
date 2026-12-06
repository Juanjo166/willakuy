import 'package:flutter/material.dart';

import '../datos.dart';
import '../tema.dart';
import '../widgets.dart';

class DocumentosPantalla extends StatefulWidget {
  const DocumentosPantalla({this.q, super.key});

  /// Búsqueda inicial, p. ej. desde el asistente: /documentos?q=cese
  final String? q;
  @override
  State<DocumentosPantalla> createState() => _Estado();
}

class _Estado extends State<DocumentosPantalla> {
  String _q = '';
  String? _tipo;
  late Future<List<Map<String, dynamic>>> _futuro = Datos.documentosRecientes();

  static const _tipos = [
    (null, 'Todos'),
    ('comunicado', 'Comunicados'),
    ('resolucion', 'Resoluciones'),
    ('directiva', 'Directivas'),
    ('oficio', 'Oficios'),
    ('cronograma', 'Cronogramas'),
    ('resultados', 'Resultados'),
    ('fe_erratas', 'Fe de erratas'),
    ('normativa', 'Normas'),
  ];

  final _campo = TextEditingController();

  void _buscar(String q) => setState(() {
        _q = q.trim();
        _futuro = _q.isEmpty ? Datos.documentosRecientes(tipo: _tipo) : Datos.buscar(_q);
      });

  void _desdeRuta() {
    final q = widget.q?.trim() ?? '';
    if (q.isEmpty) return;
    _campo.text = q;
    _buscar(q);
  }

  @override
  void initState() {
    super.initState();
    _desdeRuta();
  }

  @override
  void didUpdateWidget(DocumentosPantalla antes) {
    super.didUpdateWidget(antes);
    if (widget.q != antes.q) _desdeRuta();
  }

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          CabeceraGradiente(
            titulo: 'Documentos oficiales',
            subtitulo: 'Resoluciones, comunicados y cronogramas con su fuente',
            abajo: BuscadorBlanco(hint: 'Buscar por texto o número', controller: _campo, onSubmitted: _buscar),
          ),
          Contenido(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (final (valor, etiqueta) in _tipos)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(etiqueta),
                          selected: _tipo == valor,
                          showCheckmark: false,
                          onSelected: (_) => setState(() {
                            _tipo = valor;
                            if (_q.isEmpty) _futuro = Datos.documentosRecientes(tipo: valor);
                          }),
                        ),
                      ),
                  ]),
                ),
                const SizedBox(height: 16),
                FutureBuilder(
                  future: _futuro,
                  builder: (context, snap) {
                    if (snap.hasError) return Vacio('Error: ${snap.error}');
                    if (!snap.hasData) return const Cargando();
                    final items = snap.data!.where((d) => _tipo == null || d['tipo'] == _tipo).toList();
                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          _q.isEmpty
                              ? 'Publicados recientemente'
                              : '${items.length} resultado${items.length == 1 ? '' : 's'} para "$_q"',
                          style: const TextStyle(color: Tema.suave, fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (items.isEmpty)
                        const Vacio('No encontramos documentos.\nPrueba con otras palabras o con el número.',
                            icono: Icons.search_off_rounded),
                      for (final d in items)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: TarjetaDocumento(
                            d,
                            extracto: _q.isEmpty ? null : _Extracto(texto: d['texto'] ?? '', q: _q, pagina: d['pagina']),
                          ),
                        ),
                    ]);
                  },
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

/// Fragmento encontrado, con las palabras buscadas resaltadas.
class _Extracto extends StatelessWidget {
  const _Extracto({required this.texto, required this.q, this.pagina});
  final String texto, q;
  final dynamic pagina;

  @override
  Widget build(BuildContext context) {
    final palabras = q.toLowerCase().split(RegExp(r'\s+')).where((p) => p.length > 2).toList();
    final spans = <TextSpan>[];
    final patron = palabras.isEmpty ? null : RegExp(palabras.map(RegExp.escape).join('|'), caseSensitive: false);
    var i = 0;
    if (patron != null) {
      for (final m in patron.allMatches(texto)) {
        spans.add(TextSpan(text: texto.substring(i, m.start)));
        spans.add(TextSpan(
          text: m.group(0),
          style: TextStyle(
              backgroundColor: Tema.acento.withValues(alpha: .25), fontWeight: FontWeight.w700, color: Tema.texto),
        ));
        i = m.end;
      }
    }
    spans.add(TextSpan(text: texto.substring(i)));
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Tema.fondo, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (pagina != null)
          Text('Página $pagina',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Tema.primario)),
        const SizedBox(height: 4),
        Text.rich(TextSpan(children: spans),
            maxLines: 3, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, color: Tema.suave, height: 1.5)),
      ]),
    );
  }
}
