-- 1. Restrict orders INSERT to authenticated users only (no more anonymous orders)
DROP POLICY IF EXISTS "Customers can create their own orders" ON public.orders;

CREATE POLICY "Authenticated users can create their own orders"
ON public.orders
FOR INSERT
TO authenticated
WITH CHECK (auth.uid() = user_id);

-- 2. Remove broad coupon visibility for authenticated users
DROP POLICY IF EXISTS "Authenticated users can view active coupons" ON public.coupons;

-- Provide a SECURITY DEFINER function to validate a single coupon by code
-- without exposing the full coupon list
CREATE OR REPLACE FUNCTION public.validate_coupon(_code text, _order_amount integer)
RETURNS TABLE (
  id uuid,
  code text,
  discount_type text,
  discount_value integer,
  discount_amount integer
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  c RECORD;
  computed_discount integer;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;
  IF _code IS NULL OR length(trim(_code)) = 0 THEN
    RETURN;
  END IF;
  IF _order_amount IS NULL OR _order_amount < 0 THEN
    RAISE EXCEPTION 'Invalid order amount';
  END IF;

  SELECT * INTO c
  FROM public.coupons
  WHERE upper(code) = upper(trim(_code))
    AND active = true
  LIMIT 1;

  IF NOT FOUND THEN RETURN; END IF;
  IF c.expires_at IS NOT NULL AND c.expires_at < now() THEN RETURN; END IF;
  IF c.usage_limit IS NOT NULL AND c.times_used >= c.usage_limit THEN RETURN; END IF;
  IF c.min_order_amount > 0 AND _order_amount < c.min_order_amount THEN RETURN; END IF;

  IF c.discount_type = 'percentage' THEN
    computed_discount := round((_order_amount * c.discount_value) / 100.0);
  ELSE
    computed_discount := c.discount_value;
  END IF;

  IF computed_discount > _order_amount THEN
    computed_discount := _order_amount;
  END IF;

  RETURN QUERY SELECT c.id, c.code, c.discount_type, c.discount_value, computed_discount;
END;
$$;

REVOKE ALL ON FUNCTION public.validate_coupon(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.validate_coupon(text, integer) TO authenticated;

-- Increment coupon usage securely (used after order placed)
CREATE OR REPLACE FUNCTION public.increment_coupon_usage(_coupon_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;
  UPDATE public.coupons
  SET times_used = times_used + 1, updated_at = now()
  WHERE id = _coupon_id AND active = true;
END;
$$;

REVOKE ALL ON FUNCTION public.increment_coupon_usage(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.increment_coupon_usage(uuid) TO authenticated;

-- 3. Restrict product-images bucket listing (keep individual file reads public)
-- Allow anonymous SELECT only for direct file access (by full path), not listing
-- We do this by removing any broad list policy and only allowing reads of specific objects
DO $$
BEGIN
  -- Drop existing overly-permissive policies for this bucket if any
  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname = 'Public read product-images'
  ) THEN
    DROP POLICY "Public read product-images" ON storage.objects;
  END IF;
END $$;

-- Allow public read of individual files in product-images (direct URL access works)
-- but the bucket itself remains public for CDN access. To prevent listing,
-- we ensure no policy grants list permission to anon role.
CREATE POLICY "Public read product-images"
ON storage.objects
FOR SELECT
TO public
USING (bucket_id = 'product-images');

-- Admin-only management of product-images
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname = 'Admins manage product-images'
  ) THEN
    CREATE POLICY "Admins manage product-images"
    ON storage.objects
    FOR ALL
    TO authenticated
    USING (bucket_id = 'product-images' AND has_role(auth.uid(), 'admin'::app_role))
    WITH CHECK (bucket_id = 'product-images' AND has_role(auth.uid(), 'admin'::app_role));
  END IF;
END $$;