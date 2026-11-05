
-- 1. Create REVIEWDONE coupon (idempotent)
INSERT INTO public.coupons (code, discount_type, discount_value, min_order_amount, active)
VALUES ('REVIEWDONE', 'percentage', 10, 0, true)
ON CONFLICT DO NOTHING;

-- Ensure unique code (in case duplicates)
-- (skip if constraint exists)

-- 2. Replace order status notification: send delivery + review-request when status='delivered'
CREATE OR REPLACE FUNCTION public.notify_order_status_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_item jsonb;
  v_product_id uuid;
  v_product RECORD;
BEGIN
  IF NEW.user_id IS NOT NULL AND NEW.status IS DISTINCT FROM OLD.status THEN
    -- Generic status notification
    INSERT INTO public.notifications (user_id, type, title, message, link, metadata)
    VALUES (
      NEW.user_id,
      'order_status',
      'Order ' || upper(NEW.status),
      'Your order #' || substr(NEW.id::text, 1, 8) || ' is now ' || NEW.status || '.',
      '/account?tab=orders',
      jsonb_build_object('order_id', NEW.id, 'status', NEW.status)
    );

    -- On delivery: send dedicated delivery success + review request
    IF NEW.status = 'delivered' THEN
      INSERT INTO public.notifications (user_id, type, title, message, link, metadata)
      VALUES (
        NEW.user_id,
        'delivery_success',
        'Delivery Successful 🎉',
        'Your order #' || substr(NEW.id::text, 1, 8) || ' has been delivered successfully. Thank you for shopping with Jhakkas!',
        '/account?tab=orders',
        jsonb_build_object('order_id', NEW.id)
      );

      -- Review request notification (one per product in order)
      FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(NEW.items, '[]'::jsonb)) LOOP
        BEGIN
          v_product_id := (v_item->>'productId')::uuid;
        EXCEPTION WHEN others THEN
          v_product_id := NULL;
        END;
        IF v_product_id IS NOT NULL THEN
          SELECT name, slug INTO v_product FROM public.products WHERE id = v_product_id;
          IF FOUND THEN
            INSERT INTO public.notifications (user_id, type, title, message, link, metadata)
            VALUES (
              NEW.user_id,
              'review_request',
              'Share your experience ✨',
              'How was "' || v_product.name || '"? Leave a review and earn a coupon for your next order!',
              '/product/' || v_product.slug,
              jsonb_build_object('order_id', NEW.id, 'product_id', v_product_id, 'reward', 'REVIEWDONE')
            );
          END IF;
        END IF;
      END LOOP;
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

-- 3. Trigger: when a review is approved (false -> true), notify customer with REVIEWDONE coupon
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
      'Your review on "' || COALESCE(v_product_name, 'our product') || '" is approved. Use code REVIEWDONE on your next order for 10% off!',
      '/shop',
      jsonb_build_object('review_id', NEW.id, 'product_id', NEW.product_id, 'coupon_code', 'REVIEWDONE')
    );
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_notify_review_approved ON public.product_reviews;
CREATE TRIGGER trg_notify_review_approved
AFTER UPDATE ON public.product_reviews
FOR EACH ROW
EXECUTE FUNCTION public.notify_review_approved();
