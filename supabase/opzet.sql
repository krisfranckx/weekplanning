-- Weekplanning: tabellen en beveiliging voor live delen.
-- Plak dit in Supabase > SQL Editor > New query, pas de twee e-mailadressen onderaan aan en klik op Run.
-- Je mag dit script gerust opnieuw uitvoeren.

-- 1. Wie mag de planning zien en wijzigen
-- rol 'ouder' = alles zien en wijzigen. rol 'lezer' = meekijker (bv. Moeke): ziet alleen het
-- overzicht dat de ouders voor haar klaarzetten (deel 10), nooit de volledige planning.
create table if not exists public.toegelaten (
  email text primary key
);
alter table public.toegelaten add column if not exists rol text not null default 'ouder';
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'toegelaten_rol_check') then
    alter table public.toegelaten add constraint toegelaten_rol_check check (rol in ('ouder', 'lezer'));
  end if;
end $$;
alter table public.toegelaten enable row level security;
-- Geen policies: deze lijst is alleen via de SQL Editor of de functies in deel 10 aan te passen.

-- 2. De planning zelf (één rij voor het hele gezin)
create table if not exists public.planning (
  id integer primary key default 1 check (id = 1),
  data jsonb not null,
  bijgewerkt timestamptz not null default now(),
  apparaat text,
  bijgewerkt_door text
);
alter table public.planning enable row level security;

-- 3. Hulpfunctie: staat de ingelogde gebruiker als ouder in de lijst?
create or replace function public.is_toegelaten()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.toegelaten
    where lower(trim(email)) = lower(trim(coalesce(auth.jwt() ->> 'email', '')))
      and rol = 'ouder'
  );
$$;

-- 4. Alleen toegelaten gebruikers mogen lezen en schrijven
drop policy if exists "gezin leest" on public.planning;
drop policy if exists "gezin maakt aan" on public.planning;
drop policy if exists "gezin wijzigt" on public.planning;

create policy "gezin leest" on public.planning
  for select to authenticated using (public.is_toegelaten());
create policy "gezin maakt aan" on public.planning
  for insert to authenticated with check (public.is_toegelaten());
create policy "gezin wijzigt" on public.planning
  for update to authenticated using (public.is_toegelaten()) with check (public.is_toegelaten());

-- 4b. Rechten voor ingelogde gebruikers.
-- Nieuwere Supabase-projecten geven die niet meer automatisch; zonder dit krijg je "Geen toegang".
-- De policies hierboven bepalen daarna wie welke rij mag zien.
grant usage on schema public to authenticated;
grant select, insert, update on public.planning to authenticated;
revoke all on public.planning from anon;
revoke all on public.toegelaten from anon, authenticated;
grant execute on function public.is_toegelaten() to authenticated;

-- 5. Live updates aanzetten voor de planning
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'planning'
  ) then
    alter publication supabase_realtime add table public.planning;
  end if;
end $$;

-- 6. PAS DIT AAN: de e-mailadressen van de ouders (kleine letters)
-- Moeke of een andere meekijker voeg je toe in de app (Gezin > Meekijken), niet hier.
insert into public.toegelaten (email) values
  ('jouw.adres@voorbeeld.be'),
  ('adres.partner@voorbeeld.be')
on conflict do nothing;

-- Spaties en hoofdletters in de lijst gelijkzetten
update public.toegelaten set email = lower(trim(email)) where email <> lower(trim(email));

-- 7. Todo's toevoegen via Siri ("Hé Siri, ik heb een nieuwe todo")
-- Elke toegelaten gebruiker kan in de app (Gezin > Siri) een eigen geheime Siri-sleutel aanmaken.
-- De Siri-opdracht stuurt die sleutel mee. Een sleutel werkt alleen zolang het e-mailadres
-- nog in "toegelaten" staat, en kan enkel todo's toevoegen (niets lezen of wijzigen).
create extension if not exists pgcrypto;

