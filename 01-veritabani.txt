-- Elemental Duo 0.9 — fresh Supabase project. Run once, in SQL Editor.
-- All public scores are self-reported; NOT a trusted competitive leaderboard.
begin;
create table public.ed_profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 nickname text not null check(char_length(nickname) between 2 and 20),
 avatar text not null default 'fire' check(avatar in ('fire','water','moon','star','leaf','bolt','gem','crown')),
 last_seen timestamptz not null default now()
);
create table public.ed_saves (
 user_id uuid primary key references public.ed_profiles(id) on delete cascade,
 payload jsonb not null check(jsonb_typeof(payload)='object' and octet_length(payload::text)<=100000 and payload->>'version'='7'),
 updated_at timestamptz not null default now()
);
create table public.ed_rooms (
 code text primary key check(code ~ '^ed9-[a-f0-9]{16}$'),
 host_id uuid not null unique references public.ed_profiles(id) on delete cascade,
 guest_id uuid references public.ed_profiles(id) on delete set null,
 kind text not null check(kind in ('coop','race')),
 is_public boolean not null default true,
 touched_at timestamptz not null default now(),
 reserved_until timestamptz,
 occupied boolean not null default false,
 check(guest_id is null or guest_id<>host_id)
);
create table public.ed_friends (
 sender uuid references public.ed_profiles(id) on delete cascade,
 receiver uuid references public.ed_profiles(id) on delete cascade,
 accepted boolean not null default false,
 created_at timestamptz not null default now(),
 primary key(sender,receiver),check(sender<>receiver)
);
create unique index ed_friends_pair on public.ed_friends(least(sender,receiver),greatest(sender,receiver));
create table public.ed_scores (
 user_id uuid references public.ed_profiles(id) on delete cascade,
 season date not null, xp integer not null check(xp between 0 and 1000000),
 stars integer not null check(stars between 0 and 300),
 race_wins integer not null check(race_wins between 0 and 100000),
 score integer generated always as (stars*10+least(race_wins,1000)*25+least(xp,100000)/100) stored,
 updated_at timestamptz not null default now(), primary key(user_id,season)
);
create table public.ed_levels (
 id uuid primary key default gen_random_uuid(),
 author_id uuid not null references public.ed_profiles(id) on delete cascade,
 title text not null check(char_length(title) between 3 and 50),
 design jsonb not null check(jsonb_typeof(design)='object' and octet_length(design::text)<=12000 and design->>'version'='1'),
 created_at timestamptz not null default now()
);
create table public.ed_votes (
 level_id uuid references public.ed_levels(id) on delete cascade,
 voter uuid references public.ed_profiles(id) on delete cascade,
 rating smallint not null check(rating between 1 and 5), primary key(level_id,voter)
);
create table public.ed_reports (
 level_id uuid references public.ed_levels(id) on delete cascade,
 reporter uuid references public.ed_profiles(id) on delete cascade,
 reason text not null check(char_length(reason) between 3 and 200),
 created_at timestamptz not null default now(), primary key(level_id,reporter)
);
-- Reject malformed editor payloads before publishing; detailed reachability is a client-side test.
create function public.ed_valid_design(d jsonb) returns boolean language plpgsql immutable set search_path='' as $$
declare p jsonb; g jsonb; t jsonb;
begin
 if d is null or jsonb_typeof(d)<>'object' or d->>'version' is distinct from '1' or jsonb_typeof(d->'platforms') is distinct from 'array' or jsonb_typeof(d->'gems') is distinct from 'array' or jsonb_typeof(d->'traps') is distinct from 'array' then return false;end if;
 if jsonb_array_length(d->'platforms')>18 or jsonb_array_length(d->'gems')>12 or jsonb_array_length(d->'traps')>8 then return false;end if;
 for p in select value from jsonb_array_elements(d->'platforms') loop
 if not coalesce((p->>'x') ~ '^\d{1,3}$' and (p->>'y') ~ '^\d{1,3}$' and (p->>'w') ~ '^\d{1,3}$' and (p->>'h')='14' and (p->>'x')::int between 32 and 832 and (p->>'y')::int between 100 and 390 and (p->>'w')::int in(48,64,80,96,112) and (p->>'x')::int+(p->>'w')::int<=928,false) then return false;end if;
 end loop;
 for g in select value from jsonb_array_elements(d->'gems') loop
 if not coalesce((g->>'x') ~ '^\d{1,3}$' and (g->>'y') ~ '^\d{1,3}$' and (g->>'x')::int between 48 and 920 and (g->>'y')::int between 96 and 432 and (g->>'type') in('fire','water'),false) then return false;end if;
 end loop;
 for t in select value from jsonb_array_elements(d->'traps') loop
 if not coalesce((t->>'x') ~ '^\d{1,3}$' and (t->>'x')::int between 120 and 720 and (t->>'y')='449' and (t->>'w')='24' and (t->>'h')='11' and (t->>'kind')='spike',false) then return false;end if;
 end loop;
 return true;
 exception when others then return false;
