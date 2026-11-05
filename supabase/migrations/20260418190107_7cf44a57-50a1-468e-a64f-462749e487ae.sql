-- =============================================
-- 1. NOTIFICATIONS TABLE
-- =============================================
CREATE TABLE public.notifications (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL,
  type TEXT NOT NULL, -- 'order_status', 'review_reply', 'flash_sale', 'new_product', 'admin_new_order'
  title TEXT NOT NULL,
  message TEXT NOT NULL,
  link TEXT,
  read BOOLEAN NOT NULL DEFAULT false,
  metadata JSONB DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_notifications_user_unread ON public.notifications (user_id, read, created_at DESC);

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users view own notifications"
  ON public.notifications FOR SELECT
  USING (auth.uid() = user_id);

CREATE POLICY "Users update own notifications"
  ON public.notifications FOR UPDATE
  USING (auth.uid() = user_id);

CREATE POLICY "Users delete own notifications"
  ON public.notifications FOR DELETE
  USING (auth.uid() = user_id);

CREATE POLICY "Admins manage all notifications"
  ON public.notifications FOR ALL
  USING (has_role(auth.uid(), 'admin'::app_role));

-- =============================================
-- 2. REVIEW REPLIES
-- =============================================
CREATE TABLE public.review_replies (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  review_id UUID NOT NULL REFERENCES public.product_reviews(id) ON DELETE CASCADE,
  admin_user_id UUID NOT NULL,
  reply TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_review_replies_review ON public.review_replies (review_id);

ALTER TABLE public.review_replies ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Anyone can view replies"
  ON public.review_replies FOR SELECT
  USING (true);

CREATE POLICY "Admins create replies"
  ON public.review_replies FOR INSERT
  WITH CHECK (has_role(auth.uid(), 'admin'::app_role));

CREATE POLICY "Admins update replies"
  ON public.review_replies FOR UPDATE
  USING (has_role(auth.uid(), 'admin'::app_role));

CREATE POLICY "Admins delete replies"
  ON public.review_replies FOR DELETE
  USING (has_role(auth.uid(), 'admin'::app_role));

CREATE TRIGGER update_review_replies_updated_at
  BEFORE UPDATE ON public.review_replies
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- =============================================
-- 3. FLASH SALES
-- =============================================
CREATE TABLE public.flash_sales (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  description TEXT DEFAULT '',
  banner_text TEXT DEFAULT '',
  starts_at TIMESTAMPTZ NOT NULL,
  ends_at TIMESTAMPTZ NOT NULL,
  active BOOLEAN NOT NULL DEFAULT true,
  show_global_banner BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.flash_sales ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Anyone view flash sales"
  ON public.flash_sales FOR SELECT
  USING (true);

CREATE POLICY "Admins manage flash sales"
  ON public.flash_sales FOR ALL
  USING (has_role(auth.uid(), 'admin'::app_role));

CREATE TRIGGER update_flash_sales_updated_at
  BEFORE UPDATE ON public.flash_sales
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- =============================================
-- 4. FLASH SALE PRODUCTS (link table)
-- =============================================
CREATE TABLE public.flash_sale_products (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  flash_sale_id UUID NOT NULL REFERENCES public.flash_sales(id) ON DELETE CASCADE,
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  sale_price INTEGER NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (flash_sale_id, product_id)
);

CREATE INDEX idx_flash_sale_products_product ON public.flash_sale_products (product_id);

ALTER TABLE public.flash_sale_products ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Anyone view flash sale products"
  ON public.flash_sale_products FOR SELECT
  USING (true);

CREATE POLICY "Admins manage flash sale products"
  ON public.flash_sale_products FOR ALL
  USING (has_role(auth.uid(), 'admin'::app_role));

-- =============================================
-- 5. TRIGGER: notify user when order status changes
-- =============================================
CREATE OR REPLACE FUNCTION public.notify_order_status_change()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.user_id IS NOT NULL AND NEW.status IS DISTINCT FROM OLD.status THEN
    INSERT INTO public.notifications (user_id, type, title, message, link, metadata)
    VALUES (
      NEW.user_id,
      'order_status',
      'Order ' || upper(NEW.status),
      'Your order #' || substr(NEW.id::text, 1, 8) || ' is now ' || NEW.status || '.',
      '/account?tab=orders',
      jsonb_build_object('order_id', NEW.id, 'status', NEW.status)
    );
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_notify_order_status
  AFTER UPDATE ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.notify_order_status_change();

-- =============================================
-- 6. TRIGGER: notify reviewer when admin replies
-- =============================================
CREATE OR REPLACE FUNCTION public.notify_review_reply()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_review RECORD;
  v_product_name TEXT;
BEGIN
  SELECT pr.user_id, pr.product_id, p.name AS product_name, p.slug AS product_slug
    INTO v_review
    FROM public.product_reviews pr
    JOIN public.products p ON p.id = pr.product_id
   WHERE pr.id = NEW.review_id;

  IF v_review.user_id IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, type, title, message, link, metadata)
    VALUES (
      v_review.user_id,
      'review_reply',
      'Admin replied to your review',
      'Your review on "' || v_review.product_name || '" got a reply.',
      '/product/' || v_review.product_slug,
      jsonb_build_object('review_id', NEW.review_id, 'product_id', v_review.product_id)
    );
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_notify_review_reply
  AFTER INSERT ON public.review_replies
  FOR EACH ROW EXECUTE FUNCTION public.notify_review_reply();

-- =============================================
-- 7. UPDATE place_order to notify admins of new orders
-- =============================================
CREATE OR REPLACE FUNCTION public.place_order(
  _items jsonb, _customer_name text, _customer_phone text,
  _customer_email text, _shipping_address text, _payment_method text,
  _notes text, _shipping_fee integer, _coupon_code text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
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
  v_coupon RECORD;
  v_discount integer := 0;
  v_total integer;
  v_shipping integer;
  v_has_variant_stock boolean;
  v_admin RECORD;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  IF _items IS NULL OR jsonb_array_length(_items) = 0 THEN RAISE EXCEPTION 'Cart is empty'; END IF;
  IF jsonb_array_length(_items) > 100 THEN RAISE EXCEPTION 'Too many items'; END IF;
  IF _customer_name IS NULL OR length(trim(_customer_name)) = 0
     OR _customer_phone IS NULL OR length(trim(_customer_phone)) = 0
     OR _shipping_address IS NULL OR length(trim(_shipping_address)) = 0
  THEN RAISE EXCEPTION 'Missing required fields'; END IF;
  IF _payment_method NOT IN ('cod', 'bkash', 'nagad') THEN RAISE EXCEPTION 'Invalid payment method'; END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(_items) LOOP
    v_qty := COALESCE((v_item->>'quantity')::int, 0);
    v_size := COALESCE(v_item->>'size', '');
    v_color := COALESCE(v_item->>'color', '');
    IF v_qty <= 0 OR v_qty > 100 THEN RAISE EXCEPTION 'Invalid quantity'; END IF;

    SELECT id, name, price, in_stock, size_stock, variant_stock INTO v_product
      FROM public.products WHERE id = (v_item->>'productId')::uuid;
    IF NOT FOUND THEN RAISE EXCEPTION 'Product not found'; END IF;
    IF NOT v_product.in_stock THEN RAISE EXCEPTION 'Product out of stock: %', v_product.name; END IF;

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
      'productId', v_product.id, 'name', v_product.name, 'price', v_product.price,
      'size', v_size, 'color', v_color, 'quantity', v_qty
    );
  END LOOP;

  v_shipping := GREATEST(0, COALESCE(_shipping_fee, 0));
  IF v_shipping > 10000 THEN v_shipping := 10000; END IF;

  IF _coupon_code IS NOT NULL AND length(trim(_coupon_code)) > 0 THEN
    SELECT * INTO v_coupon FROM public.coupons
     WHERE upper(code) = upper(trim(_coupon_code)) AND active = true LIMIT 1;
    IF FOUND
       AND (v_coupon.expires_at IS NULL OR v_coupon.expires_at >= now())
       AND (v_coupon.usage_limit IS NULL OR v_coupon.times_used < v_coupon.usage_limit)
       AND (v_coupon.min_order_amount = 0 OR v_subtotal >= v_coupon.min_order_amount)
    THEN
      IF v_coupon.discount_type = 'percentage' THEN
        v_discount := round((v_subtotal * v_coupon.discount_value) / 100.0);
      ELSE v_discount := v_coupon.discount_value; END IF;
      IF v_discount > v_subtotal THEN v_discount := v_subtotal; END IF;
    ELSE v_discount := 0; _coupon_code := NULL; END IF;
  END IF;

  v_total := GREATEST(0, v_subtotal + v_shipping - v_discount);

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

  -- Decrement stock
  FOR v_item IN SELECT * FROM jsonb_array_elements(v_validated_items) LOOP
    v_size := v_item->>'size'; v_color := v_item->>'color'; v_qty := (v_item->>'quantity')::int;
    SELECT variant_stock INTO v_product.variant_stock FROM public.products WHERE id = (v_item->>'productId')::uuid;
    v_has_variant_stock := (v_product.variant_stock IS NOT NULL AND v_product.variant_stock <> '{}'::jsonb);
    IF v_has_variant_stock AND v_color <> '' AND v_size <> '' THEN
      v_variant_key := v_color || '|' || v_size;
      UPDATE public.products
         SET variant_stock = jsonb_set(
               COALESCE(variant_stock, '{}'::jsonb), ARRAY[v_variant_key],
               to_jsonb(GREATEST(0, COALESCE((variant_stock->>v_variant_key)::int, 0) - v_qty))
             ), updated_at = now()
       WHERE id = (v_item->>'productId')::uuid;
    ELSIF v_size <> '' THEN
      UPDATE public.products
         SET size_stock = jsonb_set(
               COALESCE(size_stock, '{}'::jsonb), ARRAY[v_size],
               to_jsonb(GREATEST(0, COALESCE((size_stock->>v_size)::int, 0) - v_qty))
             ), updated_at = now()
       WHERE id = (v_item->>'productId')::uuid;
    END IF;
  END LOOP;

  IF _coupon_code IS NOT NULL AND v_coupon.id IS NOT NULL THEN
    UPDATE public.coupons SET times_used = times_used + 1, updated_at = now() WHERE id = v_coupon.id;
  END IF;

  -- Notify all admins about new order
  FOR v_admin IN SELECT user_id FROM public.user_roles WHERE role = 'admin'::app_role LOOP
    INSERT INTO public.notifications (user_id, type, title, message, link, metadata)
    VALUES (
      v_admin.user_id,
      'admin_new_order',
      'New order received',
      'Order #' || substr(v_order_id::text, 1, 8) || ' for ৳' || v_total,
      '/admin',
      jsonb_build_object('order_id', v_order_id, 'total', v_total)
    );
  END LOOP;

  RETURN v_order_id;
END;
$$;

-- =============================================
-- 8. RPC: broadcast notification to all users (admin only)
-- =============================================
CREATE OR REPLACE FUNCTION public.broadcast_notification(
  _type text, _title text, _message text, _link text
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_count integer;
BEGIN
  IF NOT has_role(auth.uid(), 'admin'::app_role) THEN
    RAISE EXCEPTION 'Admin access required';
  END IF;
  INSERT INTO public.notifications (user_id, type, title, message, link)
  SELECT DISTINCT user_id, _type, _title, _message, _link
  FROM public.profiles;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;