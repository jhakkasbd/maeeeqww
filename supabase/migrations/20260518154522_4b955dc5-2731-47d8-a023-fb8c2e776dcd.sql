
-- 1) Add email column to profiles and backfill from auth.users
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS email text;

UPDATE public.profiles p
SET email = u.email
FROM auth.users u
WHERE p.user_id = u.id AND (p.email IS NULL OR p.email = '');

CREATE INDEX IF NOT EXISTS idx_profiles_email ON public.profiles (lower(email));

-- 2) Update handle_new_user to also store email
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  INSERT INTO public.profiles (user_id, full_name, email)
  VALUES (NEW.id, NEW.raw_user_meta_data->>'full_name', NEW.email);
  RETURN NEW;
END;
$function$;

-- 3) Helper: is_staff (admin OR moderator)
CREATE OR REPLACE FUNCTION public.is_staff(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id AND role IN ('admin'::app_role, 'moderator'::app_role)
  )
$$;

-- 4) Allow staff (admin OR moderator) to access core operational tables
-- ORDERS: view + update
CREATE POLICY "Staff can view all orders"
ON public.orders FOR SELECT
USING (public.is_staff(auth.uid()));

CREATE POLICY "Staff can update orders"
ON public.orders FOR UPDATE
USING (public.is_staff(auth.uid()));

-- CHAT SESSIONS: view + update
CREATE POLICY "Staff view all sessions"
ON public.chat_sessions FOR SELECT
USING (public.is_staff(auth.uid()));

CREATE POLICY "Staff update sessions"
ON public.chat_sessions FOR UPDATE
USING (public.is_staff(auth.uid()));

-- CHAT MESSAGES: view + insert (as admin role tag for the customer-facing UI)
CREATE POLICY "Staff view all messages"
ON public.chat_messages FOR SELECT
USING (public.is_staff(auth.uid()));

CREATE POLICY "Staff insert messages"
ON public.chat_messages FOR INSERT
WITH CHECK (
  public.is_staff(auth.uid())
  AND sender_role = 'admin'
  AND auth.uid() = sender_user_id
  AND EXISTS (
    SELECT 1 FROM public.chat_sessions s
    WHERE s.id = chat_messages.session_id AND s.status = 'open'
  )
);

-- PRODUCT REVIEWS: moderator can manage
CREATE POLICY "Staff can manage all reviews"
ON public.product_reviews FOR ALL
USING (public.is_staff(auth.uid()))
WITH CHECK (public.is_staff(auth.uid()));

-- REVIEW REPLIES: moderator can manage
CREATE POLICY "Staff create review replies"
ON public.review_replies FOR INSERT
WITH CHECK (public.is_staff(auth.uid()));

CREATE POLICY "Staff update review replies"
ON public.review_replies FOR UPDATE
USING (public.is_staff(auth.uid()));

CREATE POLICY "Staff delete review replies"
ON public.review_replies FOR DELETE
USING (public.is_staff(auth.uid()));

-- PROFILES: staff can view all (needed for customers tab + support context)
CREATE POLICY "Staff view all profiles"
ON public.profiles FOR SELECT
USING (public.is_staff(auth.uid()));

-- NOTIFICATIONS: staff can read all (so they receive admin_new_order etc — already via user_id, this is just supplementary)
-- (skipped; users already see own notifications)
