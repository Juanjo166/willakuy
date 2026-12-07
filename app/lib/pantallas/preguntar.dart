import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../datos.dart';
import '../tema.dart';
import '../widgets.dart';

class _Mensaje {
  _Mensaje.usuario(this.texto) : respuesta = null, error = null;
  _Mensaje.ia(this.respuesta) : texto = null, error = null;
  _Mensaje.error(this.error) : texto = null, respuesta = null;
  final String? texto;
  final Map<String, dynamic>? respuesta;
  final String? error;

  Map<String, dynamic> aJson() =>
      texto != null ? {'texto': texto} : respuesta != null ? {'respuesta': respuesta} : {'error': error};
  static _Mensaje deJson(Map<String, dynamic> j) => j['texto'] != null
      ? _Mensaje.usuario('${j['texto']}')
      : j['respuesta'] is Map
          ? _Mensaje.ia(Map<String, dynamic>.from(j['respuesta'] as Map))
          : _Mensaje.error('${j['error'] ?? ''}');
}

class _Chat {
  _Chat(this.titulo, {this.id});
  String titulo;
  String? id; // en Supabase (solo cuentas registradas)
  final mensajes = <_Mensaje>[];
}

/// Conversaciones de esta sesión. Con cuenta registrada también se guardan en Supabase.
final _chats = <_Chat>[];
String? _chatsDe; // usuario cuyas conversaciones guardadas están cargadas

class PreguntarPantalla extends StatefulWidget {
  const PreguntarPantalla({super.key});
  @override
  State<PreguntarPantalla> createState() => _Estado();
}

