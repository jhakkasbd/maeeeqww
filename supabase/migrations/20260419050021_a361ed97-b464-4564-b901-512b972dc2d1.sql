-- Public order tracking: allow lookup by order id + matching phone or email (no auth required)
CREATE OR REPLACE FUNCTION public.track_order(
  _order_id text,
  _contact text
)
RETURNS TABLE(
  id uuid,
  status text,
  customer_name text,
  customer_phone text,
  customer_email text,
  shipping_address text,
  payment_method text,
  items jsonb,
  subtotal integer,
  shipping_fee integer,
  discount_amount integer,
  total integer,
  coupon_code text,
  notes text,
  created_at timestamptz,
  updated_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_order_uuid uuid;
  v_contact text;
BEGIN
  IF _order_id IS NULL OR length(trim(_order_id)) = 0 THEN
    RETURN;
  END IF;
  IF _contact IS NULL OR length(trim(_contact)) < 4 THEN
    RETURN;
  END IF;

  -- Try parsing full UUID first; otherwise try short prefix (first 8 chars)
  BEGIN
    v_order_uuid := trim(_order_id)::uuid;
  EXCEPTION WHEN others THEN
    v_order_uuid := NULL;
  END;

  v_contact := lower(trim(_contact));

  RETURN QUERY
  SELECT
    o.id, o.status, o.customer_name, o.customer_phone, o.customer_email,
    o.shipping_address, o.payment_method, o.items, o.subtotal, o.shipping_fee,
    o.discount_amount, o.total, o.coupon_code, o.notes, o.created_at, o.updated_at
  FROM public.orders o
  WHERE (
    (v_order_uuid IS NOT NULL AND o.id = v_order_uuid)
    OR substr(o.id::text, 1, 8) = lower(trim(_order_id))
  )
  AND (
    lower(coalesce(o.customer_email, '')) = v_contact
    OR regexp_replace(coalesce(o.customer_phone, ''), '\D', '', 'g')
       = regexp_replace(v_contact, '\D', '', 'g')
  )
  LIMIT 1;
END;
$$;

-- Allow anonymous (and authenticated) access to call this function
GRANT EXECUTE ON FUNCTION public.track_order(text, text) TO anon, authenticated;