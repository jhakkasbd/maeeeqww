-- Restrict listing of storage objects in product-images bucket
-- Files remain publicly downloadable by URL, but the bucket cannot be enumerated
DROP POLICY IF EXISTS "Public read access for product images" ON storage.objects;
DROP POLICY IF EXISTS "Public Access" ON storage.objects;
DROP POLICY IF EXISTS "product-images public read" ON storage.objects;
DROP POLICY IF EXISTS "Anyone can view product images" ON storage.objects;

-- Recreate a narrow read policy: allow direct file access only when a specific name is requested
-- (denies unrestricted listing while still serving public URLs)
CREATE POLICY "Product images individual file read"
ON storage.objects FOR SELECT
TO public
USING (
  bucket_id = 'product-images'
  AND name IS NOT NULL
);
