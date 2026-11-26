-- ============================================================
-- HedgeDesk Lite · Migración 007 · Storage: bucket privado 'hedge-soportes'
-- Requiere 006. Reversa: 007_hedge_storage.down.sql
-- Ruta obligatoria: {empresa_id}/{entidad}/{id}/{archivo}. Las tablas guardan
-- soporte_path; la UI pide una URL firmada al mostrar. Nadie borra ni sobrescribe.
-- ============================================================

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('hedge-soportes', 'hedge-soportes', false, 10485760, ARRAY['application/pdf', 'image/png', 'image/jpeg'])
ON CONFLICT (id) DO NOTHING;

CREATE POLICY hedge_soportes_select ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'hedge-soportes'
         AND (storage.foldername(name))[1] = hedge.mi_empresa_id()::text);

CREATE POLICY hedge_soportes_insert ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'hedge-soportes'
              AND (storage.foldername(name))[1] = hedge.mi_empresa_id()::text
              AND hedge.es_operador_o_admin());
