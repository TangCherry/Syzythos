-- V1 baseline for a new, dedicated Supabase project. No game data is inserted.
DO $preflight$
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION 'V1 baseline requires the postgres owner.';
  END IF;
  IF pg_catalog.to_regclass('auth.users') IS NULL
     OR pg_catalog.to_regprocedure('auth.uid()') IS NULL
     OR pg_catalog.to_regrole('anon') IS NULL
     OR pg_catalog.to_regrole('authenticated') IS NULL
     OR pg_catalog.to_regrole('service_role') IS NULL THEN
    RAISE EXCEPTION 'V1 baseline requires Supabase Auth and its standard roles.';
  END IF;
  IF pg_catalog.to_regnamespace('private') IS NOT NULL
     OR pg_catalog.to_regclass('public.game_members') IS NOT NULL
     OR pg_catalog.to_regclass('public.game_state') IS NOT NULL THEN
    RAISE EXCEPTION 'V1 baseline requires a project without Muscules objects or a private schema.';
  END IF;
END
$preflight$;

CREATE TABLE public.game_members (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  role text NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT game_members_role_check CHECK (role IN ('dm', 'player'))
);

CREATE TABLE public.game_state (
  id text PRIMARY KEY,
  data jsonb NOT NULL DEFAULT '{}'::jsonb,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

ALTER TABLE public.game_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.game_state ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Members can read own role"
ON public.game_members
FOR SELECT TO authenticated
USING (user_id = (SELECT auth.uid()));

CREATE POLICY "Members can read game state"
ON public.game_state
FOR SELECT TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.game_members
    WHERE game_members.user_id = (SELECT auth.uid())
      AND game_members.role IN ('dm', 'player')
  )
);
