import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../admin_datos.dart';
import '../tema.dart';
import '../widgets.dart';

/// Panel de administración: subir y procesar documentos, gestionar convocatorias.
class AdminPantalla extends StatefulWidget {
  const AdminPantalla({super.key});
  @override
  State<AdminPantalla> createState() => _Estado();
}

class _Estado extends State<AdminPantalla> {
  int _seccion = 0;
  late Future<List<Map<String, dynamic>>> _docs = AdminDatos.documentos();
  late Future<List<Map<String, dynamic>>> _convs = AdminDatos.convocatorias();
  final _procesando = <String>{};

  void _recargar() => setState(() {
    _docs = AdminDatos.documentos();
    _convs = AdminDatos.convocatorias();
  });

  void _aviso(String texto, {bool error = false}) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      shape: const StadiumBorder(),
      backgroundColor: error ? const Color(0xFFB4232A) : null,
      content: Text(texto),
    ),
  );

  Future<void> _procesar(String id) async {
    setState(() => _procesando.add(id));
    try {
      final r = await AdminDatos.procesar(id);
      _aviso(
        'Documento publicado (${r['origen'] == 'ocr' ? 'leído con OCR' : 'texto extraído'}, ${r['paginas']} pág.).',
      );
    } catch (e) {
      _aviso('No se pudo procesar: $e', error: true);
    } finally {
      if (mounted) setState(() => _procesando.remove(id));
      _recargar();
    }
  }

  Future<void> _subir() async {
    final convs = await _convs;
    if (!mounted) return;
    final id = await showDialog<String>(
      context: context,
      builder: (_) => _DialogoSubir(convocatorias: convs),
    );
    if (id == null) return;
    _recargar();
    _procesar(id);
  }

  Future<void> _editar(Map<String, dynamic> d) async {
    final convs = await _convs;
    if (!mounted) return;
    final ok = await showDialog<String>(
      context: context,
      builder: (_) => _DialogoSubir(convocatorias: convs, documento: d),
    );
    if (ok == null) return;
    final asignada = d['convocatoria_id'] == null && ok != 'sin_convocatoria';
    _aviso(
      asignada && d['estado_ingesta'] == 'listo'
          ? 'Cambios guardados. Se avisó a quienes siguen la convocatoria.'
          : 'Cambios guardados.',
    );
    _recargar();
  }

  Future<void> _nuevaConvocatoria() async {
    final ok = await showDialog<bool>(context: context, builder: (_) => const _DialogoConvocatoria());
    if (ok == true) {
      _aviso('Convocatoria creada.');
      _recargar();
    }
  }

  Future<void> _eliminar(Map<String, dynamic> d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Eliminar documento?'),
        content: Text('Se borrará "${d['titulo']}" y su archivo. Esta acción no se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE5484D)),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await AdminDatos.eliminar(d);
    _aviso('Documento eliminado.');
    _recargar();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          CabeceraGradiente(
            atras: true,
            titulo: 'Panel de administración',
            subtitulo: 'Sube documentos oficiales: la IA los lee, extrae el cronograma y avisa a los seguidores.',
            abajo: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Tema.primario),
                  onPressed: _subir,
                  icon: const Icon(Icons.upload_file_rounded),
                  label: const Text('Subir documento'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white70),
                  ),
                  onPressed: _nuevaConvocatoria,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Nueva convocatoria'),
                ),
              ],
            ),
          ),
          Contenido(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FutureBuilder(
                    future: Future.wait([_docs, _convs]),
                    builder: (context, snap) {
                      final docs = snap.data?[0] ?? [];
                      final convs = snap.data?[1] ?? [];
                      final pendientes = docs.where((d) => d['estado_ingesta'] != 'listo').length;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          _Cifra(
                            icono: Icons.description_rounded,
                            color: Tema.primario,
                            valor: '${docs.length}',
                            texto: 'Documentos',
                          ),
                          _Cifra(
                            icono: Icons.hourglass_top_rounded,
                            color: Tema.acento,
                            valor: '$pendientes',
                            texto: 'Por procesar',
                          ),
                          _Cifra(
                            icono: Icons.work_rounded,
                            color: Tema.violeta,
                            valor: '${convs.length}',
                            texto: 'Convocatorias',
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 24),
                  SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 0, label: Text('Documentos'), icon: Icon(Icons.description_outlined)),
                      ButtonSegment(value: 1, label: Text('Convocatorias'), icon: Icon(Icons.work_outline_rounded)),
                      ButtonSegment(value: 2, label: Text('Asistente'), icon: Icon(Icons.auto_awesome_outlined)),
                    ],
                    selected: {_seccion},
                    onSelectionChanged: (s) => setState(() => _seccion = s.first),
                  ),
                  const SizedBox(height: 16),
                  switch (_seccion) {
                    0 => _listaDocumentos(),
                    1 => _listaConvocatorias(),
                    _ => const _PanelAsistente(),
                  },
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _listaDocumentos() => FutureBuilder(
    future: _docs,
    builder: (context, snap) {
      if (snap.hasError) return Vacio('Error: ${snap.error}');
      if (!snap.hasData) return const Cargando();
      if (snap.data!.isEmpty) return const Vacio('Aún no hay documentos. Sube el primero.');
      return Column(
        children: [
          for (final d in snap.data!)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: TarjetaSuave(
                child: Row(
                  children: [
                    Builder(
                      builder: (_) {
                        final (icono, color, _) = estiloTipo(d['tipo']);
                        return Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: .12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(icono, color: color),
                        );
                      },
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(d['titulo'], style: const TextStyle(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _EstadoIngesta(_procesando.contains(d['id']) ? 'procesando' : d['estado_ingesta']),
                              if (d['origen_texto'] == 'ocr')
                                const Text(
                                  'OCR',
                                  style: TextStyle(fontSize: 11, color: Tema.violeta, fontWeight: FontWeight.w700),
                                ),
                              Text(
                                [?numeroAparte(d), fecha(d['fecha_publicacion'])].join(' · '),
                                style: const TextStyle(color: Tema.suave, fontSize: 12),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (_procesando.contains(d['id']))
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5)),
                      )
                    else
                      PopupMenuButton<String>(
                        tooltip: 'Acciones',
                        icon: const Icon(Icons.more_vert_rounded),
                        onSelected: (a) => switch (a) {
                          'editar' => _editar(d),
                          'procesar' => _procesar(d['id']),
                          _ => _eliminar(d),
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: 'editar',
                            child: ListTile(leading: Icon(Icons.edit_rounded), title: Text('Editar')),
                          ),
                          PopupMenuItem(
                            value: 'procesar',
                            child: ListTile(
                              leading: const Icon(Icons.auto_awesome_rounded),
                              title: Text(d['estado_ingesta'] == 'listo' ? 'Volver a procesar' : 'Procesar con IA'),
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'eliminar',
                            child: ListTile(
                              leading: Icon(Icons.delete_outline_rounded, color: Color(0xFFE5484D)),
                              title: Text('Eliminar'),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );

  Widget _listaConvocatorias() => FutureBuilder(
    future: _convs,
    builder: (context, snap) {
      if (snap.hasError) return Vacio('Error: ${snap.error}');
      if (!snap.hasData) return const Cargando();
      return Column(
        children: [
          for (final c in snap.data!)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: TarjetaSuave(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(c['titulo'], style: const TextStyle(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 4),
                          Text(c['entidad'], style: const TextStyle(color: Tema.suave, fontSize: 13)),
                        ],
                      ),
                    ),
                    DropdownButton<String>(
                      value: c['estado'],
                      underline: const SizedBox.shrink(),
                      borderRadius: BorderRadius.circular(14),
                      items: const [
                        DropdownMenuItem(value: 'abierta', child: Text('Abierta')),
                        DropdownMenuItem(value: 'en_proceso', child: Text('En proceso')),
                        DropdownMenuItem(value: 'cerrada', child: Text('Cerrada')),
                      ],
                      onChanged: (v) async {
                        if (v == null) return;
                        await AdminDatos.cambiarEstado(c['id'], v);
                        _recargar();
                      },
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _Cifra extends StatelessWidget {
  const _Cifra({required this.icono, required this.color, required this.valor, required this.texto});
  final IconData icono;
  final Color color;
  final String valor, texto;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 180,
    child: TarjetaSuave(
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(12)),
            child: Icon(icono, color: color),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(valor, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              Text(texto, style: const TextStyle(color: Tema.suave, fontSize: 12)),
            ],
          ),
        ],
      ),
    ),
  );
}

class _EstadoIngesta extends StatelessWidget {
  const _EstadoIngesta(this.estado);
  final String? estado;
  @override
  Widget build(BuildContext context) {
    final (texto, color) = switch (estado) {
      'listo' => ('Publicado', Tema.exito),
      'procesando' => ('Procesando…', Tema.primario),
      'error' => ('Error', const Color(0xFFE5484D)),
      _ => ('Pendiente', Tema.acento),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(8)),
      child: Text(
        texto,
        style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }
}

const _tiposDoc = [
  ('comunicado', 'Comunicado'),
  ('resolucion', 'Resolución'),
  ('cronograma', 'Cronograma'),
  ('resultados', 'Resultados'),
  ('fe_erratas', 'Fe de erratas'),
  ('directiva', 'Directiva'),
  ('oficio', 'Oficio'),
  ('normativa', 'Norma'),
  ('otro', 'Otro'),
];

const _vigencias = [
  ('vigente', 'Vigente'),
  ('modificado', 'Modificado'),
  ('sin_efecto', 'Sin efecto'),
  ('derogado', 'Derogado'),
];

class _DialogoSubir extends StatefulWidget {
  const _DialogoSubir({required this.convocatorias, this.documento});
  final List<Map<String, dynamic>> convocatorias;

  /// Si viene un documento, el diálogo edita sus datos en vez de subir uno nuevo.
  final Map<String, dynamic>? documento;
  @override
  State<_DialogoSubir> createState() => _DialogoSubirEstado();
}

class _DialogoSubirEstado extends State<_DialogoSubir> {
  final _form = GlobalKey<FormState>();
  final _titulo = TextEditingController();
  final _numero = TextEditingController();
  final _fuente = TextEditingController();
  String _tipo = 'comunicado';
  String _vigencia = 'vigente';
  final _nota = TextEditingController();
  String? _conv;
  DateTime _fecha = DateTime.now();
  String? _archivo;
  Uint8List? _bytes;
  bool _guardando = false;
  String? _error;

  bool get _editando => widget.documento != null;

  @override
  void initState() {
    super.initState();
    final d = widget.documento;
    if (d == null) return;
    _titulo.text = d['titulo'] ?? '';
    _numero.text = d['numero'] ?? '';
    _fuente.text = d['fuente_url'] ?? '';
    if (_tiposDoc.any((t) => t.$1 == d['tipo'])) _tipo = d['tipo'];
    if (_vigencias.any((t) => t.$1 == d['vigencia'])) _vigencia = d['vigencia'];
    _nota.text = d['vigencia_nota'] ?? '';
    if (widget.convocatorias.any((c) => c['id'] == d['convocatoria_id'])) _conv = d['convocatoria_id'];
    _fecha = DateTime.tryParse('${d['fecha_publicacion']}')?.toLocal() ?? _fecha;
  }

  Future<void> _elegir() async {
    final f = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
    );
    if (f == null) return;
    final bytes = await f.readAsBytes();
    setState(() {
      _archivo = f.name;
      _bytes = bytes;
      if (_titulo.text.isEmpty) {
        _titulo.text = f.name.replaceAll(RegExp(r'\.[^.]+$'), '').replaceAll(RegExp(r'[_-]+'), ' ');
      }
    });
  }

  Future<void> _guardar() async {
    if (!_form.currentState!.validate()) return;
    if (_editando) return _guardarCambios();
    if (_bytes == null) {
      setState(() => _error = 'Elige un archivo PDF o una imagen.');
      return;
    }
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      final id = await AdminDatos.subirDocumento(
        bytes: _bytes!,
        nombreArchivo: _archivo!,
        titulo: _titulo.text.trim(),
        tipo: _tipo,
        convocatoriaId: _conv,
        numero: _numero.text.trim(),
        entidad: widget.convocatorias.firstWhere((c) => c['id'] == _conv, orElse: () => {})['entidad'],
        fecha: _fecha,
        fuenteUrl: _fuente.text.trim(),
      );
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      setState(() {
        _guardando = false;
        _error = 'No se pudo subir: $e';
      });
    }
  }

  Future<void> _guardarCambios() async {
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await AdminDatos.actualizar(
        widget.documento!['id'],
        titulo: _titulo.text.trim(),
        tipo: _tipo,
        convocatoriaId: _conv,
        numero: _numero.text.trim(),
        entidad: widget.convocatorias.firstWhere((c) => c['id'] == _conv, orElse: () => {})['entidad'],
        fecha: _fecha,
        fuenteUrl: _fuente.text.trim(),
        vigencia: _vigencia != (widget.documento!['vigencia'] ?? 'vigente') ||
                _nota.text.trim() != (widget.documento!['vigencia_nota'] ?? '')
            ? (_vigencia, _nota.text.trim())
            : null,
      );
      if (mounted) Navigator.pop(context, _conv ?? 'sin_convocatoria');
    } catch (e) {
      setState(() {
        _guardando = false;
        _error = 'No se pudo guardar: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      title: Text(
        _editando ? 'Editar documento' : 'Subir documento',
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      content: SizedBox(
        width: 480,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_editando)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: Tema.fondo, borderRadius: BorderRadius.circular(16)),
                    child: const Row(
                      children: [
                        Icon(Icons.info_outline_rounded, color: Tema.primario, size: 20),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Corrige los datos del documento. El archivo y el texto leído no cambian; '
                            'para releerlo usa "Volver a procesar".',
                            style: TextStyle(fontSize: 12, color: Tema.suave, height: 1.4),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  InkWell(
                    onTap: _guardando ? null : _elegir,
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: Tema.primario.withValues(alpha: .05),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Tema.primario.withValues(alpha: .3), width: 1.5),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            _archivo == null ? Icons.cloud_upload_rounded : Icons.check_circle_rounded,
                            color: Tema.primario,
                            size: 36,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _archivo ?? 'Elegir PDF o imagen',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Si es escaneado, la IA lo leerá con OCR.',
                            style: TextStyle(color: Tema.suave, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _titulo,
                  decoration: const InputDecoration(labelText: 'Título'),
                  validator: (v) => (v ?? '').trim().length < 4 ? 'Escribe un título' : null,
                ),
                const SizedBox(height: 18),
                DropdownButtonFormField<String?>(
                  initialValue: _conv,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Convocatoria'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('Sin convocatoria')),
                    for (final c in widget.convocatorias)
                      DropdownMenuItem(
                        value: c['id'] as String,
                        child: Text(c['titulo'], overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() => _conv = v),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _tipo,
                        decoration: const InputDecoration(labelText: 'Tipo'),
                        items: [for (final (v, t) in _tiposDoc) DropdownMenuItem(value: v, child: Text(t))],
                        onChanged: (v) => setState(() => _tipo = v!),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _numero,
                        decoration: const InputDecoration(labelText: 'Número (opcional)'),
                      ),
                    ),
                  ],
                ),
                if (_editando) ...[
                  const SizedBox(height: 18),
                  Row(children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _vigencia,
                        decoration: const InputDecoration(labelText: 'Vigencia'),
                        items: [for (final (v, t) in _vigencias) DropdownMenuItem(value: v, child: Text(t))],
                        onChanged: (v) => setState(() => _vigencia = v!),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _nota,
                        enabled: _vigencia != 'vigente',
                        decoration: const InputDecoration(labelText: 'Por qué documento (opcional)'),
                      ),
                    ),
                  ]),
                ],
                const SizedBox(height: 18),
                InkWell(
                  borderRadius: BorderRadius.circular(30),
                  onTap: () async {
                    final f = await showDatePicker(
                      context: context,
                      initialDate: _fecha,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2030),
                    );
                    if (f != null) setState(() => _fecha = f);
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Fecha de publicación',
                      suffixIcon: Icon(Icons.event_rounded),
                    ),
                    child: Text(fecha(_fecha.toIso8601String())),
                  ),
                ),
                const SizedBox(height: 18),
                TextFormField(
                  controller: _fuente,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(labelText: 'Enlace a la fuente oficial (opcional)'),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 18),
                  Text(_error!, style: const TextStyle(color: Color(0xFFB4232A))),
                ],
              ],
            ),
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
      actions: [
        TextButton(onPressed: _guardando ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
        _guardando
            ? const Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator())
            : BotonDegradado(
                texto: _editando ? 'Guardar cambios' : 'Subir y procesar',
                icono: _editando ? Icons.check_rounded : Icons.auto_awesome_rounded,
                onTap: _guardar,
              ),
      ],
    );
  }
}