create table if not exists public.siri_sleutels (
  email text primary key,
  sleutel text not null unique,
  gemaakt timestamptz not null default now()
);
alter table public.siri_sleutels enable row level security;
revoke all on public.siri_sleutels from anon, authenticated;

-- Nieuwe sleutel voor de ingelogde gebruiker (een oude sleutel werkt daarna niet meer).
create or replace function public.maak_siri_sleutel()
returns text
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  mijn_email text := lower(trim(coalesce(auth.jwt() ->> 'email', '')));
  nieuwe text := encode(gen_random_bytes(18), 'hex');
begin
  if not public.is_toegelaten() then
    raise exception 'Geen toegang' using errcode = '42501';
  end if;
  insert into public.siri_sleutels (email, sleutel) values (mijn_email, nieuwe)
  on conflict (email) do update set sleutel = excluded.sleutel, gemaakt = now();
  return nieuwe;
end;
$$;

-- Datum uit de Siri-opdracht lezen. Werkt met JJJJ-MM-DD (ook met tijd erachter), 26/11/2026,
-- "26 nov. 2026", "donderdag 26 november 2026 om 14:00" en "Nov 26, 2026". Anders null.
create or replace function public.siri_datum(tekst text)
returns text
language plpgsql
immutable
set search_path = public, extensions
as $$
declare
  t text := lower(trim(coalesce(tekst, '')));
  m text[];
  dag int;
  maand int;
  jaar int;
  maanden text := '(jan|feb|maa|mrt|mar|apr|mei|may|jun|jul|aug|sep|okt|oct|nov|dec)[a-zé]*';
  woord text;
begin
  if t = '' then return null; end if;
  m := regexp_match(t, '(\d{4})-(\d{1,2})-(\d{1,2})');
  if m is not null then
    jaar := m[1]::int; maand := m[2]::int; dag := m[3]::int;
  else
    m := regexp_match(t, '(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})');
    if m is not null then
      dag := m[1]::int; maand := m[2]::int; jaar := m[3]::int;
    else
      m := regexp_match(t, '(\d{1,2})\.?\s+' || maanden || '\.?,?\s+(\d{2,4})');
      if m is not null then
        dag := m[1]::int; woord := m[2]; jaar := m[3]::int;
      else
        m := regexp_match(t, maanden || '\.?\s+(\d{1,2}),?\s+(\d{2,4})');
        if m is null then return null; end if;
        woord := m[1]; dag := m[2]::int; jaar := m[3]::int;
      end if;
      maand := case woord
        when 'jan' then 1 when 'feb' then 2 when 'maa' then 3 when 'mrt' then 3 when 'mar' then 3
        when 'apr' then 4 when 'mei' then 5 when 'may' then 5 when 'jun' then 6 when 'jul' then 7
        when 'aug' then 8 when 'sep' then 9 when 'okt' then 10 when 'oct' then 10
        when 'nov' then 11 when 'dec' then 12 end;
    end if;
  end if;
  if maand is null then return null; end if;
  if jaar < 100 then jaar := jaar + 2000; end if;
  return to_char(make_date(jaar, maand, dag), 'YYYY-MM-DD');
exception when others then
  return null;
end;
$$;

-- Todo toevoegen met een Siri-sleutel. wie = naam zoals in de app (of leeg), deadline = JJJJ-MM-DD (of leeg).
create or replace function public.todo_via_siri(sleutel text, titel text, wie text default null, deadline text default null)
returns text
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  van text;
  schoon text := regexp_replace(trim(coalesce(titel, '')), '\s+', ' ', 'g');
  datum text := nullif(trim(coalesce(deadline, '')), '');
  lid_id text;
  lid_naam text;
  todo jsonb;
