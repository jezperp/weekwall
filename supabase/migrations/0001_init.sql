-- 0001_init: WeekWall core schema.
--
-- families, family_members (accounts), people (profiles, adults and children), calendars (local or ICS import),
-- events (+ recurrence), event_people (who an event is for), invites.
--
-- * Everything is scoped to the caller's family through public.my_family_id() (SECURITY DEFINER, like WeekPay).
-- * families/family_members can only be created through RPCs (create_family, accept_invite).
-- * Events in an imported (source = 'ics') calendar are read-only for clients; the sync Edge Function
--   (phase 4) writes them with the service role, which bypasses RLS.
-- * Cross-family references are blocked by composite foreign keys (id, family_id), not only by RLS.
-- * Runs in one transaction: if anything fails, nothing is created.
--
-- Conventions:
-- * Timed events: starts_at/ends_at (timestamptz, ends_at exclusive). All-day events: start_date/end_date
--   (date, end_date EXCLUSIVE, like iCalendar: a one-day event on 2027-01-05 has end_date 2027-01-06).
-- * rrule holds only the RRULE part (e.g. 'FREQ=WEEKLY;BYDAY=MO,WE'); DTSTART is starts_at/start_date.
-- * Excluded occurrences: exdates (timed) / exdate_dates (all-day).
-- * A detached, edited occurrence is its own row with recurrence_parent_id + original_start/original_date.
-- * ICS import: unique (calendar_id, external_uid, external_recurrence_id); external_recurrence_id is ''
--   for the master event so the unique constraint works for upserts (local events have external_uid null).
--
-- ROLLBACK (drops everything this migration created, including all data):
--   alter publication supabase_realtime drop table public.events, public.event_people, public.people;
--   drop function if exists public.create_family(text, text, text);
--   drop function if exists public.create_invite(text);
--   drop function if exists public.accept_invite(text, uuid, text, text);
--   drop table if exists public.invites, public.event_people, public.events, public.calendars,
--     public.people, public.family_members, public.families cascade;
--   drop function if exists public.my_family_id();
--   drop function if exists public.set_updated_at();
--   drop function if exists public.calendars_source_immutable();

begin;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.families (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (char_length(btrim(name)) between 1 and 80),
  timezone    text not null default 'Europe/Stockholm',
  created_at  timestamptz not null default now()
);

create table public.family_members (
  family_id   uuid not null references public.families (id) on delete cascade,
  user_id     uuid not null references auth.users (id) on delete cascade,
  role        text not null default 'adult' check (role in ('owner', 'adult')),
  created_at  timestamptz not null default now(),
  primary key (family_id, user_id),
  unique (user_id) -- one family per account for now
);

-- Helper: the current user's family. SECURITY DEFINER so it can read family_members without going
-- through RLS (which would otherwise make the policies recursive). Defined here because the tables
-- below use it as a column default.
create function public.my_family_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select family_id from public.family_members where user_id = auth.uid() limit 1
$$;

create table public.people (
  id          uuid primary key default gen_random_uuid(),
  family_id   uuid not null default public.my_family_id() references public.families (id) on delete cascade,
  name        text not null check (char_length(btrim(name)) between 1 and 40),
  kind        text not null check (kind in ('adult', 'child')),
  color       text not null check (color ~ '^#[0-9a-fA-F]{6}$'),
  avatar      text check (char_length(avatar) <= 16),
  user_id     uuid unique references auth.users (id) on delete set null,
  sort_order  integer not null default 0,
  created_at  timestamptz not null default now(),
  unique (id, family_id),
  check (user_id is null or kind = 'adult') -- children never have accounts in v1
);

create table public.calendars (
  id                 uuid primary key default gen_random_uuid(),
  family_id          uuid not null default public.my_family_id() references public.families (id) on delete cascade,
  name               text not null check (char_length(btrim(name)) between 1 and 60),
  color              text check (color ~ '^#[0-9a-fA-F]{6}$'),
  source             text not null default 'local' check (source in ('local', 'ics')),
  ics_url            text, -- secret: never log it
  default_person_id  uuid,
  enabled            boolean not null default true,
  last_synced_at     timestamptz,
  sync_error         text,
  created_at         timestamptz not null default now(),
  unique (id, family_id),
  check ((source = 'ics') = (ics_url is not null)),
  foreign key (default_person_id, family_id) references public.people (id, family_id)
    on delete set null (default_person_id)
);

