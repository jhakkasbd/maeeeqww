ALTER TABLE public.products
ADD COLUMN size_stock jsonb NOT NULL DEFAULT '{}'::jsonb;