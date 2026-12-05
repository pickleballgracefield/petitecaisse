-- =====================================================================
--  CAISSE PICKLEBALL : installation de la base de données Supabase
--  1. Remplacez votre.courriel@exemple.com (plus bas, après « insert into ») par VOTRE courriel.
--  2. Collez tout ce texte dans Supabase > SQL Editor, puis cliquez « Run ».
--  Vous pouvez l'exécuter de nouveau sans risque.
-- =====================================================================

-- Liste des organisateurs autorisés (vous, puis vos co-organisateurs)
create table if not exists public.membres (
  email text primary key,
  ajoute_le timestamptz not null default now()
);
insert into public.membres (email) values (lower('pickleballmaniwaki@mail.com'))
  on conflict do nothing;

-- Vrai si la personne connectée fait partie des organisateurs
create or replace function public.est_membre() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.membres where email = lower(auth.jwt() ->> 'email'));
$$;

-- Clubs
create table if not exists public.clubs (
  id text primary key,
  name text not null,
  fee numeric not null default 0,
  place text not null default '',
  roster jsonb not null default '[]',
  updated_by text,
  updated_at timestamptz not null default now()
);

-- Séances (avec la liste des joueurs et leurs paiements)
create table if not exists public.seances (
  id text primary key,
  club text,
  date text not null,
  fee numeric not null default 0,
  note text not null default '',
  players jsonb not null default '[]',
  updated_by text,
  updated_at timestamptz not null default now()
);

-- Dépenses
create table if not exists public.depenses (
  id text primary key,
  club text,
  date text not null,
  cat text not null,
  amount numeric not null default 0,
  note text not null default '',
  updated_by text,
  updated_at timestamptz not null default now()
);

-- Accès par l'application (filtré ensuite par les règles ci-dessous)
grant usage on schema public to authenticated;
grant select, insert, update, delete on public.membres, public.clubs, public.seances, public.depenses to authenticated;
grant execute on function public.est_membre() to authenticated;

-- Sécurité : seuls les organisateurs inscrits peuvent lire ou modifier
alter table public.membres  enable row level security;
alter table public.clubs    enable row level security;
alter table public.seances  enable row level security;
alter table public.depenses enable row level security;

drop policy if exists "membres lisent"   on public.membres;
drop policy if exists "membres ajoutent" on public.membres;
drop policy if exists "membres retirent" on public.membres;
create policy "membres lisent"   on public.membres for select to authenticated using (public.est_membre());
create policy "membres ajoutent" on public.membres for insert to authenticated with check (public.est_membre());
create policy "membres retirent" on public.membres for delete to authenticated
  using (public.est_membre() and email <> lower(auth.jwt() ->> 'email'));

do $$
declare t text;
begin
  foreach t in array array['clubs','seances','depenses'] loop
    execute format('drop policy if exists "acces organisateurs" on public.%I', t);
    execute format('create policy "acces organisateurs" on public.%I for all to authenticated using (public.est_membre()) with check (public.est_membre())', t);
    -- mises à jour en direct entre téléphone et ordinateur
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
