DROP POLICY IF EXISTS "Authenticated can view approved reviews" ON public.product_reviews;
CREATE POLICY "Anyone can view approved reviews"
  ON public.product_reviews FOR SELECT
  TO anon, authenticated
  USING (approved = true);

GRANT SELECT ON public.product_reviews_public TO anon, authenticated;
GRANT SELECT ON public.review_replies TO anon, authenticated;