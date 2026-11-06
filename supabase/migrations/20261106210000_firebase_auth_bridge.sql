CREATE TABLE public.firebase_identities (
  firebase_uid TEXT PRIMARY KEY,
  user_id UUID NOT NULL,
  email TEXT,
  phone TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.firebase_identities ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.firebase_identities FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.firebase_identities TO service_role;

CREATE OR REPLACE FUNCTION public.resolve_firebase_identity(
  _firebase_uid TEXT,
  _email TEXT,
  _phone TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  _user_id UUID;
BEGIN
  IF _firebase_uid IS NULL OR length(_firebase_uid) < 1 OR length(_firebase_uid) > 128 THEN
    RAISE EXCEPTION 'Invalid Firebase identity';
  END IF;

  SELECT users.id
  INTO _user_id
  FROM auth.users AS users
  WHERE (_email IS NOT NULL AND lower(users.email) = lower(_email))
     OR (_phone IS NOT NULL AND users.phone = _phone)
  ORDER BY CASE WHEN _email IS NOT NULL AND lower(users.email) = lower(_email) THEN 0 ELSE 1 END
  LIMIT 1;

  INSERT INTO public.firebase_identities (firebase_uid, user_id, email, phone)
  VALUES (_firebase_uid, COALESCE(_user_id, gen_random_uuid()), _email, _phone)
  ON CONFLICT (firebase_uid) DO UPDATE
    SET email = COALESCE(EXCLUDED.email, public.firebase_identities.email),
        phone = COALESCE(EXCLUDED.phone, public.firebase_identities.phone),
        updated_at = now()
  RETURNING user_id INTO _user_id;

  RETURN _user_id;
END;
$$;

REVOKE ALL ON FUNCTION public.resolve_firebase_identity(TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.resolve_firebase_identity(TEXT, TEXT, TEXT) TO service_role;

CREATE TABLE public.firebase_phone_passwords (
  firebase_uid TEXT PRIMARY KEY,
  phone TEXT NOT NULL UNIQUE,
  password_salt TEXT NOT NULL,
  password_hash TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.firebase_phone_passwords ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.firebase_phone_passwords FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.firebase_phone_passwords TO service_role;

CREATE TABLE public.firebase_phone_login_attempts (
  phone_hash TEXT NOT NULL,
  ip_hash TEXT NOT NULL,
  window_started_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  attempts INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (phone_hash, ip_hash)
);

ALTER TABLE public.firebase_phone_login_attempts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.firebase_phone_login_attempts FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.firebase_phone_login_attempts TO service_role;

CREATE OR REPLACE FUNCTION public.consume_firebase_phone_login_attempt(
  _phone_hash TEXT,
  _ip_hash TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  _attempts INTEGER;
BEGIN
  INSERT INTO public.firebase_phone_login_attempts AS login_attempt (
    phone_hash,
    ip_hash,
    window_started_at,
    attempts
  )
  VALUES (_phone_hash, _ip_hash, now(), 1)
  ON CONFLICT (phone_hash, ip_hash) DO UPDATE
    SET window_started_at = CASE
          WHEN login_attempt.window_started_at < now() - interval '15 minutes' THEN now()
          ELSE login_attempt.window_started_at
        END,
        attempts = CASE
          WHEN login_attempt.window_started_at < now() - interval '15 minutes' THEN 1
          ELSE login_attempt.attempts + 1
        END
  RETURNING login_attempt.attempts INTO _attempts;

  RETURN _attempts <= 5;
END;
$$;

REVOKE ALL ON FUNCTION public.consume_firebase_phone_login_attempt(TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.consume_firebase_phone_login_attempt(TEXT, TEXT) TO service_role;

ALTER TABLE public.profiles
  DROP CONSTRAINT IF EXISTS profiles_user_id_fkey;

ALTER TABLE public.user_roles
  DROP CONSTRAINT IF EXISTS user_roles_user_id_fkey;

ALTER TABLE public.orders
  DROP CONSTRAINT IF EXISTS orders_user_id_fkey;
