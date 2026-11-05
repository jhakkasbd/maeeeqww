
-- Helper: check if user is eligible for REVIEWDONE (2nd order, 1st delivered + approved review on it)
CREATE OR REPLACE FUNCTION public.is_reviewdone_eligible(_user_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_order_count int;
  v_first_order RECORD;
  v_item jsonb;
  v_product_id uuid;
  v_has_review boolean := false;
BEGIN
  IF _user_id IS NULL THEN RETURN false; END IF;

  -- Count non-cancelled orders. Must be exactly 1 → this would be the 2nd.
  SELECT count(*) INTO v_order_count
  FROM public.orders
  WHERE user_id = _user_id AND status <> 'cancelled';

  IF v_order_count <> 1 THEN
    RETURN false;
  END IF;

  -- Get the single existing order; must be delivered
  SELECT * INTO v_first_order
  FROM public.orders
  WHERE user_id = _user_id AND status <> 'cancelled'
  ORDER BY created_at ASC
  LIMIT 1;

  IF v_first_order.status <> 'delivered' THEN
    RETURN false;
  END IF;

  -- Must have an approved review for at least one product in that order
  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(v_first_order.items, '[]'::jsonb)) LOOP
    BEGIN
      v_product_id := (v_item->>'productId')::uuid;
    EXCEPTION WHEN others THEN v_product_id := NULL;
    END;
    IF v_product_id IS NOT NULL THEN
      IF EXISTS (
        SELECT 1 FROM public.product_reviews
        WHERE user_id = _user_id AND product_id = v_product_id AND approved = true
      ) THEN
        v_has_review := true;
        EXIT;
      END IF;
    END IF;
  END LOOP;

  RETURN v_has_review;
END;
$$;

