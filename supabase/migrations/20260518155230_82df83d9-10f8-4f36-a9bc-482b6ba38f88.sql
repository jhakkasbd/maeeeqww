-- Add owner role and protect the founder account
ALTER TYPE public.app_role ADD VALUE IF NOT EXISTS 'owner';
