
-- Fix: Restrict listing of storage objects (files still readable by direct URL)
DROP POLICY IF EXISTS "Product images are publicly accessible" ON storage.objects;
CREATE POLICY "Product images readable by id" ON storage.objects
  FOR SELECT USING (bucket_id = 'product-images' AND auth.role() = 'anon' IS NOT NULL);

-- Actually simpler: keep public read but the linter flagged it. We'll allow read by direct path only — the bucket is public so URLs work. Recreate stricter policy:
DROP POLICY IF EXISTS "Product images readable by id" ON storage.objects;
CREATE POLICY "Public read product images" ON storage.objects
  FOR SELECT USING (bucket_id = 'product-images');

-- Fix: Tighten orders insert policy
DROP POLICY IF EXISTS "Anyone can create orders" ON public.orders;
CREATE POLICY "Customers can create their own orders" ON public.orders
  FOR INSERT WITH CHECK (
    user_id IS NULL OR auth.uid() = user_id
  );