class _Estado extends State<PreguntarPantalla> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  _Chat? _actual = _chats.isEmpty ? null : _chats.first;
  bool _cargando = false;

  static const _sugerencias = [
    (Icons.event_rounded, '¿Cuándo es la entrevista del proceso D.L. 276?'),
    (Icons.school_rounded, '¿Qué plazas hay para contrato docente?'),
    (Icons.fact_check_rounded, '¿Cuándo se publican los resultados del CAS?'),
  ];

  @override
  void initState() {
    super.initState();
    _cargarGuardadas();
  }

  /// Trae las conversaciones guardadas de la cuenta (una vez por usuario; si cambia de cuenta, se reemplazan).
  Future<void> _cargarGuardadas() async {
    final uid = Datos.usuarioConCuenta;
    if (uid == _chatsDe) return;
    if (_chatsDe != null) _chats.clear(); // cerró sesión o entró otra cuenta: no mostrar las de la anterior
    _chatsDe = uid;
    if (mounted) setState(() => _actual = null);
    if (uid == null) return;
    try {
      final filas = await Datos.conversaciones();
      if (uid != _chatsDe) return;
      final guardadas = [
        for (final f in filas)
          _Chat('${f['titulo']}', id: '${f['id']}')
            ..mensajes.addAll([
              for (final m in (f['mensajes'] as List? ?? const []))
                if (m is Map) _Mensaje.deJson(Map<String, dynamic>.from(m))
            ]),
      ];
      final ids = guardadas.map((c) => c.id).toSet();
      _chats.removeWhere((c) => c.id != null && ids.contains(c.id));
      _chats.addAll(guardadas);
      if (mounted) setState(() {});
    } catch (_) {/* sin conexión o sin la migración 010: quedan solo las de esta sesión */}
  }

  Future<void> _guardar(_Chat c) async {
    try {
      c.id = await Datos.guardarConversacion(c.id, c.titulo, [for (final m in c.mensajes) m.aJson()]);
    } catch (_) {/* si no se pudo guardar, la conversación sigue en pantalla */}
  }

  Future<void> _borrar(_Chat c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Borrar esta conversación?'),
        content: Text('«${c.titulo}» se borrará para siempre.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Borrar')),
        ],
      ),
    );
    if (ok != true) return;
    if (c.id != null) {
      try {
        await Datos.borrarConversacion(c.id!);
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('No se pudo borrar. Intenta otra vez.')));
        }
        return;
      }
    }
    setState(() {
      _chats.remove(c);
      if (_actual == c) _actual = null;
    });
  }

  /// En el celular no hay columna lateral: las conversaciones se abren en una hoja.
  void _verConversaciones() => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: _chats.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Aún no hay conversaciones.', style: TextStyle(color: Tema.suave)),
                )
              : ListView(shrinkWrap: true, children: [
                  for (final c in _chats)
                    ListTile(
                      leading: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                      title: Text(c.titulo, maxLines: 1, overflow: TextOverflow.ellipsis),
                      selected: c == _actual,
                      onTap: () {
                        Navigator.pop(ctx);
                        setState(() => _actual = c);
                      },
                      trailing: IconButton(
                        tooltip: 'Borrar',
                        icon: const Icon(Icons.delete_outline_rounded, size: 20),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _borrar(c);
                        },
                      ),
                    ),
                ]),
        ),
      );

  void _nuevo() => setState(() => _actual = null);

  Future<void> _enviar([String? texto]) async {
    final p = (texto ?? _ctrl.text).trim();
    if (p.isEmpty || _cargando) return;
    _ctrl.clear();
    // Últimos mensajes, para que entienda preguntas de seguimiento ("¿y la entrevista?")
    final historial = [
      for (final m in _actual?.mensajes ?? <_Mensaje>[])
        if (m.texto != null)
          {'rol': 'usuario', 'texto': m.texto!}
        else if (m.respuesta != null)
          {'rol': 'asistente', 'texto': '${m.respuesta!['respuesta'] ?? ''}'},
    ].reversed.take(6).toList().reversed.toList();
    setState(() {
      if (_actual == null) {
        _actual = _Chat(p);
        _chats.insert(0, _actual!);
      }
      _actual!.mensajes.add(_Mensaje.usuario(p));
      _cargando = true;
    });
    _bajar();
    final chat = _actual!;
    try {
      chat.mensajes.add(_Mensaje.ia(await Datos.preguntar(p, historial: historial)));
    } catch (e) {
      chat.mensajes.add(_Mensaje.error('No pude responder ahora. Intenta otra vez.'));
    }
    if (mounted) setState(() => _cargando = false);
    _guardar(chat);
    _bajar();
  }

  void _bajar() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(_scroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
        }
      });

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width >= 1000;
    final chat = Column(children: [
      Expanded(
        child: _actual == null
            ? _Bienvenida(sugerencias: _sugerencias, onTap: _enviar)
            : ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                children: [
                  for (final (i, m) in _actual!.mensajes.indexed)
                    _Burbuja(m,
                        // Sugerencias solo bajo la última respuesta
                        onSugerencia: i == _actual!.mensajes.length - 1 && !_cargando ? _enviar : null),
                  if (_cargando) const _Escribiendo(),
                ],
              ),
      ),
      _Entrada(ctrl: _ctrl, cargando: _cargando, onEnviar: _enviar),
    ]);

    return Scaffold(
      appBar: ancho
          ? null
          : AppBar(
              title: const Text('Asistente'),
              actions: [
                IconButton(
                    onPressed: _verConversaciones, tooltip: 'Tus conversaciones', icon: const Icon(Icons.history_rounded)),
                IconButton(onPressed: _nuevo, tooltip: 'Nuevo chat', icon: const Icon(Icons.add_comment_rounded)),
              ],
            ),
      body: ancho
          ? Row(children: [
              _Historial(
                  actual: _actual, onNuevo: _nuevo, onElegir: (c) => setState(() => _actual = c), onBorrar: _borrar),
              Expanded(
                child: Center(
                  child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 860), child: chat),
                ),
              ),
            ])
          : chat,
    );
  }
}

class _Historial extends StatelessWidget {
  const _Historial({required this.actual, required this.onNuevo, required this.onElegir, required this.onBorrar});
  final _Chat? actual;
  final VoidCallback onNuevo;
  final ValueChanged<_Chat> onElegir;
  final ValueChanged<_Chat> onBorrar;

  @override
  Widget build(BuildContext context) => Container(
        width: 280,
        color: Colors.white,
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Logo(tam: 32),
          const SizedBox(height: 24),
          BotonDegradado(texto: 'Nuevo chat', icono: Icons.add_rounded, onTap: onNuevo),
          const SizedBox(height: 28),
          const Text('Tus conversaciones',
              style: TextStyle(color: Tema.suave, fontWeight: FontWeight.w700, fontSize: 12)),
          const SizedBox(height: 8),
          if (_chats.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('Aún no hay conversaciones.', style: TextStyle(color: Tema.suave)),
            ),
          // La lista se desplaza si hay muchas conversaciones
          Expanded(child: ListView(children: [
          for (final c in _chats)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: ListTile(
                dense: true,
                selected: c == actual,
                selectedTileColor: Tema.primario.withValues(alpha: .08),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                title: Text(c.titulo, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => onElegir(c),
                trailing: c == actual
                    ? IconButton(
                        tooltip: 'Borrar',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        onPressed: () => onBorrar(c),
                      )
                    : null,
              ),
            ),
          ])),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Tema.fondo, borderRadius: BorderRadius.circular(16)),
            child: const Row(children: [
              Icon(Icons.verified_rounded, color: Tema.primario, size: 20),
              SizedBox(width: 10),
              Expanded(
                child: Text('Te guío con documentos oficiales y te muestro la fuente.',
                    style: TextStyle(fontSize: 12, color: Tema.suave)),
              ),
            ]),
          ),
        ]),
      );
}

