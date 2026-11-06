ALTER TABLE public.products
  ADD COLUMN meta_catalog_enabled BOOLEAN NOT NULL DEFAULT true,
  ADD COLUMN meta_catalog_set TEXT NOT NULL DEFAULT '';
