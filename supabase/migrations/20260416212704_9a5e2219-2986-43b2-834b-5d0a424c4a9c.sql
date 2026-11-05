
-- 1) Restrict coupons SELECT to authenticated users only
DROP POLICY IF EXISTS "Anyone can view active coupons" ON public.coupons;
CREATE POLICY "Authenticated users can view active coupons"
  ON public.coupons FOR SELECT TO authenticated
  USING (active = true);

-- 2) Harden decrement_size_stock: require auth + reject negative quantity
CREATE OR REPLACE FUNCTION public.decrement_size_stock(_product_id uuid, _quantity integer, _size text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;
  IF _quantity IS NULL OR _quantity <= 0 THEN
    RAISE EXCEPTION 'Quantity must be positive';
  END IF;
  UPDATE public.products
  SET size_stock = jsonb_set(
    COALESCE(size_stock, '{}'::jsonb),
    ARRAY[_size],
    to_jsonb(GREATEST(0, COALESCE((size_stock->>_size)::int, 0) - _quantity))
  )
  WHERE id = _product_id;
END;
$$;