create table public.events (
  id                      uuid primary key default gen_random_uuid(),
  family_id               uuid not null default public.my_family_id() references public.families (id) on delete cascade,
  calendar_id             uuid not null,
  title                   text not null check (char_length(btrim(title)) between 1 and 200),
  description             text,
  location                text,
  all_day                 boolean not null default false,
  starts_at               timestamptz,
  ends_at                 timestamptz,
  start_date              date,
  end_date                date,
  rrule                   text,
  exdates                 timestamptz[] not null default '{}',
  exdate_dates            date[] not null default '{}',
  recurrence_parent_id    uuid,
  original_start          timestamptz,
  original_date           date,
  external_uid            text,
  external_recurrence_id  text not null default '',
  created_by              uuid default auth.uid() references auth.users (id) on delete set null,
  created_at              timestamptz not null default now(),
  updated_at              timestamptz not null default now(),
  unique (id, family_id),
  unique (calendar_id, external_uid, external_recurrence_id),
  foreign key (calendar_id, family_id) references public.calendars (id, family_id) on delete cascade,
  foreign key (recurrence_parent_id, family_id) references public.events (id, family_id) on delete cascade,
  check (
    -- "is not null" on both ends explicitly: a CHECK that evaluates to NULL passes.
    (all_day and start_date is not null and end_date is not null and end_date > start_date
      and starts_at is null and ends_at is null)
    or
    (not all_day and starts_at is not null and ends_at is not null and ends_at >= starts_at
      and start_date is null and end_date is null)
  ),
  check (recurrence_parent_id is null or rrule is null) -- a detached occurrence doesn't repeat itself
);

create table public.event_people (
  event_id   uuid not null references public.events (id) on delete cascade,
  person_id  uuid not null references public.people (id) on delete cascade,
  role       text not null default 'participant' check (role in ('participant', 'drop_off', 'pick_up')),
  primary key (event_id, person_id)
);

create table public.invites (
  id           uuid primary key default gen_random_uuid(),
  family_id    uuid not null references public.families (id) on delete cascade,
  token        text not null unique default encode(extensions.gen_random_bytes(24), 'hex'),
  email        text,
  created_by   uuid references auth.users (id) on delete set null,
  created_at   timestamptz not null default now(),
  expires_at   timestamptz not null default now() + interval '7 days',
  accepted_at  timestamptz,
  accepted_by  uuid references auth.users (id) on delete set null
);

-- ---------------------------------------------------------------------------
-- Indexes
-- ---------------------------------------------------------------------------

create index people_family_id_idx          on public.people (family_id, sort_order);
create index calendars_family_id_idx       on public.calendars (family_id);
create index events_family_starts_at_idx   on public.events (family_id, starts_at);
create index events_family_start_date_idx  on public.events (family_id, start_date);
create index events_family_recurring_idx   on public.events (family_id) where rrule is not null;
create index events_calendar_id_idx        on public.events (calendar_id);
create index events_recurrence_parent_idx  on public.events (recurrence_parent_id) where recurrence_parent_id is not null;
create index event_people_person_id_idx    on public.event_people (person_id);
create index invites_family_id_idx         on public.invites (family_id);

-- ---------------------------------------------------------------------------
-- Triggers
-- ---------------------------------------------------------------------------

create function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end
$$;

create trigger events_set_updated_at
  before update on public.events
  for each row execute function public.set_updated_at();

-- Switching a calendar between local and ics would make imported events editable (or local ones
-- overwritten by sync). Create a new calendar instead.
create function public.calendars_source_immutable()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.source is distinct from old.source then
    raise exception 'A calendar''s source cannot be changed';
  end if;
  return new;
end
$$;

create trigger calendars_source_immutable
  before update on public.calendars
  for each row execute function public.calendars_source_immutable();

-- ---------------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------------

alter table public.families        enable row level security;
alter table public.family_members  enable row level security;
alter table public.people          enable row level security;
alter table public.calendars       enable row level security;
alter table public.events          enable row level security;
alter table public.event_people    enable row level security;
alter table public.invites         enable row level security;

-- families: members read and rename/change timezone. Created only via create_family().
create policy "Members read their family"
  on public.families for select to authenticated
  using (id = (select public.my_family_id()));

create policy "Members update their family"
  on public.families for update to authenticated
  using      (id = (select public.my_family_id()))
  with check (id = (select public.my_family_id()));

-- family_members: read-only for clients. Added via create_family() / accept_invite().
create policy "Members read their family's members"
  on public.family_members for select to authenticated
  using (family_id = (select public.my_family_id()));