begin
  select s.email into van from public.siri_sleutels s
  where s.sleutel = todo_via_siri.sleutel
    and exists (select 1 from public.toegelaten t where lower(trim(t.email)) = s.email and t.rol = 'ouder');
  if van is null then
    return 'Dat lukte niet: de Siri-sleutel klopt niet. Maak in de app een nieuwe aan.';
  end if;
  if schoon = '' then
    return 'Ik heb geen todo gehoord.';
  end if;
  datum := public.siri_datum(datum);

  -- Naam zoals in de app; lukt dat niet, dan de enige naam die ermee begint ("Poll" wordt "Polly").
  select l ->> 'id', l ->> 'naam' into lid_id, lid_naam
  from public.planning p, jsonb_array_elements(p.data -> 'leden') l
  where p.id = 1 and lower(trim(l ->> 'naam')) = lower(trim(coalesce(wie, '')))
  limit 1;
  if lid_id is null and length(trim(coalesce(wie, ''))) >= 2 then
    select min(l ->> 'id'), min(l ->> 'naam') into lid_id, lid_naam
    from public.planning p, jsonb_array_elements(p.data -> 'leden') l
    where p.id = 1 and lower(trim(l ->> 'naam')) like lower(trim(wie)) || '%'
    having count(*) = 1;
  end if;

  todo := jsonb_build_object(
    'id', 'siri-' || encode(gen_random_bytes(6), 'hex'),
    'titel', upper(left(schoon, 1)) || substr(schoon, 2),
    'deadline', datum,
    'wie', lid_id,
    'klaar', false
  );

  update public.planning
  set data = jsonb_set(data, '{todos}', coalesce(data -> 'todos', '[]'::jsonb) || jsonb_build_array(todo)),
      bijgewerkt = now(),
      apparaat = 'siri',
      bijgewerkt_door = van
  where id = 1;
  if not found then
    return 'Dat lukte niet: er is nog geen gedeelde planning.';
  end if;

  return 'Oké, todo toegevoegd: ' || (todo ->> 'titel') ||
    case when lid_id is not null then ' voor ' || lid_naam else '' end ||
    case when datum is not null then ', tegen ' || to_char(datum::date, 'DD/MM') else '' end || '.';
end;
$$;

revoke all on function public.maak_siri_sleutel() from public, anon;
grant execute on function public.maak_siri_sleutel() to authenticated;
revoke all on function public.siri_datum(text) from public, anon;
revoke all on function public.todo_via_siri(text, text, text, text) from public;
grant execute on function public.todo_via_siri(text, text, text, text) to anon, authenticated;

-- 8. Agenda's uit WeekCal / iCloud / Google inlezen (alleen lezen)
-- Eén of meer agenda-links (ICS/webcal) voor het hele gezin. Supabase haalt de agenda's op,
-- omdat een browser iCloud of Google meestal niet rechtstreeks mag lezen. De links zelf zijn
-- alleen via de functies hieronder te zien of te wijzigen, en alleen door toegelaten gebruikers.
create extension if not exists http with schema extensions;

create table if not exists public.agenda_links (
  id integer generated always as identity primary key,
  url text not null unique,
  gemaakt timestamptz not null default now(),
  gemaakt_door text
);
alter table public.agenda_links enable row level security;
revoke all on public.agenda_links from anon, authenticated;

-- Overzetten uit versie 14 (toen kon er maar één agenda gekoppeld worden).
do $$
begin
  if to_regclass('public.agenda_link') is not null then
    insert into public.agenda_links (url, gemaakt, gemaakt_door)
    select url, gewijzigd, gewijzigd_door from public.agenda_link
    on conflict (url) do nothing;
    drop table public.agenda_link;
  end if;
end $$;
drop function if exists public.zet_agenda_link(text);