end;$$;
alter table public.ed_levels add constraint ed_design_shape check(public.ed_valid_design(design));
revoke all on function public.ed_valid_design(jsonb) from public,anon,authenticated;
grant execute on function public.ed_valid_design(jsonb) to authenticated;
create index ed_rooms_find on public.ed_rooms(kind,touched_at desc) where is_public;
create index ed_scores_order on public.ed_scores(season,score desc);
create index ed_levels_recent on public.ed_levels(created_at desc);
-- Explicit privileges: no unauthenticated table access, no direct room or score writes.
revoke all on public.ed_profiles,public.ed_saves,public.ed_rooms,public.ed_friends,public.ed_scores,public.ed_levels,public.ed_votes,public.ed_reports from public,anon,authenticated;
grant select,insert,update on public.ed_profiles,public.ed_saves to authenticated;
grant select,insert,delete on public.ed_friends to authenticated;
grant update(accepted) on public.ed_friends to authenticated;
grant select on public.ed_scores to authenticated;
grant select,insert,delete on public.ed_levels to authenticated;
grant select,insert,update,delete on public.ed_votes to authenticated;
grant insert,select on public.ed_reports to authenticated;
alter table public.ed_profiles enable row level security;
alter table public.ed_saves enable row level security;
alter table public.ed_rooms enable row level security;
alter table public.ed_friends enable row level security;
alter table public.ed_scores enable row level security;
alter table public.ed_levels enable row level security;
alter table public.ed_votes enable row level security;
alter table public.ed_reports enable row level security;
create policy ed_profile_read on public.ed_profiles for select to authenticated using(true);
create policy ed_profile_insert on public.ed_profiles for insert to authenticated with check(id=(select auth.uid()));
create policy ed_profile_update on public.ed_profiles for update to authenticated using(id=(select auth.uid())) with check(id=(select auth.uid()));
create policy ed_save_own on public.ed_saves for all to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
create policy ed_friend_read on public.ed_friends for select to authenticated using((select auth.uid()) in(sender,receiver));
create policy ed_friend_request on public.ed_friends for insert to authenticated with check(sender=(select auth.uid()) and not accepted);
create policy ed_friend_accept on public.ed_friends for update to authenticated using(receiver=(select auth.uid()) and not accepted) with check(receiver=(select auth.uid()) and accepted);
create policy ed_friend_delete on public.ed_friends for delete to authenticated using((select auth.uid()) in(sender,receiver));
create policy ed_score_read on public.ed_scores for select to authenticated using(true);
create policy ed_level_read on public.ed_levels for select to authenticated using(true);
create policy ed_level_insert on public.ed_levels for insert to authenticated with check(author_id=(select auth.uid()));
create policy ed_level_delete on public.ed_levels for delete to authenticated using(author_id=(select auth.uid()));
create policy ed_vote_read on public.ed_votes for select to authenticated using(true);
create policy ed_vote_own on public.ed_votes for all to authenticated using(voter=(select auth.uid())) with check(voter=(select auth.uid()));
create policy ed_report_own_read on public.ed_reports for select to authenticated using(reporter=(select auth.uid()));
create policy ed_report_own_insert on public.ed_reports for insert to authenticated with check(reporter=(select auth.uid()));
-- Room directory only returns live, non-occupied rooms. No raw table access.
create function public.ed_list_rooms(p_kind text default null) returns table(code text, host_id uuid, nickname text, kind text, touched_at timestamptz)
language sql security definer set search_path='' as $$
 select r.code,r.host_id,p.nickname,r.kind,r.touched_at from public.ed_rooms r join public.ed_profiles p on p.id=r.host_id
 where auth.uid() is not null and r.is_public and not r.occupied and r.touched_at>now()-interval '90 seconds'
 and (r.guest_id is null or r.reserved_until<now()) and (p_kind is null or r.kind=p_kind)
 order by r.touched_at desc limit 50;
$$;
create function public.ed_publish_room(p_code text,p_kind text,p_public boolean) returns void
language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Login required'; end if;
 insert into public.ed_rooms(code,host_id,kind,is_public) values(p_code,auth.uid(),p_kind,p_public)
 on conflict(host_id) do update set code=excluded.code,kind=excluded.kind,is_public=excluded.is_public,touched_at=now(),guest_id=null,reserved_until=null,occupied=false;