-- people: full access within the family. A person can only be linked to an account in the same family.
create policy "Members manage people"
  on public.people for all to authenticated
  using (family_id = (select public.my_family_id()))
  with check (
    family_id = (select public.my_family_id())
    and (
      user_id is null
      or exists (
        select 1 from public.family_members m
        where m.user_id = people.user_id and m.family_id = (select public.my_family_id())
      )
    )
  );

-- calendars: full access within the family (incl. adding ICS imports).
create policy "Members manage calendars"
  on public.calendars for all to authenticated
  using      (family_id = (select public.my_family_id()))
  with check (family_id = (select public.my_family_id()));

-- events: everyone in the family reads; writes only to local calendars.
create policy "Members read events"
  on public.events for select to authenticated
  using (family_id = (select public.my_family_id()));

create policy "Members insert local events"
  on public.events for insert to authenticated
  with check (
    family_id = (select public.my_family_id())
    and exists (
      select 1 from public.calendars c
      where c.id = events.calendar_id and c.family_id = events.family_id and c.source = 'local'
    )
  );

create policy "Members update local events"
  on public.events for update to authenticated
  using (
    family_id = (select public.my_family_id())
    and exists (
      select 1 from public.calendars c
      where c.id = events.calendar_id and c.family_id = events.family_id and c.source = 'local'
    )
  )
  with check (
    family_id = (select public.my_family_id())
    and exists (
      select 1 from public.calendars c
      where c.id = events.calendar_id and c.family_id = events.family_id and c.source = 'local'
    )
  );

create policy "Members delete local events"
  on public.events for delete to authenticated
  using (
    family_id = (select public.my_family_id())
    and exists (
      select 1 from public.calendars c
      where c.id = events.calendar_id and c.family_id = events.family_id and c.source = 'local'
    )
  );

-- event_people: scoped through its event (and the person must be in the same family).
create policy "Members read event people"
  on public.event_people for select to authenticated
  using (exists (
    select 1 from public.events e
    where e.id = event_people.event_id and e.family_id = (select public.my_family_id())
  ));

create policy "Members insert event people on local events"
  on public.event_people for insert to authenticated
  with check (
    exists (
      select 1 from public.events e
      join public.calendars c on c.id = e.calendar_id
      where e.id = event_people.event_id and e.family_id = (select public.my_family_id()) and c.source = 'local'
    )
    and exists (
      select 1 from public.people p
      where p.id = event_people.person_id and p.family_id = (select public.my_family_id())
    )
  );

create policy "Members update event people on local events"
  on public.event_people for update to authenticated
  using (exists (
    select 1 from public.events e
    join public.calendars c on c.id = e.calendar_id
    where e.id = event_people.event_id and e.family_id = (select public.my_family_id()) and c.source = 'local'
  ))
  with check (
    exists (
      select 1 from public.events e
      join public.calendars c on c.id = e.calendar_id
      where e.id = event_people.event_id and e.family_id = (select public.my_family_id()) and c.source = 'local'
    )
    and exists (
      select 1 from public.people p
      where p.id = event_people.person_id and p.family_id = (select public.my_family_id())
    )
  );

create policy "Members delete event people on local events"
  on public.event_people for delete to authenticated
  using (exists (
    select 1 from public.events e
    join public.calendars c on c.id = e.calendar_id
    where e.id = event_people.event_id and e.family_id = (select public.my_family_id()) and c.source = 'local'
  ));

-- invites: members see and revoke (delete) their family's invites. Created only via create_invite().
create policy "Members read invites"
  on public.invites for select to authenticated
  using (family_id = (select public.my_family_id()));

create policy "Members delete invites"
  on public.invites for delete to authenticated
  using (family_id = (select public.my_family_id()));

