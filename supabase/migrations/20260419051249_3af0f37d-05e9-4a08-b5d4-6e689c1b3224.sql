-- Update track_order to accept order_id, email, or phone (any one)
CREATE OR REPLACE FUNCTION public.track_order(
  _order_id text DEFAULT NULL,
  _email text DEFAULT NULL,
  _phone text DEFAULT NULL
)
RETURNS TABLE (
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
  _oid uuid;
  _email_norm text := nullif(trim(lower(coalesce(_email, ''))), '');
  _phone_norm text := nullif(regexp_replace(coalesce(_phone, ''), '\D', '', 'g'), '');
  _order_norm text := nullif(trim(coalesce(_order_id, '')), '');
BEGIN
  IF _order_norm IS NULL AND _email_norm IS NULL AND _phone_norm IS NULL THEN
    RETURN;
  END IF;

  -- Try parse order id (full uuid or 8-char prefix)
  IF _order_norm IS NOT NULL THEN
    BEGIN
      _oid := _order_norm::uuid;
    EXCEPTION WHEN others THEN
      _oid := NULL;
    END;
  END IF;

  RETURN QUERY
  SELECT o.id, o.status, o.customer_name, o.customer_phone, o.customer_email,
         o.shipping_address, o.payment_method, o.items, o.subtotal, o.shipping_fee,
         o.discount_amount, o.total, o.coupon_code, o.notes, o.created_at, o.updated_at
  FROM public.orders o
  WHERE
    (_oid IS NOT NULL AND o.id = _oid)
    OR (_order_norm IS NOT NULL AND _oid IS NULL AND substring(o.id::text, 1, length(_order_norm)) = lower(_order_norm))
    OR (_email_norm IS NOT NULL AND lower(coalesce(o.customer_email, '')) = _email_norm)
    OR (_phone_norm IS NOT NULL AND regexp_replace(coalesce(o.customer_phone, ''), '\D', '', 'g') = _phone_norm)
  ORDER BY o.created_at DESC
  LIMIT 5;
END;
$$;