end;$$;
create function public.ed_room_heartbeat(p_code text,p_occupied boolean,p_kind text) returns boolean
language plpgsql security definer set search_path='' as $$
begin
 update public.ed_rooms set touched_at=now(),occupied=p_occupied,kind=p_kind,
 guest_id=case when not p_occupied and occupied then null else guest_id end,
 reserved_until=case when not p_occupied and occupied then null else reserved_until end
 where code=p_code and host_id=auth.uid(); return found;
end;$$;
create function public.ed_close_room(p_code text) returns void
language sql security definer set search_path='' as $$delete from public.ed_rooms where code=p_code and host_id=auth.uid();$$;
-- Atomic reservation; row locks avoid double booking. Reservations expire in 60 seconds.
create function public.ed_claim_room(p_code text default null,p_kind text default 'coop') returns text
language plpgsql security definer set search_path='' as $$
declare picked text;
begin
 if auth.uid() is null then raise exception 'Login required';end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(auth.uid()::text,9));
 if exists(select 1 from public.ed_rooms where host_id=auth.uid() and touched_at>now()-interval '90 seconds') then raise exception 'Close your room first';end if;
 update public.ed_rooms set guest_id=null,reserved_until=null where guest_id=auth.uid() and not occupied;
 select r.code into picked from public.ed_rooms r where r.host_id<>auth.uid() and r.is_public and not r.occupied
 and r.touched_at>now()-interval '90 seconds' and (r.guest_id is null or r.reserved_until<now())
 and ((p_code is not null and r.code=p_code) or (p_code is null and r.kind=p_kind))
 order by r.touched_at desc for update skip locked limit 1;
 if picked is null then return null; end if;
 update public.ed_rooms set guest_id=auth.uid(),reserved_until=now()+interval '60 seconds' where code=picked;
 return picked;
end;$$;
create function public.ed_release_room(p_code text) returns void language sql security definer set search_path='' as $$
 update public.ed_rooms set guest_id=null,reserved_until=null where code=p_code and guest_id=auth.uid() and not occupied;$$;
-- Monthly UTC season; only the current season is writable via this RPC.
-- All numbers originate in the browser; use as casual, unverified ranking only.
create function public.ed_submit_score(p_xp integer,p_stars integer,p_wins integer) returns void
language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Login required';end if;
 insert into public.ed_scores(user_id,season,xp,stars,race_wins) values(auth.uid(),date_trunc('month',now() at time zone 'UTC')::date,p_xp,p_stars,p_wins)
 on conflict(user_id,season) do update set xp=excluded.xp,stars=excluded.stars,race_wins=excluded.race_wins,updated_at=now();
end;$$;
-- Server timestamp for cloud backup, not client clock.
create function public.ed_save_stamp() returns trigger language plpgsql set search_path='' as $$begin new.updated_at=now();return new;end;$$;
create function public.ed_profile_stamp() returns trigger language plpgsql set search_path='' as $$begin new.last_seen=now();return new;end;$$;
create trigger ed_profile_stamp before insert or update on public.ed_profiles for each row execute function public.ed_profile_stamp();
revoke all on function public.ed_profile_stamp() from public,anon,authenticated;
create trigger ed_save_stamp before insert or update on public.ed_saves for each row execute function public.ed_save_stamp();
-- Limit community publications to 10/account (including concurrent submissions).
create function public.ed_level_limit() returns trigger language plpgsql set search_path='' as $$
begin perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(new.author_id::text,10));
 if (select count(*) from public.ed_levels where author_id=new.author_id)>=10 then raise exception 'Maximum 10 publications';end if;
 return new;end;$$;
create trigger ed_level_limit before insert on public.ed_levels for each row execute function public.ed_level_limit();
revoke all on function public.ed_list_rooms(text),public.ed_publish_room(text,text,boolean),public.ed_room_heartbeat(text,boolean,text),public.ed_close_room(text),public.ed_claim_room(text,text),public.ed_release_room(text),public.ed_submit_score(integer,integer,integer),public.ed_save_stamp(),public.ed_level_limit() from public,anon,authenticated;
grant execute on function public.ed_list_rooms(text),public.ed_publish_room(text,text,boolean),public.ed_room_heartbeat(text,boolean,text),public.ed_close_room(text),public.ed_claim_room(text,text),public.ed_release_room(text),public.ed_submit_score(integer,integer,integer) to authenticated;
commit;
