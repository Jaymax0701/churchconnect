-- ChurchConnect local PostgreSQL 17 test baseline
-- Purpose: disposable local test harness for authorization and family workflow review.
-- Source: owner-supplied live schema inventory and function definitions captured 2026-12-21.
-- IMPORTANT:
--   * This is NOT a complete Supabase Auth installation.
--   * This is NOT a production migration and must never be run against Supabase.
--   * Run only against the local Docker database: churchconnect_test.
--   * This script creates schema objects; it does not insert production data.
--   * It intentionally omits signup-trigger dependencies and unrelated application tables.
--   * Run in a fresh local test database. It refuses to overwrite existing core objects.

BEGIN;

CREATE SCHEMA IF NOT EXISTS auth;

-- Minimal Supabase-style database roles required by the RLS policies below.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'CREATE ROLE anon NOLOGIN';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    EXECUTE 'CREATE ROLE authenticated NOLOGIN';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
    EXECUTE 'CREATE ROLE service_role NOLOGIN BYPASSRLS';
  END IF;
END;
$$;

DO $$
BEGIN
  IF to_regclass('auth.users') IS NOT NULL
     OR to_regclass('public.people') IS NOT NULL
     OR to_regclass('public.profiles') IS NOT NULL
     OR to_regclass('public.families') IS NOT NULL
     OR to_regclass('public.family_members') IS NOT NULL
     OR to_regclass('public.roles') IS NOT NULL
     OR to_regclass('public.user_roles') IS NOT NULL THEN
    RAISE EXCEPTION 'ChurchConnect baseline stopped: one or more core tables already exist. Inspect the local database; do not drop or overwrite objects.';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION auth.uid()