-- Update validate_coupon to enforce REVIEWDONE rule
CREATE OR REPLACE FUNCTION public.validate_coupon(_code text, _order_amount integer)
 RETURNS TABLE(id uuid, code text, discount_type text, discount_value integer, discount_amount integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_coupon public.coupons%ROWTYPE;
  computed_discount integer;
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  IF _code IS NULL OR length(trim(_code)) = 0 THEN
    RETURN;
  END IF;

  IF _order_amount IS NULL OR _order_amount < 0 THEN
    RAISE EXCEPTION 'Invalid order amount';
  END IF;

  SELECT * INTO v_coupon
  FROM public.coupons AS cpn
  WHERE upper(cpn.code) = upper(trim(_code)) AND cpn.active = true
  LIMIT 1;

  IF NOT FOUND THEN RETURN; END IF;
  IF v_coupon.expires_at IS NOT NULL AND v_coupon.expires_at < now() THEN RETURN; END IF;
  IF v_coupon.usage_limit IS NOT NULL AND v_coupon.times_used >= v_coupon.usage_limit THEN RETURN; END IF;
  IF v_coupon.min_order_amount > 0 AND _order_amount < v_coupon.min_order_amount THEN RETURN; END IF;

  -- Special restriction: REVIEWDONE only valid for eligible users (2nd order after delivered + reviewed 1st)
  IF upper(v_coupon.code) = 'REVIEWDONE' THEN
    IF NOT public.is_reviewdone_eligible(v_uid) THEN
      RETURN;
    END IF;
  END IF;

  IF v_coupon.discount_type = 'percentage' THEN
    computed_discount := round((_order_amount * v_coupon.discount_value) / 100.0);
  ELSE
    computed_discount := v_coupon.discount_value;
  END IF;

  IF computed_discount > _order_amount THEN
    computed_discount := _order_amount;
  END IF;

  RETURN QUERY SELECT v_coupon.id, v_coupon.code, v_coupon.discount_type, v_coupon.discount_value, computed_discount;
END;
$function$;

-- Update place_order to enforce REVIEWDONE rule at order creation
CREATE OR REPLACE FUNCTION public.place_order(_items jsonb, _customer_name text, _customer_phone text, _customer_email text, _shipping_address text, _payment_method text, _notes text, _shipping_fee integer, _coupon_code text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_order_id uuid;
  v_item jsonb;
  v_product RECORD;
  v_qty integer;
  v_size text;
  v_color text;
  v_variant_key text;
  v_subtotal integer := 0;
  v_validated_items jsonb := '[]'::jsonb;
  v_coupon public.coupons%ROWTYPE;
  v_coupon_id uuid := NULL;
  v_discount integer := 0;
  v_total integer;
  v_shipping integer;
  v_has_variant_stock boolean;
  v_admin RECORD;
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

  FOR v_item IN SELECT * FROM jsonb_array_elements(_items) LOOP
    v_qty := COALESCE((v_item->>'quantity')::int, 0);
    v_size := COALESCE(v_item->>'size', '');
    v_color := COALESCE(v_item->>'color', '');

    IF v_qty <= 0 OR v_qty > 100 THEN
      RAISE EXCEPTION 'Invalid quantity';
    END IF;

    SELECT id, name, price, in_stock, size_stock, variant_stock
    INTO v_product
    FROM public.products
    WHERE id = (v_item->>'productId')::uuid;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Product not found';
    END IF;

    IF NOT v_product.in_stock THEN
      RAISE EXCEPTION 'Product out of stock: %', v_product.name;
    END IF;

    v_has_variant_stock := (v_product.variant_stock IS NOT NULL AND v_product.variant_stock <> '{}'::jsonb);

    IF v_has_variant_stock AND v_color <> '' AND v_size <> '' THEN
      v_variant_key := v_color || '|' || v_size;
      IF COALESCE((v_product.variant_stock->>v_variant_key)::int, 0) < v_qty THEN
        RAISE EXCEPTION 'Insufficient stock for % (% / %)', v_product.name, v_color, v_size;
      END IF;
    ELSIF v_size <> '' AND v_product.size_stock IS NOT NULL AND v_product.size_stock <> '{}'::jsonb THEN
      IF COALESCE((v_product.size_stock->>v_size)::int, 0) < v_qty THEN
        RAISE EXCEPTION 'Insufficient stock for % (size %)', v_product.name, v_size;
      END IF;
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

  v_shipping := GREATEST(0, COALESCE(_shipping_fee, 0));
  IF v_shipping > 10000 THEN
    v_shipping := 10000;
  END IF;

  IF _coupon_code IS NOT NULL AND length(trim(_coupon_code)) > 0 THEN
    SELECT *
    INTO v_coupon
    FROM public.coupons AS cpn
    WHERE upper(cpn.code) = upper(trim(_coupon_code))
      AND cpn.active = true
    LIMIT 1;

    IF FOUND
       AND (v_coupon.expires_at IS NULL OR v_coupon.expires_at >= now())
       AND (v_coupon.usage_limit IS NULL OR v_coupon.times_used < v_coupon.usage_limit)
       AND (v_coupon.min_order_amount = 0 OR v_subtotal >= v_coupon.min_order_amount)
       AND (upper(v_coupon.code) <> 'REVIEWDONE' OR public.is_reviewdone_eligible(v_user_id))
    THEN
      v_coupon_id := v_coupon.id;

      IF v_coupon.discount_type = 'percentage' THEN
        v_discount := round((v_subtotal * v_coupon.discount_value) / 100.0);
      ELSE
        v_discount := v_coupon.discount_value;
      END IF;

      IF v_discount > v_subtotal THEN
        v_discount := v_subtotal;
      END IF;
    ELSE
      v_discount := 0;
      v_coupon_id := NULL;
      _coupon_code := NULL;
    END IF;
  END IF;

  v_total := GREATEST(0, v_subtotal + v_shipping - v_discount);

  INSERT INTO public.orders (
    user_id, customer_name, customer_email, customer_phone, shipping_address,
    items, subtotal, shipping_fee, discount_amount, coupon_code, total, payment_method, notes
  ) VALUES (
    v_user_id, trim(_customer_name),
    NULLIF(trim(COALESCE(_customer_email, '')), ''),
    trim(_customer_phone), trim(_shipping_address),
    v_validated_items, v_subtotal, v_shipping, v_discount, _coupon_code, v_total, _payment_method,
    NULLIF(trim(COALESCE(_notes, '')), '')
  )
  RETURNING id INTO v_order_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(v_validated_items) LOOP
    v_size := v_item->>'size';
    v_color := v_item->>'color';
    v_qty := (v_item->>'quantity')::int;

    SELECT variant_stock INTO v_product.variant_stock
    FROM public.products WHERE id = (v_item->>'productId')::uuid;

    v_has_variant_stock := (v_product.variant_stock IS NOT NULL AND v_product.variant_stock <> '{}'::jsonb);

    IF v_has_variant_stock AND v_color <> '' AND v_size <> '' THEN
      v_variant_key := v_color || '|' || v_size;
      UPDATE public.products
      SET variant_stock = jsonb_set(
            COALESCE(variant_stock, '{}'::jsonb), ARRAY[v_variant_key],
            to_jsonb(GREATEST(0, COALESCE((variant_stock->>v_variant_key)::int, 0) - v_qty))
          ),
          updated_at = now()
      WHERE id = (v_item->>'productId')::uuid;
    ELSIF v_size <> '' THEN
      UPDATE public.products
      SET size_stock = jsonb_set(
            COALESCE(size_stock, '{}'::jsonb), ARRAY[v_size],
            to_jsonb(GREATEST(0, COALESCE((size_stock->>v_size)::int, 0) - v_qty))
          ),
          updated_at = now()
      WHERE id = (v_item->>'productId')::uuid;
    END IF;
  END LOOP;

  IF v_coupon_id IS NOT NULL THEN
    UPDATE public.coupons
    SET times_used = times_used + 1, updated_at = now()
    WHERE id = v_coupon_id;
  END IF;

  FOR v_admin IN
    SELECT user_id FROM public.user_roles WHERE role = 'admin'::app_role
  LOOP
    INSERT INTO public.notifications (user_id, type, title, message, link, metadata)
    VALUES (
      v_admin.user_id, 'admin_new_order', 'New order received',
      'Order #' || substr(v_order_id::text, 1, 8) || ' for ৳' || v_total,
      '/admin', jsonb_build_object('order_id', v_order_id, 'total', v_total)
    );
  END LOOP;

  RETURN v_order_id;
END;
$function$;

-- Fix the review-approved notification to say 5% (matches the coupon)
CREATE OR REPLACE FUNCTION public.notify_review_approved()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_product_name text;
  v_product_slug text;
BEGIN
  IF NEW.approved = true AND (OLD.approved IS DISTINCT FROM NEW.approved) AND NEW.user_id IS NOT NULL THEN
    SELECT name, slug INTO v_product_name, v_product_slug
      FROM public.products WHERE id = NEW.product_id;

    INSERT INTO public.notifications (user_id, type, title, message, link, metadata)
    VALUES (
      NEW.user_id,
      'review_approved_coupon',
      'Thank you! Here is your reward 🎁',
      'Your review on "' || COALESCE(v_product_name, 'our product') || '" is approved. Use code REVIEWDONE on your next order for 5% off! (Valid only on your 2nd order.)',
      '/shop',
      jsonb_build_object('review_id', NEW.id, 'product_id', NEW.product_id, 'coupon_code', 'REVIEWDONE')
    );
  END IF;
  RETURN NEW;
END;
$function$;
