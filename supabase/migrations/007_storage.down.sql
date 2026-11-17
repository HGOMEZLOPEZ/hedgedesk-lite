-- Reversa de 007_storage.sql (borra los archivos del bucket)
DROP POLICY IF EXISTS soportes_select ON storage.objects;
DROP POLICY IF EXISTS soportes_insert ON storage.objects;
DELETE FROM storage.objects WHERE bucket_id = 'soportes';
DELETE FROM storage.buckets WHERE id = 'soportes';
