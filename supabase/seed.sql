-- WILLAKUY: datos de demostración (SINTÉTICOS)
-- Ejecutar después de schema.sql. Ningún dato corresponde a personas reales.

insert into convocatorias (id, titulo, entidad, tipo, estado, fuente_url) values
 ('11111111-0000-0000-0000-000000000001', 'Proceso de contrata de personal D.L. 276 - 2026', 'DREA', 'dl276', 'en_proceso', 'https://dreayacucho.gob.pe/avisos'),
 ('11111111-0000-0000-0000-000000000002', 'Contrato docente 2027 - UGEL Huamanga', 'UGEL Huamanga', 'contrata_docente', 'abierta', 'https://dreayacucho.gob.pe/avisos'),
 ('11111111-0000-0000-0000-000000000003', 'Convocatoria CAS N.° 010-2026 - Auxiliar administrativo', 'UGEL Huanta', 'cas', 'cerrada', 'https://dreayacucho.gob.pe/avisos')
on conflict do nothing;

insert into documentos (id, convocatoria_id, titulo, tipo, numero, entidad, fecha_publicacion, fuente_url, estado_ingesta, origen_texto, resumen) values
 ('22222222-0000-0000-0000-000000000001', '11111111-0000-0000-0000-000000000001',
  'Cronograma del proceso D.L. 276 - 2026', 'cronograma', 'DEMO-2026-101', 'DREA', '2026-11-20 10:00-05',
  'https://dreayacucho.gob.pe/avisos', 'listo', 'texto', 'Cronograma inicial del proceso de contrata de personal administrativo.'),
 ('22222222-0000-0000-0000-000000000002', '11111111-0000-0000-0000-000000000001',
  'Comunicado: reprogramación de cronograma D.L. 276 - 2026', 'comunicado', 'DEMO-2026-114', 'DREA', '2026-12-04 16:51-05',
  'https://dreayacucho.gob.pe/avisos', 'listo', 'ocr', 'Se reprograma la entrevista personal al 14/12/2026 por feriado regional.'),
 ('22222222-0000-0000-0000-000000000003', '11111111-0000-0000-0000-000000000002',
  'Bases de contrato docente 2027', 'resolucion', 'DEMO-2027-014', 'UGEL Huamanga', '2026-12-01 09:00-05',
  'https://dreayacucho.gob.pe/avisos', 'listo', 'texto', 'Requisitos y etapas del contrato docente 2027.')
on conflict do nothing;

update documentos set reemplaza_id = '22222222-0000-0000-0000-000000000001'
where id = '22222222-0000-0000-0000-000000000002';

insert into fragmentos (documento_id, pagina, texto) values
 ('22222222-0000-0000-0000-000000000001', 1,
  'Cronograma del proceso de contrata de personal administrativo D.L. 276. Entrevista personal: 07/12/2026. Publicación final del cuadro de méritos: 09/12/2026. Adjudicación de plazas: 11/12/2026.'),
 ('22222222-0000-0000-0000-000000000002', 1,
  'Reprogramación de cronograma. Mediante decreto regional se declaró feriado el lunes 07 de diciembre de 2026. Los postulantes programados para la entrevista del 07 de diciembre serán reprogramados para el 14 de diciembre. Publicación final del cuadro de méritos: 16/12/2026. Adjudicación de plazas: 18/12/2026. Emisión de resolución y suscripción de contrato: del 23/12/2026 al 28/12/2026.'),
 ('22222222-0000-0000-0000-000000000003', 1,
  'Requisitos para contrato docente 2027: título pedagógico, colegiatura vigente y no registrar antecedentes. La inscripción es virtual del 05/01/2027 al 09/01/2027.'),
 ('22222222-0000-0000-0000-000000000003', 2,
  'Etapas: verificación de requisitos, evaluación de expedientes, publicación de resultados y adjudicación pública.');

insert into cronograma (documento_id, convocatoria_id, orden, actividad, responsable, inicio, termino) values
 ('22222222-0000-0000-0000-000000000002', '11111111-0000-0000-0000-000000000001', 1, 'Entrevista personal', 'Comité de contratación', '2026-12-14', '2026-12-14'),
 ('22222222-0000-0000-0000-000000000002', '11111111-0000-0000-0000-000000000001', 2, 'Publicación final de cuadro de méritos', 'Comité de contratación', '2026-12-16', '2026-12-16'),
 ('22222222-0000-0000-0000-000000000002', '11111111-0000-0000-0000-000000000001', 3, 'Adjudicación de plazas', 'Comité de contratación', '2026-12-18', '2026-12-18'),
 ('22222222-0000-0000-0000-000000000002', '11111111-0000-0000-0000-000000000001', 4, 'Emisión de resolución y suscripción de contrato', 'DRE/UGEL', '2026-12-23', '2026-12-28'),
 ('22222222-0000-0000-0000-000000000003', '11111111-0000-0000-0000-000000000002', 1, 'Inscripción virtual', 'UGEL Huamanga', '2027-01-05', '2027-01-09');
