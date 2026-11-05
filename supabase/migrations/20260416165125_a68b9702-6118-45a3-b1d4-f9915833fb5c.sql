
-- Products table for admin-managed clothing products
CREATE TABLE public.products (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  slug TEXT NOT NULL UNIQUE,
  description TEXT NOT NULL DEFAULT '',
  price INTEGER NOT NULL DEFAULT 0,
  original_price INTEGER,
  category TEXT NOT NULL DEFAULT 'men',
  sizes TEXT[] NOT NULL DEFAULT '{}',
  colors TEXT[] NOT NULL DEFAULT '{}',
  image_url TEXT,
  images TEXT[] NOT NULL DEFAULT '{}',
  badge TEXT,
  in_stock BOOLEAN NOT NULL DEFAULT true,
  featured BOOLEAN NOT NULL DEFAULT false,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Enable RLS
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;

-- Everyone can view products
CREATE POLICY "Products are viewable by everyone"
ON public.products FOR SELECT
USING (true);

-- Only admins can manage products
CREATE POLICY "Admins can insert products"
ON public.products FOR INSERT
WITH CHECK (public.has_role(auth.uid(), 'admin'));

CREATE POLICY "Admins can update products"
ON public.products FOR UPDATE
USING (public.has_role(auth.uid(), 'admin'));

CREATE POLICY "Admins can delete products"
ON public.products FOR DELETE
USING (public.has_role(auth.uid(), 'admin'));

-- Orders table
CREATE TABLE public.orders (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  customer_name TEXT NOT NULL,
  customer_email TEXT,
  customer_phone TEXT NOT NULL,
  shipping_address TEXT NOT NULL,
  items JSONB NOT NULL DEFAULT '[]',
  subtotal INTEGER NOT NULL DEFAULT 0,
  shipping_fee INTEGER NOT NULL DEFAULT 0,
  total INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'pending',
  payment_method TEXT NOT NULL DEFAULT 'cod',
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;

-- Users can view their own orders
CREATE POLICY "Users can view own orders"
ON public.orders FOR SELECT
USING (auth.uid() = user_id);

-- Admins can view all orders
CREATE POLICY "Admins can view all orders"
ON public.orders FOR SELECT
USING (public.has_role(auth.uid(), 'admin'));

-- Anyone can create orders (guest checkout)
CREATE POLICY "Anyone can create orders"
ON public.orders FOR INSERT
WITH CHECK (true);

-- Admins can update orders
CREATE POLICY "Admins can update orders"
ON public.orders FOR UPDATE
USING (public.has_role(auth.uid(), 'admin'));

-- Admins can delete orders
CREATE POLICY "Admins can delete orders"
ON public.orders FOR DELETE
USING (public.has_role(auth.uid(), 'admin'));

-- Site settings table for admin-managed content
CREATE TABLE public.site_settings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  key TEXT NOT NULL UNIQUE,
  value JSONB NOT NULL DEFAULT '{}',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.site_settings ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Settings viewable by everyone"
ON public.site_settings FOR SELECT
USING (true);

CREATE POLICY "Admins can manage settings"
ON public.site_settings FOR ALL
USING (public.has_role(auth.uid(), 'admin'));

-- Trigger for updated_at on products
CREATE TRIGGER update_products_updated_at
BEFORE UPDATE ON public.products
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

-- Trigger for updated_at on orders
CREATE TRIGGER update_orders_updated_at
BEFORE UPDATE ON public.orders
FOR EACH ROW
EXECUTE FUNCTION public.update_updated_at_column();

-- Insert default products from static data
INSERT INTO public.products (name, slug, description, price, category, sizes, colors, image_url, badge, in_stock, featured) VALUES
('Noir Overcoat', 'noir-overcoat', 'A masterfully tailored overcoat in premium wool blend. Clean lines and impeccable construction define this wardrobe essential.', 12990, 'men', ARRAY['S','M','L','XL'], ARRAY['Black'], '', 'Best Seller', true, true),
('Sand Linen Shirt', 'sand-linen-shirt', 'Pure linen shirt in a warm sand tone. Relaxed yet refined, perfect for the modern gentleman.', 4990, 'men', ARRAY['S','M','L','XL'], ARRAY['Beige','White'], '', NULL, true, true),
('Slim Tailored Trousers', 'slim-tailored-trousers', 'Precision-cut slim trousers in premium Italian fabric. A foundation piece for any refined wardrobe.', 7490, 'men', ARRAY['S','M','L','XL'], ARRAY['Black','Navy'], '', NULL, true, true),
('Silk Blouse Champagne', 'silk-blouse-champagne', 'Luxurious silk blouse with a soft drape and delicate buttons. Effortless elegance for day or evening.', 6990, 'women', ARRAY['XS','S','M','L'], ARRAY['Champagne','Ivory'], '', 'New', true, true),
('Navy Structured Blazer', 'navy-structured-blazer', 'A statement blazer with structured shoulders and a tailored silhouette. Crafted for those who lead.', 15990, 'men', ARRAY['S','M','L','XL'], ARRAY['Navy'], '', 'Limited Edition', true, true),
('Noir Evening Dress', 'noir-evening-dress', 'A captivating evening dress with flowing chiffon and a plunging neckline. Designed to turn heads.', 18990, 'women', ARRAY['XS','S','M','L'], ARRAY['Black'], '', 'Jhakkas Drop', true, true);

-- Insert marquee text setting
INSERT INTO public.site_settings (key, value) VALUES
('marquee_text', '"✦ FREE SHIPPING ON ORDERS OVER ৳5,000 ✦ NEW ARRIVALS EVERY WEEK ✦ PREMIUM QUALITY GUARANTEED ✦ FREE SHIPPING ON ORDERS OVER ৳5,000 ✦ NEW ARRIVALS EVERY WEEK ✦ PREMIUM QUALITY GUARANTEED"');
