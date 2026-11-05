
-- ============================================================
-- 1) Atomic place_order RPC: prices/totals computed server-side
-- ============================================================
CREATE OR REPLACE FUNCTION public.place_order(
  _items jsonb,
  _customer_name text,
  _customer_phone text,
  _customer_email text,
  _shipping_address text,
  _payment_method text,
  _notes text,
  _shipping_fee integer,
  _coupon_code text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_order_id uuid;
  v_item jsonb;
  v_product RECORD;
  v_qty integer;
  v_size text;
  v_color text;
  v_subtotal integer := 0;
  v_validated_items jsonb := '[]'::jsonb;
  v_coupon RECORD;
  v_discount integer := 0;
  v_total integer;
  v_shipping integer;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  IF _items IS NULL OR jsonb_array_length(_items) = 0 THEN
    RAISE EXCEPTION 'Cart is empty';
  END IF;

  IF jsonb_array_length(_items) > 100 THEN
    RAISE EXCEPTION 'Too many items';
  END IF;

  IF _customer_name IS NULL OR length(trim(_customer_name)) = 0
     OR _customer_phone IS NULL OR length(trim(_customer_phone)) = 0
     OR _shipping_address IS NULL OR length(trim(_shipping_address)) = 0 THEN
    RAISE EXCEPTION 'Missing required fields';
  END IF;

  IF _payment_method NOT IN ('cod', 'bkash', 'nagad') THEN
    RAISE EXCEPTION 'Invalid payment method';
  END IF;

  -- Validate each item against the database & rebuild items + subtotal
  FOR v_item IN SELECT * FROM jsonb_array_elements(_items)
  LOOP
    v_qty := COALESCE((v_item->>'quantity')::int, 0);
    v_size := COALESCE(v_item->>'size', '');
    v_color := COALESCE(v_item->>'color', '');

    IF v_qty <= 0 OR v_qty > 100 THEN
      RAISE EXCEPTION 'Invalid quantity';
    END IF;

    SELECT id, name, price, in_stock, size_stock
      INTO v_product
      FROM public.products
     WHERE id = (v_item->>'productId')::uuid;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Product not found';
    END IF;

    IF NOT v_product.in_stock THEN
      RAISE EXCEPTION 'Product out of stock: %', v_product.name;
    END IF;

    -- Check size stock availability
    IF v_size <> '' AND COALESCE((v_product.size_stock->>v_size)::int, 0) < v_qty THEN
      RAISE EXCEPTION 'Insufficient stock for % (size %)', v_product.name, v_size;
    END IF;

    v_subtotal := v_subtotal + (v_product.price * v_qty);

    v_validated_items := v_validated_items || jsonb_build_object(
      'productId', v_product.id,
      'name', v_product.name,
      'price', v_product.price,
      'size', v_size,
      'color', v_color,
      'quantity', v_qty
    );
  END LOOP;

  -- Validate shipping fee (must be non-negative; clamp to sane max)
  v_shipping := GREATEST(0, COALESCE(_shipping_fee, 0));
  IF v_shipping > 10000 THEN
    v_shipping := 10000;
  END IF;

  -- Validate coupon server-side
  IF _coupon_code IS NOT NULL AND length(trim(_coupon_code)) > 0 THEN
    SELECT * INTO v_coupon
      FROM public.coupons
     WHERE upper(code) = upper(trim(_coupon_code))
       AND active = true
     LIMIT 1;

    IF FOUND
       AND (v_coupon.expires_at IS NULL OR v_coupon.expires_at >= now())
       AND (v_coupon.usage_limit IS NULL OR v_coupon.times_used < v_coupon.usage_limit)
       AND (v_coupon.min_order_amount = 0 OR v_subtotal >= v_coupon.min_order_amount)
    THEN
      IF v_coupon.discount_type = 'percentage' THEN
        v_discount := round((v_subtotal * v_coupon.discount_value) / 100.0);
      ELSE
        v_discount := v_coupon.discount_value;
      END IF;
      IF v_discount > v_subtotal THEN
        v_discount := v_subtotal;
      END IF;
    ELSE
      -- Invalid coupon: ignore silently (no discount)
      v_discount := 0;
      _coupon_code := NULL;
    END IF;
  END IF;

  v_total := GREATEST(0, v_subtotal + v_shipping - v_discount);

  -- Insert order (bypasses RLS via SECURITY DEFINER, but we set user_id explicitly)
  INSERT INTO public.orders (
    user_id, customer_name, customer_email, customer_phone,
    shipping_address, items, subtotal, shipping_fee,
    discount_amount, coupon_code, total, payment_method, notes
  ) VALUES (
    v_user_id, trim(_customer_name), _customer_email, trim(_customer_phone),
    trim(_shipping_address), v_validated_items, v_subtotal, v_shipping,
    v_discount, _coupon_code, v_total, _payment_method, _notes
  )
  RETURNING id INTO v_order_id;

  -- Decrement stock atomically for each validated item
  FOR v_item IN SELECT * FROM jsonb_array_elements(v_validated_items)
  LOOP
    v_size := v_item->>'size';
    v_qty := (v_item->>'quantity')::int;
    IF v_size <> '' THEN
      UPDATE public.products
         SET size_stock = jsonb_set(
               COALESCE(size_stock, '{}'::jsonb),
               ARRAY[v_size],
               to_jsonb(GREATEST(0, COALESCE((size_stock->>v_size)::int, 0) - v_qty))
             ),
             updated_at = now()
       WHERE id = (v_item->>'productId')::uuid;
    END IF;
  END LOOP;

  -- Increment coupon usage if coupon was applied
  IF _coupon_code IS NOT NULL AND v_coupon.id IS NOT NULL THEN
    UPDATE public.coupons
       SET times_used = times_used + 1, updated_at = now()
     WHERE id = v_coupon.id;
  END IF;

  RETURN v_order_id;
END;
$$;

GRANT EXECUTE ON FUNCTION public.place_order(jsonb, text, text, text, text, text, text, integer, text) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.place_order(jsonb, text, text, text, text, text, text, integer, text) FROM anon, public;

-- ============================================================
-- 2) Lock down direct stock-decrement RPC from clients
-- ============================================================
REVOKE EXECUTE ON FUNCTION public.decrement_size_stock(uuid, integer, text) FROM anon, authenticated, public;
REVOKE EXECUTE ON FUNCTION public.decrement_size_stock(uuid, text, integer) FROM anon, authenticated, public;
REVOKE EXECUTE ON FUNCTION public.increment_coupon_usage(uuid) FROM anon, authenticated, public;