-- Agenda toevoegen. webcal:// wordt https://. Geeft de naam van de server terug.
create or replace function public.voeg_agenda_toe(url text)
returns text
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  schoon text := regexp_replace(trim(coalesce(url, '')), '^webcals?://', 'https://', 'i');
begin
  if not public.is_toegelaten() then
    raise exception 'Geen toegang' using errcode = '42501';
  end if;
  if schoon !~* '^https://[^/\s]+\.[^/\s]+/\S*$' then
    raise exception 'Dat lijkt geen agenda-link: hij moet beginnen met webcal:// of https://' using errcode = '22023';
  end if;
  if (select count(*) from public.agenda_links) >= 5 then
    raise exception 'Er zijn al 5 agenda''s gekoppeld. Ontkoppel er eerst een.' using errcode = '22023';
  end if;
  insert into public.agenda_links (url, gemaakt_door)
  values (schoon, lower(trim(coalesce(auth.jwt() ->> 'email', ''))))
  on conflict on constraint agenda_links_url_key do nothing;
  return substring(schoon from '^https://([^/]+)');
end;
$$;

-- Agenda ontkoppelen (nr zoals agenda_ophalen het teruggeeft).
create or replace function public.verwijder_agenda(nr integer)
returns void
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
begin
  if not public.is_toegelaten() then
    raise exception 'Geen toegang' using errcode = '42501';
  end if;
  delete from public.agenda_links where id = nr;
end;
$$;

-- Alle agenda's ophalen. Geeft { ingesteld, agendas: [{ nr, bron, ics } of { nr, bron, fout }] }.
create or replace function public.agenda_ophalen()
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  rij record;
  antwoord extensions.http_response;
  bron text;
  lijst jsonb := '[]'::jsonb;
begin
  if not public.is_toegelaten() then
    raise exception 'Geen toegang' using errcode = '42501';
  end if;
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT_MS', '15000');
  for rij in select a.id, a.url from public.agenda_links a order by a.id loop
    bron := substring(rij.url from '^https://([^/]+)');
    begin
      antwoord := extensions.http_get(rij.url);
      if antwoord.status <> 200 then
        lijst := lijst || jsonb_build_object('nr', rij.id, 'bron', bron,
          'fout', 'De agenda gaf foutcode ' || antwoord.status || '. Klopt de link nog, en staat de agenda nog gedeeld?');
      elsif position('BEGIN:VCALENDAR' in coalesce(antwoord.content, '')) = 0 then
        lijst := lijst || jsonb_build_object('nr', rij.id, 'bron', bron, 'fout', 'Op die link staat geen agenda (ICS).');
      else
        lijst := lijst || jsonb_build_object('nr', rij.id, 'bron', bron, 'ics', antwoord.content);
      end if;
    exception when others then
      lijst := lijst || jsonb_build_object('nr', rij.id, 'bron', bron, 'fout', 'De agenda was niet bereikbaar: ' || sqlerrm);
    end;
  end loop;
  return jsonb_build_object('ingesteld', jsonb_array_length(lijst) > 0, 'agendas', lijst);
end;
$$;

revoke all on function public.voeg_agenda_toe(text) from public, anon;
grant execute on function public.voeg_agenda_toe(text) to authenticated;
revoke all on function public.verwijder_agenda(integer) from public, anon;
grant execute on function public.verwijder_agenda(integer) to authenticated;
revoke all on function public.agenda_ophalen() from public, anon;
grant execute on function public.agenda_ophalen() to authenticated;

-- 9. Pushmeldingen: ochtendmelding en todo-herinnering
-- Elk toestel schrijft zich apart in (Gezin > Meldingen in de app), met eigen tijden.
-- De Edge Function "meldingen" stuurt de meldingen (zie MELDINGEN.md); Supabase roept ze
-- om de 5 minuten aan. De sleutels en inschrijvingen zijn alleen via de functies hieronder
-- of door de Edge Function zelf te lezen.
create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron with schema pg_catalog;

-- Sleutels voor Web Push (VAPID). De app maakt ze de eerste keer aan.
create table if not exists public.push_sleutels (
  id integer primary key default 1 check (id = 1),
  publiek text not null,
  prive jsonb not null,
  geheim text not null default encode(extensions.gen_random_bytes(18), 'hex'),
  project_url text,
  apikey text
);
alter table public.push_sleutels enable row level security;