RETURNS uuid
LANGUAGE sql
STABLE
AS $$
  SELECT NULLIF(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;

CREATE TABLE auth.users (
  instance_id uuid,
  id uuid PRIMARY KEY,
  aud varchar,
  role varchar,
  email varchar,
  encrypted_password varchar,
  email_confirmed_at timestamptz,
  invited_at timestamptz,
  confirmation_token varchar,
  confirmation_sent_at timestamptz,
  recovery_token varchar,
  recovery_sent_at timestamptz,
  email_change_token_new varchar,
  email_change varchar,
  email_change_sent_at timestamptz,
  last_sign_in_at timestamptz,
  raw_app_meta_data jsonb,
  raw_user_meta_data jsonb,
  is_super_admin boolean,
  created_at timestamptz,
  updated_at timestamptz,
  phone text DEFAULT NULL::varchar,
  phone_confirmed_at timestamptz,
  phone_change text DEFAULT ''::varchar,
  phone_change_token varchar DEFAULT ''::varchar,
  phone_change_sent_at timestamptz,
  confirmed_at timestamptz,
  email_change_token_current varchar DEFAULT ''::varchar,
  email_change_confirm_status smallint DEFAULT 0,
  banned_until timestamptz,
  reauthentication_token varchar DEFAULT ''::varchar,
  reauthentication_sent_at timestamptz,
  is_sso_user boolean NOT NULL DEFAULT false,
  deleted_at timestamptz,
  is_anonymous boolean NOT NULL DEFAULT false,
  CONSTRAINT users_email_change_confirm_status_check
    CHECK (email_change_confirm_status >= 0 AND email_change_confirm_status <= 2),
  CONSTRAINT users_phone_key UNIQUE (phone)
);

CREATE UNIQUE INDEX users_email_partial_key ON auth.users(email) WHERE is_sso_user = false;
CREATE INDEX idx_users_email ON auth.users(email);
CREATE INDEX idx_users_created_at_desc ON auth.users(created_at DESC);
CREATE INDEX idx_users_last_sign_in_at_desc ON auth.users(last_sign_in_at DESC);

CREATE TABLE public.people (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  auth_user_id uuid UNIQUE REFERENCES auth.users(id) ON DELETE SET NULL,
  full_name text,
  date_of_birth date,
  minor_review_status text NOT NULL DEFAULT 'not_required'
    CHECK (minor_review_status IN ('not_required','pending_review','cleared','rejected')),
  minor_reviewed_at timestamptz,
  minor_reviewed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_by_auth_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.profiles (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  full_name text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  is_approved boolean NOT NULL DEFAULT false,
  approved_at timestamptz,
  approved_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  secondary_email text,
  secondary_email_verified_at timestamptz,
  person_id uuid NOT NULL UNIQUE REFERENCES public.people(id) ON DELETE RESTRICT
);

CREATE UNIQUE INDEX profiles_secondary_email_lower_unique
  ON public.profiles (lower(secondary_email))
  WHERE secondary_email IS NOT NULL;

CREATE TABLE public.families (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  family_name text NOT NULL
    CHECK (length(btrim(family_name)) >= 1 AND length(btrim(family_name)) <= 160),
  household_address text,
  shared_contact_phone text,
  created_by_person_id uuid NOT NULL REFERENCES public.people(id) ON DELETE RESTRICT,
  created_by_auth_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.family_members (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  family_id uuid NOT NULL REFERENCES public.families(id) ON DELETE CASCADE,
  person_id uuid NOT NULL REFERENCES public.people(id) ON DELETE RESTRICT,
  relationship_group text NOT NULL
    CHECK (relationship_group IN ('immediate','extended')),
  relationship_to_leader text NOT NULL
    CHECK (relationship_to_leader IN (
      'family_leader','spouse','father','mother','son','daughter',
      'grandfather','grandmother','grandson','granddaughter','brother','sister',
      'uncle','aunt','nephew','niece','cousin','father_in_law','mother_in_law',
      'son_in_law','daughter_in_law','brother_in_law','sister_in_law',
      'guardian','ward','other_relative','other_household_member'
    )),
  relationship_description text,
  is_primary_leader boolean NOT NULL DEFAULT false,
  status text NOT NULL DEFAULT 'active'
    CHECK (status IN ('pending','active','rejected','removed')),
  added_by_auth_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  joined_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT family_members_family_person_unique UNIQUE (family_id, person_id),
  CONSTRAINT family_leader_relationship_consistent CHECK (
    (is_primary_leader AND relationship_to_leader = 'family_leader' AND relationship_group = 'immediate')
    OR (NOT is_primary_leader AND relationship_to_leader <> 'family_leader')
  ),
  CONSTRAINT family_relationship_group_consistent CHECK (
    (relationship_group = 'immediate' AND relationship_to_leader IN
      ('family_leader','spouse','father','mother','son','daughter'))
    OR
    (relationship_group = 'extended' AND relationship_to_leader IN
      ('grandfather','grandmother','grandson','granddaughter','brother','sister',
       'uncle','aunt','nephew','niece','cousin','father_in_law','mother_in_law',
       'son_in_law','daughter_in_law','brother_in_law','sister_in_law',
       'guardian','ward','other_relative','other_household_member'))
  )
);

CREATE INDEX family_members_family_id_idx ON public.family_members(family_id);
CREATE INDEX family_members_person_id_idx ON public.family_members(person_id);

CREATE TABLE public.privacy_consent_records (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  person_id uuid NOT NULL REFERENCES public.people(id) ON DELETE RESTRICT,
  user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  recorded_by_auth_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  consent_actor_type text NOT NULL CHECK (consent_actor_type IN ('self','parent_guardian')),
  consenter_relationship text,
  guardian_authority_confirmed boolean NOT NULL DEFAULT false,
  consent_type text NOT NULL CHECK (consent_type IN ('privacy_processing','marketing')),
  policy_version text NOT NULL,
  consented boolean NOT NULL,
  notice_language text NOT NULL CHECK (notice_language IN ('en','ms')),
  source text NOT NULL DEFAULT 'signup',
  captured_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT privacy_consent_records_actor_consistency CHECK (
    (consent_actor_type = 'self' AND user_id IS NOT NULL
      AND recorded_by_auth_user_id = user_id
      AND consenter_relationship IS NULL AND guardian_authority_confirmed = false)
    OR
    (consent_actor_type = 'parent_guardian'
      AND consenter_relationship IS NOT NULL
      AND length(btrim(consenter_relationship)) > 0
      AND guardian_authority_confirmed = true)
  ),
  CONSTRAINT privacy_consent_records_unique_version
    UNIQUE (person_id, consent_type, policy_version)
);

CREATE TABLE public.ministries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  slug text NOT NULL UNIQUE,
  description text,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.modules (
  id text PRIMARY KEY,
  name text NOT NULL,
  description text,
  is_active boolean NOT NULL DEFAULT true
);

CREATE TABLE public.permissions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  module_id text NOT NULL REFERENCES public.modules(id) ON DELETE CASCADE,
  action text NOT NULL CHECK (action IN ('view','create','update','delete','manage','approve','assign')),
  scope text NOT NULL CHECK (scope IN ('global','assigned_ministry','self')),
  CONSTRAINT permissions_module_id_action_scope_key UNIQUE (module_id, action, scope)
);

CREATE TABLE public.roles (
  id text PRIMARY KEY,
  name text NOT NULL,
  description text,
  is_system boolean NOT NULL DEFAULT true
);

CREATE TABLE public.role_permissions (
  role_id text NOT NULL REFERENCES public.roles(id) ON DELETE CASCADE,
  permission_id uuid NOT NULL REFERENCES public.permissions(id) ON DELETE CASCADE,
  PRIMARY KEY (role_id, permission_id)
);

CREATE TABLE public.user_roles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  role_id text NOT NULL REFERENCES public.roles(id) ON DELETE CASCADE,
  scope_type text NOT NULL DEFAULT 'global'
    CHECK (scope_type IN ('global','ministry')),
  ministry_id uuid REFERENCES public.ministries(id) ON DELETE CASCADE,
  assigned_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT user_roles_check CHECK (
    (scope_type = 'global' AND ministry_id IS NULL)
    OR (scope_type = 'ministry' AND ministry_id IS NOT NULL)
  )
);

CREATE UNIQUE INDEX user_roles_unique_assignment
  ON public.user_roles (
    user_id, role_id, scope_type,
    COALESCE(ministry_id, '00000000-0000-0000-0000-000000000000'::uuid)
  );

CREATE OR REPLACE FUNCTION public.current_user_has_role(required_role text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles AS p
    JOIN public.user_roles AS ur ON ur.user_id = p.id
    WHERE p.id = (SELECT auth.uid())
      AND p.is_approved IS TRUE
      AND ur.role_id = required_role
      AND ur.scope_type = 'global'
      AND ur.ministry_id IS NULL
  );
$$;

CREATE OR REPLACE FUNCTION public.is_active_family_member(target_family_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles AS p
    JOIN public.family_members AS fm ON fm.person_id = p.person_id
    WHERE p.id = (SELECT auth.uid())
      AND p.is_approved IS TRUE
      AND fm.family_id = $1
      AND fm.status = 'active'
  );
$$;

CREATE OR REPLACE FUNCTION public.is_active_family_leader_of_person(target_person_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles AS p
    JOIN public.family_members AS leader ON leader.person_id = p.person_id
    JOIN public.family_members AS target ON target.family_id = leader.family_id
    WHERE p.id = (SELECT auth.uid())
      AND p.is_approved IS TRUE
      AND leader.is_primary_leader IS TRUE
      AND leader.status = 'active'
      AND target.person_id = $1
      AND target.status = 'active'
  );
$$;

CREATE OR REPLACE FUNCTION public.can_update_own_profile_name()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $$
  SELECT NOT EXISTS (
    SELECT 1
    FROM public.profiles AS p
    JOIN public.family_members AS fm ON fm.person_id = p.person_id
    WHERE p.id = (SELECT auth.uid())
      AND fm.status = 'active'
      AND fm.is_primary_leader = false
  );
$$;

CREATE OR REPLACE FUNCTION public.assert_another_active_global_superadmin(p_excluded_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
BEGIN
  PERFORM 1 FROM public.roles WHERE id = 'superadmin' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Superadmin protection failed: canonical role is missing.'
      USING ERRCODE = '23514';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.user_roles ur
    JOIN public.profiles p ON p.id = ur.user_id
    JOIN auth.users au ON au.id = ur.user_id
    WHERE ur.role_id = 'superadmin'
      AND ur.scope_type = 'global'
      AND ur.ministry_id IS NULL
      AND p.is_approved IS TRUE
      AND au.deleted_at IS NULL
      AND (au.banned_until IS NULL OR au.banned_until <= statement_timestamp())
      AND ur.user_id <> p_excluded_user_id
  ) THEN
    RAISE EXCEPTION 'Operation blocked: at least one other approved, active global Superadmin must remain.'
      USING ERRCODE = '23514';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.guard_last_global_superadmin_auth_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
BEGIN
  IF OLD.deleted_at IS NOT NULL
     OR (OLD.banned_until IS NOT NULL AND OLD.banned_until > statement_timestamp()) THEN
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE'
     AND NEW.deleted_at IS NULL
     AND (NEW.banned_until IS NULL OR NEW.banned_until <= statement_timestamp()) THEN
    RETURN NEW;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.profiles p
    JOIN public.user_roles ur ON ur.user_id = p.id
    WHERE p.id = OLD.id AND p.is_approved IS TRUE
      AND ur.role_id = 'superadmin' AND ur.scope_type = 'global'
      AND ur.ministry_id IS NULL
  ) THEN
    PERFORM public.assert_another_active_global_superadmin(OLD.id);
  END IF;

  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.guard_last_global_superadmin_profile()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