class _DialogoConvocatoria extends StatefulWidget {
  const _DialogoConvocatoria();
  @override
  State<_DialogoConvocatoria> createState() => _DialogoConvocatoriaEstado();
}

class _DialogoConvocatoriaEstado extends State<_DialogoConvocatoria> {
  final _form = GlobalKey<FormState>();
  final _titulo = TextEditingController();
  final _fuente = TextEditingController();
  String _entidad = 'DREA';
  String _tipo = 'contrata_docente';
  bool _guardando = false;

  static const _entidades = [
    'DREA',
    'UGEL Huamanga',
    'UGEL Huanta',
    'UGEL La Mar',
    'UGEL Cangallo',
    'UGEL Lucanas',
    'UGEL Parinacochas',
    'UGEL Víctor Fajardo',
    'UGEL Sucre',
    'UGEL Vilcas Huamán',
    'UGEL Huanca Sancos',
    'UGEL Páucar del Sara Sara',
  ];

  Future<void> _guardar() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _guardando = true);
    try {
      await AdminDatos.crearConvocatoria(
        titulo: _titulo.text.trim(),
        entidad: _entidad,
        tipo: _tipo,
        fuenteUrl: _fuente.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _guardando = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo crear: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    title: const Text('Nueva convocatoria', style: TextStyle(fontWeight: FontWeight.w800)),
    content: SizedBox(
      width: 440,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _titulo,
              decoration: const InputDecoration(labelText: 'Título'),
              validator: (v) => (v ?? '').trim().length < 5 ? 'Escribe un título' : null,
            ),
            const SizedBox(height: 18),
            DropdownButtonFormField<String>(
              initialValue: _entidad,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Entidad'),
              items: [for (final e in _entidades) DropdownMenuItem(value: e, child: Text(e))],
              onChanged: (v) => setState(() => _entidad = v!),
            ),
            const SizedBox(height: 18),
            DropdownButtonFormField<String>(
              initialValue: _tipo,
              decoration: const InputDecoration(labelText: 'Tipo de proceso'),
              items: const [
                DropdownMenuItem(value: 'contrata_docente', child: Text('Contrato docente')),
                DropdownMenuItem(value: 'cas', child: Text('CAS')),
                DropdownMenuItem(value: 'dl276', child: Text('D.L. 276')),
                DropdownMenuItem(value: 'otro', child: Text('Otro')),
              ],
              onChanged: (v) => setState(() => _tipo = v!),
            ),
            const SizedBox(height: 18),
            TextFormField(
              controller: _fuente,
              decoration: const InputDecoration(labelText: 'Enlace oficial (opcional)'),
            ),
          ],
        ),
      ),
    ),
    actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
    actions: [
      TextButton(onPressed: _guardando ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
      _guardando
          ? const Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator())
          : BotonDegradado(texto: 'Crear', onTap: _guardar),
    ],
  );
}