create table if not exists public.push_abonnementen (
  endpoint text primary key,
  email text not null,
  p256dh text not null,
  auth text not null,
  lid_id text,
  ochtend boolean not null default true,
  ochtend_tijd text not null default '07:00',
  zonder_school boolean not null default false,
  todos boolean not null default true,
  todo_tijd text not null default '19:00',
  laatst_ochtend text,
  laatst_todo text,
  laatst_boodschap text,
  bijgewerkt timestamptz not null default now()
);
alter table public.push_abonnementen enable row level security;
-- Sinds versie 29: zaterdagmelding met de boodschappen van de meekijker.
alter table public.push_abonnementen add column if not exists laatst_boodschap text;
-- Sinds versie 32: ook de meekijker (bv. Moeke) kan meldingen krijgen. rol 'lezer' krijgt alleen
-- meldingen uit haar eigen overzicht (lezer_planning): haar dag, de zaterdagherinnering om
-- ingrediënten door te geven (kook) en herinneringen die de ouders zelf sturen.
alter table public.push_abonnementen add column if not exists rol text not null default 'ouder';
alter table public.push_abonnementen add column if not exists kook boolean not null default true;
alter table public.push_abonnementen add column if not exists laatst_kook text;

revoke all on public.push_sleutels, public.push_abonnementen from anon, authenticated;
grant all on public.push_sleutels, public.push_abonnementen to service_role;
grant select on public.planning to service_role;

-- Publieke sleutel voor de app. Bestaat er nog geen, dan bewaart dit de meegegeven sleutels.
-- De app geeft ook de project-URL en publieke apikey mee, zodat de 5-minuten-taak de Edge Function kan vinden.
create or replace function public.push_sleutel(nieuw_publiek text default null, nieuw_prive jsonb default null,
  project_url text default null, apikey text default null)
returns text
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  uit text;
begin
  if not public.is_toegelaten() then
    -- De meekijker mag de publieke sleutel lezen (om zich in te schrijven), niets aanmaken of wijzigen.
    if public.is_lezer() then
      select publiek into uit from public.push_sleutels where id = 1;
      return uit;
    end if;
    raise exception 'Geen toegang' using errcode = '42501';
  end if;
  if nieuw_publiek is not null and nieuw_prive is not null then
    insert into public.push_sleutels (id, publiek, prive) values (1, nieuw_publiek, nieuw_prive)
    on conflict (id) do nothing;
  end if;
  if project_url ~* '^https://' then
    update public.push_sleutels set project_url = rtrim(push_sleutel.project_url, '/'),
      apikey = coalesce(push_sleutel.apikey, push_sleutels.apikey) where id = 1;
  end if;
  select publiek into uit from public.push_sleutels where id = 1;
  return uit;
end;
$$;

-- Dit toestel inschrijven of de instellingen ervan bewaren.
create or replace function public.bewaar_push(abonnement jsonb, instellingen jsonb)
returns void
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  mijn_email text := lower(trim(coalesce(auth.jwt() ->> 'email', '')));
  tijd_ochtend text := coalesce(nullif(instellingen ->> 'ochtendTijd', ''), '07:00');
  tijd_todo text := coalesce(nullif(instellingen ->> 'todoTijd', ''), '19:00');
  mijn_rol text := case when public.is_toegelaten() then 'ouder' when public.is_lezer() then 'lezer' end;
