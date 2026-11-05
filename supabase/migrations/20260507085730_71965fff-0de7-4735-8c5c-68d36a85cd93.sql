CREATE OR REPLACE VIEW public.product_reviews_public WITH (security_invoker=on) AS
SELECT id, product_id, rating, title, comment,
  CASE WHEN customer_name IS NULL OR length(trim(customer_name)) = 0
    THEN 'Customer'::text ELSE trim(customer_name) END AS customer_name,
  created_at
FROM public.product_reviews
WHERE approved = true;