/// Uso del asistente (registro de consultas, R-14) y modo "solo búsqueda documental".
class _PanelAsistente extends StatefulWidget {
  const _PanelAsistente();
  @override
  State<_PanelAsistente> createState() => _PanelAsistenteEstado();
}

class _PanelAsistenteEstado extends State<_PanelAsistente> {
  late final Future<Map<String, dynamic>> _resumen = AdminDatos.resumenConsultas();
  late Future<List<Map<String, dynamic>>> _lista = AdminDatos.consultas(pendientes: true);
  late Future<bool> _modo = AdminDatos.modoBusqueda();
  bool _soloPendientes = true;

  Future<void> _cambiarModo(bool activo) async {
    try {
      await AdminDatos.cambiarModoBusqueda(activo);
      setState(() => _modo = Future.value(activo));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo cambiar: $e')));
    }
  }

  static const _migracion = 'Falta ejecutar supabase/migraciones/007_consultas_y_modo.sql en el SQL Editor.';

  @override
  Widget build(BuildContext context) {
    String seg(dynamic ms) => ms == null ? '-' : '${(ms / 1000).toStringAsFixed(1)} s';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      FutureBuilder(
        future: _modo,
        builder: (context, snap) => TarjetaSuave(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: snap.data ?? false,
            onChanged: snap.hasError || !snap.hasData ? null : _cambiarModo,
            title: const Text('Modo solo búsqueda documental', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(snap.hasError
                ? _migracion
                : 'El asistente no genera respuestas con IA: solo lista los documentos que coinciden. '
                    'Úsalo si la evaluación no alcanza los umbrales o no hay presupuesto para la IA.'),
          ),
        ),
      ),
      const SizedBox(height: 16),
      FutureBuilder(
        future: _resumen,
        builder: (context, snap) {
          if (snap.hasError) return const Vacio(_migracion, icono: Icons.info_outline_rounded);
          final r = snap.data;
          if (r == null) return const Cargando();
          return Wrap(spacing: 12, runSpacing: 12, children: [
            _Cifra(icono: Icons.forum_rounded, color: Tema.primario, valor: '${r['total'] ?? 0}', texto: 'Consultas (30 días)'),
            _Cifra(icono: Icons.people_alt_rounded, color: Tema.violeta, valor: '${r['usuarios'] ?? 0}', texto: 'Usuarios distintos'),
            _Cifra(icono: Icons.search_off_rounded, color: Tema.acento, valor: '${r['sin_evidencia'] ?? 0}', texto: 'Sin respuesta'),
            _Cifra(
                icono: Icons.star_rounded,
                color: Tema.exito,
                valor: r['valoracion_promedio'] == null ? '—' : '${r['valoracion_promedio']} / 5',
                texto: 'Utilidad (${r['valoraciones'] ?? 0} votos, meta 4)'),
            _Cifra(icono: Icons.timer_rounded, color: Tema.celeste, valor: seg(r['ms_p95']), texto: 'Tiempo p95 (meta 6 s)'),
          ]);
        },
      ),
      const SizedBox(height: 20),
      Row(children: [
        Expanded(
          child: Text(_soloPendientes ? 'Para mejorar: sin respuesta o con 👎' : 'Últimas consultas',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        ),
        TextButton(
          onPressed: () => setState(() {
            _soloPendientes = !_soloPendientes;
            _lista = AdminDatos.consultas(pendientes: _soloPendientes);
          }),
          child: Text(_soloPendientes ? 'Ver todas' : 'Ver para mejorar'),
        ),
      ]),
      const SizedBox(height: 8),
      FutureBuilder(
        future: _lista,
        builder: (context, snap) {
          if (snap.hasError) return const SizedBox.shrink();
          final l = snap.data;
          if (l == null) return const Cargando();
          if (l.isEmpty) return const Vacio('No hay consultas que revisar.');
          return Column(children: [
            for (final c in l)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TarjetaSuave(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(children: [
                    Icon(
                      (c['valoracion'] ?? 5) <= 2
                          ? Icons.star_half_rounded
                          : c['estado'] == 'sin_evidencia'
                              ? Icons.search_off_rounded
                              : c['estado'] == 'error'
                                  ? Icons.error_outline_rounded
                                  : Icons.chat_bubble_outline_rounded,
                      size: 18,
                      color: (c['valoracion'] ?? 5) <= 2 || c['estado'] == 'error' ? Tema.primario : Tema.acento,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${c['pregunta']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text('${fecha(c['creado_en'])} · ${c['estado']} · ${seg(c['ms'])}'
                            '${c['valoracion'] != null ? ' · ${c['valoracion']}★' : ''}',
                            style: const TextStyle(color: Tema.suave, fontSize: 12)),
                      ]),
                    ),
                  ]),
                ),
              ),
          ]);
        },
      ),
    ]);
  }
}