begin
  if mijn_rol is null then
    raise exception 'Geen toegang' using errcode = '42501';
  end if;
  if coalesce(abonnement ->> 'endpoint', '') !~* '^https://' then
    raise exception 'Ongeldige inschrijving' using errcode = '22023';
  end if;
  if tijd_ochtend !~ '^\d{2}:\d{2}$' then tijd_ochtend := '07:00'; end if;
  if tijd_todo !~ '^\d{2}:\d{2}$' then tijd_todo := '19:00'; end if;
  insert into public.push_abonnementen as a (endpoint, email, p256dh, auth, lid_id, ochtend, ochtend_tijd,
    zonder_school, todos, todo_tijd, rol, kook)
  values (
    abonnement ->> 'endpoint', mijn_email,
    abonnement -> 'keys' ->> 'p256dh', abonnement -> 'keys' ->> 'auth',
    case when mijn_rol = 'ouder' then nullif(instellingen ->> 'lid', '') end,
    coalesce((instellingen ->> 'ochtend')::boolean, true), tijd_ochtend,
    coalesce((instellingen ->> 'zonderSchool')::boolean, false),
    mijn_rol = 'ouder' and coalesce((instellingen ->> 'todos')::boolean, true), tijd_todo,
    mijn_rol, coalesce((instellingen ->> 'kook')::boolean, true))
  on conflict (endpoint) do update set
    email = excluded.email, p256dh = excluded.p256dh, auth = excluded.auth, lid_id = excluded.lid_id,
    ochtend = excluded.ochtend, zonder_school = excluded.zonder_school, todos = excluded.todos,
    rol = excluded.rol, kook = excluded.kook,
    -- Later tijdstip gekozen dan vandaag al gestuurd? Dan mag het vandaag nog eens.
    laatst_ochtend = case when excluded.ochtend_tijd <> a.ochtend_tijd then null else a.laatst_ochtend end,
    laatst_kook = case when excluded.ochtend_tijd <> a.ochtend_tijd then null else a.laatst_kook end,
    laatst_todo = case when excluded.todo_tijd <> a.todo_tijd then null else a.laatst_todo end,
    ochtend_tijd = excluded.ochtend_tijd, todo_tijd = excluded.todo_tijd,
    bijgewerkt = now();
end;
$$;

-- Dit toestel uitschrijven.
create or replace function public.wis_push(endpoint text)
returns void
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
begin
  if public.is_toegelaten() then
    delete from public.push_abonnementen a where a.endpoint = wis_push.endpoint;
  elsif public.is_lezer() then
    -- De meekijker kan alleen haar eigen toestel uitschrijven.
    delete from public.push_abonnementen a where a.endpoint = wis_push.endpoint
      and a.email = lower(trim(coalesce(auth.jwt() ->> 'email', '')));
  else
    raise exception 'Geen toegang' using errcode = '42501';
  end if;
end;
$$;

-- Om de 5 minuten: de Edge Function "meldingen" laten kijken of er iets te sturen is.
create or replace function public.push_tik()
returns void
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  s record;
begin
  select * into s from public.push_sleutels where id = 1;
  if s.project_url is null or not exists (select 1 from public.push_abonnementen) then
    return;
  end if;
  perform net.http_post(
    url := s.project_url || '/functions/v1/meldingen',
    body := jsonb_build_object('soort', 'tik', 'geheim', s.geheim),
    headers := jsonb_build_object('Content-Type', 'application/json', 'apikey', coalesce(s.apikey, ''),
      'Authorization', 'Bearer ' || coalesce(s.apikey, ''))
  );
end;
$$;

revoke all on function public.push_sleutel(text, jsonb, text, text) from public, anon;
grant execute on function public.push_sleutel(text, jsonb, text, text) to authenticated;
revoke all on function public.bewaar_push(jsonb, jsonb) from public, anon;
grant execute on function public.bewaar_push(jsonb, jsonb) to authenticated;
revoke all on function public.wis_push(text) from public, anon;
grant execute on function public.wis_push(text) to authenticated;
revoke all on function public.push_tik() from public, anon, authenticated;

select cron.schedule('weekplanning-meldingen', '*/5 * * * *', 'select public.push_tik()');