-- ============================================================
-- 3) Mask customer names on publicly-readable reviews
-- ============================================================
-- Tighten existing public SELECT policy to exclude the customer_name column.
-- Approach: drop the broad public-read policy and replace with an authenticated-only
-- one. Public visitors will read reviews via the masked view defined below.
DROP POLICY IF EXISTS "Anyone can view approved reviews" ON public.product_reviews;

CREATE POLICY "Authenticated can view approved reviews"
ON public.product_reviews
FOR SELECT
TO authenticated
USING (approved = true);

-- Public-facing view with masked names (e.g. "Rahim K.")
CREATE OR REPLACE VIEW public.product_reviews_public
WITH (security_invoker = true) AS
SELECT
  id,
  product_id,
  rating,
  title,
  comment,
  CASE
    WHEN customer_name IS NULL OR length(trim(customer_name)) = 0 THEN 'Customer'
    WHEN position(' ' IN trim(customer_name)) = 0 THEN
      left(trim(customer_name), 1) || repeat('*', greatest(length(trim(customer_name)) - 1, 1))
    ELSE
      split_part(trim(customer_name), ' ', 1) || ' ' ||
      left(split_part(trim(customer_name), ' ', 2), 1) || '.'
  END AS customer_name,
  created_at
FROM public.product_reviews
WHERE approved = true;

GRANT SELECT ON public.product_reviews_public TO anon, authenticated;
