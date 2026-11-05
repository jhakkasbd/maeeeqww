
-- ============================================================
-- WISHLISTS TABLE
-- ============================================================
CREATE TABLE public.wishlists (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id UUID NOT NULL,
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  UNIQUE(user_id, product_id)
);

ALTER TABLE public.wishlists ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view own wishlist" ON public.wishlists
  FOR SELECT USING (auth.uid() = user_id);
CREATE POLICY "Users can add to own wishlist" ON public.wishlists
  FOR INSERT WITH CHECK (auth.uid() = user_id);
CREATE POLICY "Users can remove from own wishlist" ON public.wishlists
  FOR DELETE USING (auth.uid() = user_id);
CREATE POLICY "Admins can view all wishlists" ON public.wishlists
  FOR SELECT USING (public.has_role(auth.uid(), 'admin'));

CREATE INDEX idx_wishlists_user ON public.wishlists(user_id);
CREATE INDEX idx_wishlists_product ON public.wishlists(product_id);

-- ============================================================
-- PRODUCT REVIEWS TABLE
-- ============================================================
CREATE TABLE public.product_reviews (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  user_id UUID NOT NULL,
  customer_name TEXT NOT NULL,
  rating INTEGER NOT NULL CHECK (rating >= 1 AND rating <= 5),
  title TEXT,
  comment TEXT NOT NULL,
  approved BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
  updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now()
);

ALTER TABLE public.product_reviews ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Anyone can view approved reviews" ON public.product_reviews
  FOR SELECT USING (approved = true);
CREATE POLICY "Users can view own reviews" ON public.product_reviews
  FOR SELECT USING (auth.uid() = user_id);
CREATE POLICY "Authenticated can create reviews" ON public.product_reviews
  FOR INSERT WITH CHECK (auth.uid() = user_id);
CREATE POLICY "Users can update own reviews" ON public.product_reviews
  FOR UPDATE USING (auth.uid() = user_id);
CREATE POLICY "Users can delete own reviews" ON public.product_reviews
  FOR DELETE USING (auth.uid() = user_id);
CREATE POLICY "Admins can manage all reviews" ON public.product_reviews
  FOR ALL USING (public.has_role(auth.uid(), 'admin'));

CREATE INDEX idx_reviews_product ON public.product_reviews(product_id);
CREATE INDEX idx_reviews_user ON public.product_reviews(user_id);

CREATE TRIGGER update_reviews_updated_at
  BEFORE UPDATE ON public.product_reviews
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- ============================================================
-- STOCK DECREMENT FUNCTION (called from checkout)
-- ============================================================
CREATE OR REPLACE FUNCTION public.decrement_size_stock(
  _product_id UUID,
  _size TEXT,
  _quantity INTEGER
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  current_stock JSONB;
  size_qty INTEGER;
BEGIN
  SELECT size_stock INTO current_stock FROM public.products WHERE id = _product_id;
  IF current_stock IS NULL THEN RETURN; END IF;
  size_qty := COALESCE((current_stock->>_size)::INTEGER, 0);
  size_qty := GREATEST(0, size_qty - _quantity);
  current_stock := jsonb_set(current_stock, ARRAY[_size], to_jsonb(size_qty));
  UPDATE public.products
    SET size_stock = current_stock,
        in_stock = CASE WHEN size_qty = 0 AND NOT EXISTS (
          SELECT 1 FROM jsonb_each_text(current_stock) WHERE value::int > 0
        ) THEN false ELSE in_stock END,
        updated_at = now()
    WHERE id = _product_id;
END;
$$;

-- ============================================================
-- STORAGE BUCKET FOR PRODUCT/HERO IMAGES
-- ============================================================
INSERT INTO storage.buckets (id, name, public)
VALUES ('product-images', 'product-images', true)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY "Product images are publicly accessible" ON storage.objects
  FOR SELECT USING (bucket_id = 'product-images');
CREATE POLICY "Admins can upload product images" ON storage.objects
  FOR INSERT WITH CHECK (
    bucket_id = 'product-images' AND public.has_role(auth.uid(), 'admin')
  );
CREATE POLICY "Admins can update product images" ON storage.objects
  FOR UPDATE USING (
    bucket_id = 'product-images' AND public.has_role(auth.uid(), 'admin')
  );
CREATE POLICY "Admins can delete product images" ON storage.objects
  FOR DELETE USING (
    bucket_id = 'product-images' AND public.has_role(auth.uid(), 'admin')
  );