-- 10. Meekijken (bv. Moeke): alleen lezen, alleen wat de ouders kiezen
-- De app van de ouders zet in lezer_planning een overzicht met enkel de gekozen onderdelen.
-- Een meekijker kan alleen die tabel lezen: de volledige planning, agenda-links, Siri-sleutels
-- en meldingen blijven onbereikbaar, want is_toegelaten() geldt alleen voor ouders.
create table if not exists public.lezer_planning (
  id integer primary key default 1 check (id = 1),
  data jsonb not null,
  bijgewerkt timestamptz not null default now()
);
alter table public.lezer_planning enable row level security;

create or replace function public.is_lezer()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.toegelaten
    where lower(trim(email)) = lower(trim(coalesce(auth.jwt() ->> 'email', '')))
      and rol = 'lezer'
  );
$$;

-- Rol van wie ingelogd is: 'ouder', 'lezer' of null (geen toegang).
create or replace function public.mijn_rol()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select rol from public.toegelaten
  where lower(trim(email)) = lower(trim(coalesce(auth.jwt() ->> 'email', '')))
  order by rol = 'ouder' desc
  limit 1;
$$;

drop policy if exists "gezin en meekijkers lezen" on public.lezer_planning;
drop policy if exists "ouders maken aan" on public.lezer_planning;
drop policy if exists "ouders wijzigen" on public.lezer_planning;
create policy "gezin en meekijkers lezen" on public.lezer_planning
  for select to authenticated using (public.is_toegelaten() or public.is_lezer());
create policy "ouders maken aan" on public.lezer_planning
  for insert to authenticated with check (public.is_toegelaten());
create policy "ouders wijzigen" on public.lezer_planning
  for update to authenticated using (public.is_toegelaten()) with check (public.is_toegelaten());

revoke all on public.lezer_planning from anon;
grant select, insert, update on public.lezer_planning to authenticated;

-- Meekijkers beheren vanuit de app (alleen ouders).
create or replace function public.lezers()
returns setof text
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.is_toegelaten() then
    raise exception 'Geen toegang' using errcode = '42501';
  end if;
  return query select t.email from public.toegelaten t where t.rol = 'lezer' order by t.email;
end;
$$;

create or replace function public.voeg_lezer_toe(email text)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  schoon text := lower(trim(coalesce(email, '')));
begin
  if not public.is_toegelaten() then
    raise exception 'Geen toegang' using errcode = '42501';
  end if;
  if schoon !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'Dat lijkt geen e-mailadres' using errcode = '22023';
  end if;
  if exists (select 1 from public.toegelaten t where lower(trim(t.email)) = schoon and t.rol = 'ouder') then
    raise exception 'Dit adres is al van een ouder' using errcode = '22023';
  end if;
  insert into public.toegelaten (email, rol) values (schoon, 'lezer')
  on conflict on constraint toegelaten_pkey do nothing;
end;
$$;

-- Haalt alleen meekijkers weg, nooit een ouder.
create or replace function public.verwijder_lezer(email text)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
begin
  if not public.is_toegelaten() then
    raise exception 'Geen toegang' using errcode = '42501';
  end if;
  delete from public.toegelaten t
  where lower(trim(t.email)) = lower(trim(coalesce(verwijder_lezer.email, ''))) and t.rol = 'lezer';
end;
$$;

revoke all on function public.is_lezer() from public, anon;
grant execute on function public.is_lezer() to authenticated;
revoke all on function public.mijn_rol() from public, anon;
grant execute on function public.mijn_rol() to authenticated;
revoke all on function public.lezers() from public, anon;
grant execute on function public.lezers() to authenticated;
revoke all on function public.voeg_lezer_toe(text) from public, anon;
grant execute on function public.voeg_lezer_toe(text) to authenticated;
revoke all on function public.verwijder_lezer(text) from public, anon;
grant execute on function public.verwijder_lezer(text) to authenticated;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'lezer_planning'
  ) then
    alter publication supabase_realtime add table public.lezer_planning;
  end if;
end $$;

