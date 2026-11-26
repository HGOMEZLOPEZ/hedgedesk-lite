-- Reversa de 007_hedge_storage.sql
-- Supabase no permite borrar archivos con DELETE sobre storage.objects:
-- si el bucket tiene archivos, vacíalo antes desde Storage en el dashboard.
DROP POLICY IF EXISTS hedge_soportes_select ON storage.objects;
DROP POLICY IF EXISTS hedge_soportes_insert ON storage.objects;
DELETE FROM storage.buckets WHERE id = 'hedge-soportes';