class _Bienvenida extends StatelessWidget {
  const _Bienvenida({required this.sugerencias, required this.onTap});
  final List<(IconData, String)> sugerencias;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                  gradient: Tema.degradado, borderRadius: BorderRadius.circular(24), boxShadow: Tema.sombra),
              child: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 36),
            ),
            const SizedBox(height: 20),
            Text('¿En qué te ayudo hoy?',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            const Text('Pregúntame sobre convocatorias y documentos oficiales.\nSiempre te muestro la fuente.',
                textAlign: TextAlign.center, style: TextStyle(color: Tema.suave, height: 1.5)),
            const SizedBox(height: 28),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                for (final (icono, s) in sugerencias)
                  SizedBox(
                    width: 240,
                    child: Card(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => onTap(s),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Icon(icono, color: Tema.primario),
                            const SizedBox(height: 10),
                            Text(s, style: const TextStyle(fontWeight: FontWeight.w600, height: 1.4)),
                          ]),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ]),
        ),
      );
}

class _Burbuja extends StatelessWidget {
  const _Burbuja(this.m, {this.onSugerencia});
  final _Mensaje m;
  final ValueChanged<String>? onSugerencia;

  @override
  Widget build(BuildContext context) {
    if (m.texto != null) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: EdgeInsets.only(bottom: 16, left: MediaQuery.sizeOf(context).width < 500 ? 36 : 60),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: const BoxDecoration(
            gradient: Tema.degradado,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(22), topRight: Radius.circular(22),
              bottomLeft: Radius.circular(22), bottomRight: Radius.circular(6),
            ),
          ),
          child: SelectableText(m.texto!, style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.4)),
        ),
      );
    }
    final r = m.respuesta;
    final sinEvidencia = r?['estado'] == 'sin_evidencia';
    final sugerencias = List<String>.from(r?['sugerencias'] ?? const []);
    final fuentes = List<Map<String, dynamic>>.from(r?['fuentes'] ?? []);
    return Padding(
      // En el celular la respuesta usa todo el ancho
      padding: EdgeInsets.only(bottom: 20, right: MediaQuery.sizeOf(context).width < 500 ? 0 : 40),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Logo(tam: 34, conTexto: false),
        const SizedBox(width: 12),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: Tema.borde),
              boxShadow: Tema.sombra,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(6), topRight: Radius.circular(22),
                bottomLeft: Radius.circular(22), bottomRight: Radius.circular(22),
              ),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (m.error != null)
                Text(m.error!, style: const TextStyle(color: Colors.redAccent))
              else ...[
                if (sinEvidencia)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(Icons.search_off_rounded, color: Tema.acento, size: 18),
                      SizedBox(width: 6),
                      Flexible(
                        child: Text('Aún no hay un documento con ese dato',
                            style: TextStyle(color: Tema.acento, fontWeight: FontWeight.w700)),
                      ),
                    ]),
                  ),
                SelectableText(r?['respuesta'] ?? '', style: const TextStyle(fontSize: 15, height: 1.55)),
                if (sinEvidencia && (r?['busqueda'] ?? '').toString().trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        side: const BorderSide(color: Tema.borde)),
                    icon: const Icon(Icons.manage_search_rounded, size: 18),
                    label: const Text('Buscar en Documentos'),
                    onPressed: () => context.go(Uri(
                        path: '/documentos',
                        queryParameters: {'q': r!['busqueda'].toString().trim()}).toString()),
                  ),
                ],
              ],
              if (fuentes.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Tema.primario.withValues(alpha: .06),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r?['estado'] == 'busqueda' ? 'Documentos encontrados' : 'Fuentes',
                        style: const TextStyle(fontWeight: FontWeight.w800, color: Tema.primario, fontSize: 13)),
                    const SizedBox(height: 6),
                    for (final f in fuentes)
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => abrir(f['archivo_url'] ?? f['fuente_url']),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: Tema.primario, borderRadius: BorderRadius.circular(8)),
                              child: Text(f['id'], style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text([f['titulo'], numeroAparte(f), if (f['pagina'] != null) 'pág. ${f['pagina']}'].where((x) => x != null && '$x'.isNotEmpty).join(' · '),
                                  style: const TextStyle(fontSize: 13), maxLines: 3, overflow: TextOverflow.ellipsis),
                            ),
                            const Icon(Icons.open_in_new_rounded, size: 16, color: Tema.primario),
                          ]),
                        ),
                      ),
                  ]),
                ),
              ],
              if (r?['consulta_id'] != null && r?['estado'] != 'conversacion') _Valorar(r!),
              if (onSugerencia != null && sugerencias.isNotEmpty) ...[
                const SizedBox(height: 14),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final s in sugerencias)
                    // No es ActionChip: el chip corta el texto en una línea y en el
                    // celular las preguntas largas se perdían.
                    Material(
                      color: Colors.white,
                      shape: const StadiumBorder(side: BorderSide(color: Tema.borde)),
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: () => onSugerencia!(s),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.subdirectory_arrow_right_rounded, size: 16, color: Tema.primario),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(s,
                                  style: const TextStyle(
                                      color: Tema.tinta, fontWeight: FontWeight.w600, fontSize: 13.5, height: 1.3)),
                            ),
                          ]),
                        ),
                      ),
                    ),
                ]),
              ],
            ]),
          ),
        ),
      ]),
    );
  }
}