-- ---------------------------------------------------------------------------
-- Grants (new Supabase projects don't auto-grant to authenticated). anon gets nothing.
-- ---------------------------------------------------------------------------

revoke all on public.families, public.family_members, public.people, public.calendars,
  public.events, public.event_people, public.invites from anon, authenticated;

grant select, update                 on public.families       to authenticated;
grant select                         on public.family_members to authenticated;
grant select, insert, update, delete on public.people         to authenticated;
grant select, insert, update, delete on public.calendars      to authenticated;
grant select, insert, update, delete on public.events         to authenticated;
grant select, insert, update, delete on public.event_people   to authenticated;
grant select, delete                 on public.invites        to authenticated;

-- ---------------------------------------------------------------------------
-- RPCs
-- ---------------------------------------------------------------------------

-- Creates a family with the caller as owner, the caller's own person and a default local calendar.
create function public.create_family(p_name text, p_my_name text, p_my_color text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid     uuid := auth.uid();
  v_family  uuid;
begin
  if v_uid is null then
    raise exception 'Not signed in';
  end if;
  if exists (select 1 from public.family_members where user_id = v_uid) then
    raise exception 'You already belong to a family';
  end if;

  insert into public.families (name) values (btrim(p_name)) returning id into v_family;
  insert into public.family_members (family_id, user_id, role) values (v_family, v_uid, 'owner');
  insert into public.people (family_id, name, kind, color, user_id, sort_order)
    values (v_family, btrim(p_my_name), 'adult', p_my_color, v_uid, 0);
  insert into public.calendars (family_id, name, source) values (v_family, btrim(p_name), 'local');

  return v_family;
end
$$;

-- Creates an invite for the caller's family and returns its token (the link is built client-side).
create function public.create_invite(p_email text default null)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid     uuid := auth.uid();
  v_family  uuid;
  v_token   text;
begin
  select family_id into v_family
    from public.family_members
    where user_id = v_uid and role in ('owner', 'adult');
  if v_family is null then
    raise exception 'You don''t belong to a family';
  end if;

  insert into public.invites (family_id, email, created_by)
    values (v_family, nullif(lower(btrim(p_email)), ''), v_uid)
    returning token into v_token;

  return v_token;
end
$$;

-- Joins the invite's family as an adult. Either links an existing, unlinked adult person
-- (p_person_id, e.g. "Mom" created by the partner during onboarding) or creates a new person.
create function public.accept_invite(
  p_token      text,
  p_person_id  uuid default null,
  p_my_name    text default null,
  p_my_color   text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid     uuid := auth.uid();
  v_invite  public.invites%rowtype;
begin
  if v_uid is null then
    raise exception 'Not signed in';
  end if;

  select * into v_invite from public.invites where token = p_token for update;
  if not found or v_invite.accepted_at is not null or v_invite.expires_at < now() then
    raise exception 'The invite is invalid, already used or expired';
  end if;
  if v_invite.email is not null and v_invite.email <> lower(coalesce(auth.jwt() ->> 'email', '')) then
    raise exception 'The invite was sent to another email address';
  end if;
  if exists (select 1 from public.family_members where user_id = v_uid) then
    raise exception 'You already belong to a family';
  end if;

  insert into public.family_members (family_id, user_id, role) values (v_invite.family_id, v_uid, 'adult');

  if p_person_id is not null then
    update public.people
      set user_id = v_uid
      where id = p_person_id and family_id = v_invite.family_id and kind = 'adult' and user_id is null;
    if not found then
      raise exception 'That person can''t be linked to your account';
    end if;
  else
    if p_my_name is null or p_my_color is null then
      raise exception 'Name and color are required';
    end if;
    insert into public.people (family_id, name, kind, color, user_id, sort_order)
      values (
        v_invite.family_id, btrim(p_my_name), 'adult', p_my_color, v_uid,
        (select coalesce(max(sort_order), -1) + 1 from public.people where family_id = v_invite.family_id)
      );
  end if;

  update public.invites set accepted_at = now(), accepted_by = v_uid where id = v_invite.id;

  return v_invite.family_id;
end
$$;

-- Functions are executable by PUBLIC by default: restrict to signed-in users.
revoke execute on function public.my_family_id()                         from public, anon;
revoke execute on function public.create_family(text, text, text)        from public, anon;
revoke execute on function public.create_invite(text)                    from public, anon;
revoke execute on function public.accept_invite(text, uuid, text, text)  from public, anon;
revoke execute on function public.set_updated_at()                       from public, anon, authenticated;
revoke execute on function public.calendars_source_immutable()           from public, anon, authenticated;

grant execute on function public.my_family_id()                         to authenticated;
grant execute on function public.create_family(text, text, text)        to authenticated;
grant execute on function public.create_invite(text)                    to authenticated;
grant execute on function public.accept_invite(text, uuid, text, text)  to authenticated;

-- ---------------------------------------------------------------------------
-- Realtime (wall mode). Realtime respects RLS, so clients only get their own family's changes.
-- ---------------------------------------------------------------------------

alter publication supabase_realtime add table public.events, public.event_people, public.people;

commit;