-- 11. Ingrediënten die de meekijker doorgeeft (bv. Moeke kookt op maandag)
-- De meekijker mag alleen deze lijst invullen, en alleen voor een dag waarop zij volgens het
-- overzicht van de ouders kookt (ook als tweede kok bij opgesplitst avondeten). Ze kan verder nergens iets wijzigen. Ouders mogen ze ook aanpassen.
create table if not exists public.ingredienten (
  datum date primary key,
  gerecht text not null default '',
  lijst jsonb not null default '[]'::jsonb,
  bijgewerkt timestamptz not null default now(),
  door text
);
alter table public.ingredienten enable row level security;
drop policy if exists "gezin en meekijkers lezen" on public.ingredienten;
create policy "gezin en meekijkers lezen" on public.ingredienten
  for select to authenticated using (public.is_toegelaten() or public.is_lezer());
revoke all on public.ingredienten from anon, authenticated;
grant select on public.ingredienten to authenticated;

-- Lijst bewaren (één ingrediënt per element). Een lege lijst zonder gerecht wist de dag.
create or replace function public.bewaar_ingredienten(datum date, gerecht text, lijst jsonb)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  schoon jsonb;
  wat text := left(regexp_replace(trim(coalesce(gerecht, '')), '\s+', ' ', 'g'), 80);
begin
  if not public.is_toegelaten() then
    if not public.is_lezer() then
      raise exception 'Geen toegang' using errcode = '42501';
    end if;
    if not exists (
      select 1 from public.lezer_planning p
      where p.id = 1 and coalesce(p.data ->> 'lid', '') <> ''
        and p.data ->> 'lid' in (
          p.data -> 'dagen' -> (bewaar_ingredienten.datum::text) -> 'eten' ->> 'kok',
          -- of de tweede kok bij opgesplitst avondeten (sinds versie 33)
          p.data -> 'dagen' -> (bewaar_ingredienten.datum::text) -> 'eten' -> 'apart' ->> 'kok'
        )
    ) then
      raise exception 'Je kan alleen ingrediënten doorgeven voor een dag waarop jij kookt' using errcode = '42501';
    end if;
  end if;
  if jsonb_typeof(coalesce(lijst, '[]'::jsonb)) <> 'array' then
    raise exception 'Ongeldige lijst' using errcode = '22023';
  end if;
  select coalesce(jsonb_agg(x), '[]'::jsonb) into schoon from (
    select left(regexp_replace(trim(e), '\s+', ' ', 'g'), 80) as x
    from jsonb_array_elements_text(coalesce(lijst, '[]'::jsonb)) with ordinality as t(e, nr)
    where trim(e) <> '' order by nr limit 40
  ) s;
  delete from public.ingredienten where ingredienten.datum < current_date - 30;
  if jsonb_array_length(schoon) = 0 and wat = '' then
    delete from public.ingredienten i where i.datum = bewaar_ingredienten.datum;
    return;
  end if;
  insert into public.ingredienten as i (datum, gerecht, lijst, bijgewerkt, door)
  values (bewaar_ingredienten.datum, wat, schoon, now(), lower(trim(coalesce(auth.jwt() ->> 'email', ''))))
  on conflict on constraint ingredienten_pkey do update
    set gerecht = excluded.gerecht, lijst = excluded.lijst, bijgewerkt = now(), door = excluded.door;
end;
$$;

revoke all on function public.bewaar_ingredienten(date, text, jsonb) from public, anon;
grant execute on function public.bewaar_ingredienten(date, text, jsonb) to authenticated;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'ingredienten'
  ) then
    alter publication supabase_realtime add table public.ingredienten;
  end if;
end $$;

-- 12. Leesrechten voor de Edge Function "meldingen" (sinds versie 32)
-- Ze stuurt ook de meekijker meldingen uit haar overzicht, en controleert of wie een eigen
-- herinnering stuurt een ouder is. Nieuwere Supabase-projecten geven die rechten niet automatisch.
grant select on public.lezer_planning, public.ingredienten, public.toegelaten to service_role;