class _Escribiendo extends StatelessWidget {
  const _Escribiendo();
  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.only(bottom: 20),
        child: Row(children: [
          Logo(tam: 34, conTexto: false),
          SizedBox(width: 12),
          SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.5)),
          SizedBox(width: 10),
          Text('Buscando en documentos oficiales…', style: TextStyle(color: Tema.suave)),
        ]),
      );
}

class _Entrada extends StatelessWidget {
  const _Entrada({required this.ctrl, required this.cargando, required this.onEnviar});
  final TextEditingController ctrl;
  final bool cargando;
  final VoidCallback onEnviar;

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 6, 6, 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(40),
                border: Border.all(color: Tema.borde),
                boxShadow: Tema.sombra,
              ),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: ctrl,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => onEnviar(),
                    decoration: const InputDecoration(
                      hintText: '¿Qué quieres saber?',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                Material(
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: Ink(
                    decoration: const BoxDecoration(gradient: Tema.degradado, shape: BoxShape.circle),
                    child: InkWell(
                      onTap: cargando ? null : onEnviar,
                      child: const SizedBox(
                        width: 46, height: 46,
                        child: Icon(Icons.arrow_upward_rounded, color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 8),
            const Text('Respuestas generadas con IA a partir de documentos oficiales. Verifica siempre la fuente.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: Tema.suave)),
          ]),
        ),
      );
}

/// ¿Te sirvió? 👍 / 👎 (indicador de utilidad percibida). Se guarda en la respuesta para no repetir.
class _Valorar extends StatefulWidget {
  const _Valorar(this.r);
  final Map<String, dynamic> r;
  @override
  State<_Valorar> createState() => _ValorarEstado();
}

class _ValorarEstado extends State<_Valorar> {
  Future<void> _votar(int valor) async {
    setState(() => widget.r['valoracion'] = valor);
    try {
      await Datos.valorar(widget.r['consulta_id'] as int, valor);
    } catch (_) {/* si falla, no molesta al usuario */}
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.r['valoracion'] as int?;
    const ayudas = ['No me sirvió', 'Me sirvió poco', 'Regular', 'Me sirvió', 'Me sirvió mucho'];
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(v == null ? '¿Qué tan útil fue esta respuesta?' : 'Gracias por tu opinión',
            style: const TextStyle(color: Tema.suave, fontSize: 12.5)),
        const SizedBox(width: 4),
        for (var i = 1; i <= 5; i++)
          IconButton(
            tooltip: ayudas[i - 1],
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            iconSize: 20,
            onPressed: v == null ? () => _votar(i) : null,
            icon: Icon(v != null && i <= v ? Icons.star_rounded : Icons.star_outline_rounded,
                color: v != null && i <= v ? Tema.acento : Tema.suave),
          ),
      ]),
    );
  }
}
