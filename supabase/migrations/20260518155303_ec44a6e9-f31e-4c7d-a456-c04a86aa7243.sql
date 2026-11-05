-- Grant owner role to founder & make sure they keep admin
INSERT INTO public.user_roles (user_id, role)
SELECT user_id, 'owner'::public.app_role
FROM public.profiles
WHERE email = 'samyalhassan807@gmail.com'
ON CONFLICT DO NOTHING;

INSERT INTO public.user_roles (user_id, role)
SELECT user_id, 'admin'::public.app_role
FROM public.profiles
WHERE email = 'samyalhassan807@gmail.com'
ON CONFLICT DO NOTHING;

-- Update has_role: owner implicitly satisfies admin & moderator checks
CREATE OR REPLACE FUNCTION public.has_role(_user_id uuid, _role public.app_role)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id
      AND (
        role = _role
        OR (role = 'owner'::public.app_role AND _role IN ('admin'::public.app_role, 'moderator'::public.app_role))
      )
  )
$$;

-- Update is_staff to include owner
CREATE OR REPLACE FUNCTION public.is_staff(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id
      AND role IN ('admin'::public.app_role, 'moderator'::public.app_role, 'owner'::public.app_role)
  )
$$;

-- Trigger: protect any role row belonging to an owner from being deleted,
-- and prevent anyone from removing the 'owner' role itself.
CREATE OR REPLACE FUNCTION public.protect_owner_roles()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  IF OLD.role = 'owner'::public.app_role THEN
    RAISE EXCEPTION 'Owner role cannot be removed';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = OLD.user_id AND role = 'owner'::public.app_role
  ) THEN
    RAISE EXCEPTION 'Cannot remove roles from the Owner account';
  END IF;
  RETURN OLD;
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_owner_roles ON public.user_roles;
CREATE TRIGGER trg_protect_owner_roles
BEFORE DELETE ON public.user_roles
FOR EACH ROW EXECUTE FUNCTION public.protect_owner_roles();

-- Only existing owners can assign the owner role (prevents privilege escalation)
CREATE OR REPLACE FUNCTION public.protect_owner_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  IF NEW.role = 'owner'::public.app_role THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.user_roles
      WHERE user_id = auth.uid() AND role = 'owner'::public.app_role
    ) THEN
      RAISE EXCEPTION 'Only an Owner can grant the Owner role';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_owner_insert ON public.user_roles;
CREATE TRIGGER trg_protect_owner_insert
BEFORE INSERT ON public.user_roles
FOR EACH ROW EXECUTE FUNCTION public.protect_owner_insert();
