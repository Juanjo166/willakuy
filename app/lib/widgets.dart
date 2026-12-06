import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import 'datos.dart';
import 'tema.dart';

final _fecha = DateFormat('dd/MM/yyyy');

String fecha(dynamic v) {
  if (v == null) return '—';
  final d = DateTime.tryParse(v.toString());
  return d == null ? v.toString() : _fecha.format(d.toLocal());
}

/// Número oficial del documento, solo si no está ya en su título (evita "Comunicado 038-2026 · 038-2026").
String? numeroAparte(Map d) {
  final n = (d['numero'] ?? '').toString().trim();
  if (n.isEmpty) return null;
  String plano(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  return plano('${d['titulo'] ?? ''}').contains(plano(n)) ? null : n;
}

Future<void> abrir(String? url) async {
  if (url == null || url.isEmpty) return;
  await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}

class EstadoChip extends StatelessWidget {
  const EstadoChip(this.estado, {super.key});
  final String estado;

  @override
  Widget build(BuildContext context) {
    final (texto, color) = switch (estado) {
      'abierta' => ('Abierta', Tema.exito),
      'en_proceso' => ('En proceso', Tema.acento),
      _ => ('Cerrada', Tema.neutro),
    };
    return Semantics(
      label: 'Estado: $texto',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(texto,
            style: TextStyle(
                color: color, fontWeight: FontWeight.w600, fontSize: 12)),
      ),
    );
  }
}

class Cargando extends StatelessWidget {
  const Cargando({super.key});
  @override
  Widget build(BuildContext context) =>
      const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()));
}

class Vacio extends StatelessWidget {
  const Vacio(this.mensaje, {this.icono = Icons.inbox_outlined, super.key});
  final String mensaje;
  final IconData icono;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icono, size: 48, color: Tema.neutro.withValues(alpha: .5)),
            const SizedBox(height: 12),
            Text(mensaje, textAlign: TextAlign.center, style: const TextStyle(color: Tema.suave)),
          ]),
        ),
      );
}

/// Ancho máximo para que la web se vea bien en pantallas grandes.
class Contenido extends StatelessWidget {
  const Contenido({required this.child, super.key});
  final Widget child;
  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: child,
        ),
      );
}

/// Cabecera con la foto del Arco y velo oscuro, común a las pantallas internas.
class CabeceraGradiente extends StatelessWidget {
  const CabeceraGradiente({
    required this.titulo,
    this.subtitulo,
    this.atras = false,
    this.arriba,
    this.abajo,
    super.key,
  });
  final String titulo;
  final String? subtitulo;
  final bool atras;
  final Widget? arriba; // p. ej. chips de estado
  final Widget? abajo; // p. ej. buscador o botones

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      decoration: Tema.fotoOscura(radio: const BorderRadius.vertical(bottom: Radius.circular(32))),
      child: SafeArea(
        bottom: false,
        child: Contenido(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, atras ? 8 : 20, 20, 28),
            child: SizedBox(
              width: double.infinity,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (atras)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: IconButton.filled(
                    style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: .18)),
                    onPressed: () => context.canPop() ? context.pop() : context.go('/inicio'),
                    icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                    tooltip: 'Volver',
                  ),
                ),
              if (arriba != null) ...[arriba!, const SizedBox(height: 12)],
              Text(titulo,
                  style: t.headlineMedium?.copyWith(
                      color: Colors.white, fontWeight: FontWeight.w300, height: 1.15, letterSpacing: -.5)),
              if (subtitulo != null) ...[
                const SizedBox(height: 6),
                Text(subtitulo!, style: t.bodyLarge?.copyWith(color: Colors.white.withValues(alpha: .85))),
              ],
              if (abajo != null) ...[const SizedBox(height: 20), abajo!],
            ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Buscador blanco para usar dentro de la cabecera.
