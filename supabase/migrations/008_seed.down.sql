-- Reversa de 008_seed.sql · borra TODO lo de la empresa del seed (NIT '000.000.000-0').
-- El ledger es inmutable: se desactiva el trigger solo durante esta limpieza.
DO $$
DECLARE v_emp uuid;
BEGIN
  SELECT id INTO v_emp FROM public.empresa WHERE nit = '000.000.000-0';
  IF v_emp IS NULL THEN RETURN; END IF;

  ALTER TABLE public.valoracion_mtm DISABLE TRIGGER trg_00_inmutable;
  ALTER TABLE public.transaccion_derivado DISABLE TRIGGER trg_00_inmutable;

  DELETE FROM public.valoracion_mtm v USING public.cobertura c WHERE v.cobertura_id = c.id AND c.empresa_id = v_emp;
  DELETE FROM public.transaccion_derivado t USING public.cobertura c WHERE t.cobertura_id = c.id AND c.empresa_id = v_emp;
  DELETE FROM public.novedad WHERE empresa_id = v_emp;
  DELETE FROM public.cobertura WHERE empresa_id = v_emp;
  DELETE FROM public.factura WHERE empresa_id = v_emp;
  DELETE FROM public.contrato_compra WHERE empresa_id = v_emp;
  DELETE FROM public.precio_mercado p USING public.commodity k WHERE p.commodity_id = k.id AND k.empresa_id = v_emp;
  DELETE FROM public.contraparte WHERE empresa_id = v_emp;
  DELETE FROM public.commodity WHERE empresa_id = v_emp;
  UPDATE public.profiles SET empresa_id = NULL WHERE empresa_id = v_emp;
  DELETE FROM public.empresa WHERE id = v_emp;

  ALTER TABLE public.transaccion_derivado ENABLE TRIGGER trg_00_inmutable;
  ALTER TABLE public.valoracion_mtm ENABLE TRIGGER trg_00_inmutable;
END $$;