BEGIN
  IF OLD.is_approved IS NOT TRUE THEN
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE' AND NEW.is_approved IS TRUE THEN RETURN NEW; END IF;

  IF EXISTS (
    SELECT 1 FROM public.user_roles ur
    JOIN auth.users au ON au.id = ur.user_id
    WHERE ur.user_id = OLD.id AND ur.role_id = 'superadmin'
      AND ur.scope_type = 'global' AND ur.ministry_id IS NULL
      AND au.deleted_at IS NULL
      AND (au.banned_until IS NULL OR au.banned_until <= statement_timestamp())
  ) THEN
    PERFORM public.assert_another_active_global_superadmin(OLD.id);
  END IF;

  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.guard_last_global_superadmin_role()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
BEGIN
  IF OLD.role_id <> 'superadmin' OR OLD.scope_type <> 'global' OR OLD.ministry_id IS NOT NULL THEN
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE'
     AND NEW.user_id = OLD.user_id AND NEW.role_id = 'superadmin'
     AND NEW.scope_type = 'global' AND NEW.ministry_id IS NULL THEN
    RETURN NEW;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.profiles p
    JOIN auth.users au ON au.id = p.id
    WHERE p.id = OLD.user_id AND p.is_approved IS TRUE
      AND au.deleted_at IS NULL
      AND (au.banned_until IS NULL OR au.banned_until <= statement_timestamp())
  ) THEN
    PERFORM public.assert_another_active_global_superadmin(OLD.user_id);
  END IF;

  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.guard_canonical_superadmin_role()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
