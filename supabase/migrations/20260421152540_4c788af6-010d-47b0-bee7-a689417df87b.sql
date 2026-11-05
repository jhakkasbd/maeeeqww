-- ============= Categories =============
CREATE TABLE IF NOT EXISTS public.categories (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  slug text NOT NULL UNIQUE,
  featured boolean NOT NULL DEFAULT false,
  sort_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Anyone view categories" ON public.categories
  FOR SELECT USING (true);

CREATE POLICY "Admins manage categories" ON public.categories
  FOR ALL USING (has_role(auth.uid(), 'admin'::app_role))
  WITH CHECK (has_role(auth.uid(), 'admin'::app_role));

CREATE TRIGGER trg_categories_updated
  BEFORE UPDATE ON public.categories
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- ============= Size Guide =============
CREATE TABLE IF NOT EXISTS public.size_charts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,                -- e.g. "T-Shirt", "Pant"
  description text NOT NULL DEFAULT '',
  unit text NOT NULL DEFAULT 'inches',
  headers jsonb NOT NULL DEFAULT '[]'::jsonb,  -- e.g. ["Size","Chest","Length"]
  rows jsonb NOT NULL DEFAULT '[]'::jsonb,     -- e.g. [["S","36-38","27"], ...]
  sort_order integer NOT NULL DEFAULT 0,
  active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.size_charts ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Anyone view size charts" ON public.size_charts
  FOR SELECT USING (true);

CREATE POLICY "Admins manage size charts" ON public.size_charts
  FOR ALL USING (has_role(auth.uid(), 'admin'::app_role))
  WITH CHECK (has_role(auth.uid(), 'admin'::app_role));

CREATE TRIGGER trg_size_charts_updated
  BEFORE UPDATE ON public.size_charts
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- Seed defaults (only if empty)
INSERT INTO public.size_charts (name, description, headers, rows, sort_order)
SELECT 'T-Shirt', 'All measurements in inches. Pick the size closest to your chest.',
       '["Size","Chest","Length"]'::jsonb,
       '[["S","36-38","27"],["M","38-40","28"],["L","40-42","29"],["XL","42-44","30"],["XXL","44-46","31"]]'::jsonb,
       1
WHERE NOT EXISTS (SELECT 1 FROM public.size_charts);

INSERT INTO public.size_charts (name, description, headers, rows, sort_order)
SELECT 'Pant', 'All measurements in inches. Waist measured at natural waistline.',
       '["Size","Waist","Length"]'::jsonb,
       '[["28","28","40"],["30","30","40.5"],["32","32","41"],["34","34","41.5"],["36","36","42"]]'::jsonb,
       2
WHERE (SELECT COUNT(*) FROM public.size_charts) <= 1;