class BuscadorBlanco extends StatelessWidget {
  const BuscadorBlanco({required this.hint, required this.onSubmitted, this.controller, super.key});
  final String hint;
  final ValueChanged<String> onSubmitted;
  final TextEditingController? controller;
  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search_rounded),
          hintText: hint,
          border: const OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(30)), borderSide: BorderSide.none),
          enabledBorder: const OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(30)), borderSide: BorderSide.none),
        ),
        onSubmitted: onSubmitted,
      );
}

/// Ícono y color según el tipo de documento.
(IconData, Color, String) estiloTipo(String? tipo) => switch (tipo) {
      'resolucion' => (Icons.gavel_rounded, Tema.violeta, 'Resolución'),
      'cronograma' => (Icons.event_note_rounded, Tema.celeste, 'Cronograma'),
      'resultados' => (Icons.fact_check_rounded, Tema.exito, 'Resultados'),
      'fe_erratas' => (Icons.edit_note_rounded, Tema.primario, 'Fe de erratas'),
      'comunicado' => (Icons.campaign_rounded, Tema.acento, 'Comunicado'),
      'normativa' => (Icons.balance_rounded, Tema.tinta, 'Norma'),
      'directiva' => (Icons.rule_rounded, Tema.primario, 'Directiva'),
      'oficio' => (Icons.mail_outline_rounded, Tema.celeste, 'Oficio'),
      _ => (Icons.description_rounded, Tema.suave, 'Documento'),
    };

/// Tarjeta blanca con borde y sombra suave.
class TarjetaSuave extends StatelessWidget {
  const TarjetaSuave({required this.child, this.onTap, this.padding = const EdgeInsets.all(18), super.key});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Tema.borde),
            boxShadow: Tema.sombra),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: onTap,
            child: Padding(padding: padding, child: child),
          ),
        ),
      );
}

/// Etiqueta de vigencia; null si el documento está vigente.
String? etiquetaVigencia(String? v) => switch (v) {
      'modificado' => 'Modificado',
      'sin_efecto' => 'Sin efecto',
      'derogado' => 'Derogado',
      _ => null,
    };

/// Tarjeta de documento reutilizable (ficha y pantalla Documentos).
class TarjetaDocumento extends StatelessWidget {
  const TarjetaDocumento(this.d, {this.extracto, super.key});
  final Map<String, dynamic> d;
  final Widget? extracto;

  @override
  Widget build(BuildContext context) {
    final (icono, color, etiqueta) = estiloTipo(d['tipo']);
    return TarjetaSuave(
      onTap: () => abrir(Datos.urlArchivo(d['archivo_path']) ?? d['fuente_url']),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(14)),
          child: Icon(icono, color: color),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(8)),
                child: Text(etiqueta, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
              if (d['reemplaza_id'] != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: Tema.fondo, borderRadius: BorderRadius.circular(8)),
                  child: const Text('Actualiza un documento anterior',
                      style: TextStyle(color: Tema.suave, fontSize: 11, fontWeight: FontWeight.w600)),
                ),
              if (etiquetaVigencia(d['vigencia']) case final v?)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: Tema.primario.withValues(alpha: .12), borderRadius: BorderRadius.circular(8)),
                  child: Text(v, style: const TextStyle(color: Tema.primario, fontSize: 11, fontWeight: FontWeight.w700)),
                ),
            ]),
            const SizedBox(height: 8),
            Text(d['titulo'], style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, height: 1.3)),
            if (d['vigencia_nota'] != null && d['vigencia'] != 'vigente') ...[
              const SizedBox(height: 4),
              Text(d['vigencia_nota'], style: const TextStyle(color: Tema.primario, fontSize: 12.5, height: 1.3)),
            ],
            const SizedBox(height: 4),
            Text(
              [?numeroAparte(d), if (d['entidad'] != null) d['entidad'], fecha(d['fecha_publicacion'])]
                  .join(' · '),
              style: const TextStyle(color: Tema.suave, fontSize: 13),
            ),
            if (extracto != null) ...[const SizedBox(height: 10), extracto!],
          ]),
        ),
        const SizedBox(width: 8),
        const Icon(Icons.open_in_new_rounded, size: 18, color: Tema.primario),
      ]),
    );
  }
}