BEGIN
  IF OLD.id = 'superadmin' THEN
    IF TG_OP = 'DELETE' THEN
      RAISE EXCEPTION 'The canonical Superadmin system role cannot be deleted.'
        USING ERRCODE = '23514';
    END IF;
    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.name IS DISTINCT FROM OLD.name
       OR NEW.is_system IS DISTINCT FROM TRUE THEN
      RAISE EXCEPTION 'The canonical Superadmin system role cannot be renamed or converted into a non-system role.'
        USING ERRCODE = '23514';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER guard_last_global_superadmin_auth_user
BEFORE DELETE OR UPDATE OF deleted_at, banned_until ON auth.users
FOR EACH ROW EXECUTE FUNCTION public.guard_last_global_superadmin_auth_user();

CREATE TRIGGER guard_last_global_superadmin_profile
BEFORE DELETE OR UPDATE OF is_approved ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.guard_last_global_superadmin_profile();

CREATE TRIGGER guard_last_global_superadmin_role
BEFORE UPDATE OR DELETE ON public.user_roles
FOR EACH ROW EXECUTE FUNCTION public.guard_last_global_superadmin_role();

CREATE TRIGGER guard_canonical_superadmin_role
BEFORE UPDATE OR DELETE ON public.roles
FOR EACH ROW EXECUTE FUNCTION public.guard_canonical_superadmin_role();

ALTER TABLE public.people ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.privacy_consent_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.families ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.family_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ministries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.modules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.role_permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_roles ENABLE ROW LEVEL SECURITY;

CREATE POLICY profiles_select_own ON public.profiles
FOR SELECT TO authenticated
USING ((SELECT auth.uid()) IS NOT NULL AND id = (SELECT auth.uid()));

CREATE POLICY profiles_update_own_name ON public.profiles
FOR UPDATE TO authenticated
USING (id = (SELECT auth.uid()) AND public.can_update_own_profile_name())
WITH CHECK (id = (SELECT auth.uid()) AND public.can_update_own_profile_name());

CREATE POLICY people_select_self_or_family_leader ON public.people
FOR SELECT TO authenticated
USING (auth_user_id = (SELECT auth.uid()) OR public.is_active_family_leader_of_person(id));

CREATE POLICY privacy_consent_records_select_own ON public.privacy_consent_records
FOR SELECT TO authenticated
USING ((SELECT auth.uid()) IS NOT NULL AND user_id = (SELECT auth.uid()));

CREATE POLICY families_select_active_member_household ON public.families
FOR SELECT TO authenticated
USING (public.is_active_family_member(id));

CREATE POLICY family_members_select_same_household ON public.family_members
FOR SELECT TO authenticated
USING (public.is_active_family_member(family_id));

COMMIT;

-- Post-creation verification (run separately after successful COMMIT):
-- SELECT current_database(), current_user, version();
-- SELECT table_schema, table_name FROM information_schema.tables
-- WHERE table_schema IN ('auth','public') ORDER BY table_schema, table_name;
-- SELECT tgname, tgrelid::regclass FROM pg_trigger
-- WHERE NOT tgisinternal ORDER BY tgrelid::regclass::text, tgname;
