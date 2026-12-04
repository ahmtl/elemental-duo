-- Run only AFTER 2 test users have logged in and profiles exist.
-- Rolls back all writes. Does not verify PeerJS network or account auth.
begin;
select set_config('ed.test.a',coalesce((select id::text from public.ed_profiles order by id limit 1),''),true);
select set_config('ed.test.b',coalesce((select id::text from public.ed_profiles order by id offset 1 limit 1),''),true);
do $$begin if current_setting('ed.test.a')='' or current_setting('ed.test.b')='' then raise exception 'Two profiles required';end if;end;$$;
set local role authenticated;
select set_config('request.jwt.claim.sub',current_setting('ed.test.a'),true);
select set_config('request.jwt.claims',json_build_object('sub',current_setting('ed.test.a'),'role','authenticated')::text,true);
do $$
declare a uuid:=current_setting('ed.test.a')::uuid; b uuid:=current_setting('ed.test.b')::uuid; n int;
begin
 if auth.uid() is distinct from a then raise exception 'JWT simulation failed';end if;
 insert into public.ed_saves(user_id,payload) values(a,'{"version":7}') on conflict(user_id) do update set payload=excluded.payload;
 select count(*) into n from public.ed_saves where user_id=a;if n<>1 then raise exception 'Own save denied';end if;
 select count(*) into n from public.ed_saves where user_id=b;if n<>0 then raise exception 'Cross-account save exposed';end if;
 begin
  insert into public.ed_saves(user_id,payload) values(b,'{"version":7}');
  raise exception 'Cross-account save write allowed';
 exception when insufficient_privilege then null;end;
 update public.ed_profiles set nickname='SECURITY TEST' where id=b;
 if found then raise exception 'Cross-account profile edit allowed';end if;
 begin
  insert into public.ed_friends(sender,receiver,accepted) values(b,a,true);
  raise exception 'Forged friendship allowed';
 exception when insufficient_privilege then null;end;
 begin
  perform 1 from public.ed_rooms;
  raise exception 'Raw room access allowed';
 exception when insufficient_privilege then null;end;
 begin
  insert into public.ed_scores(user_id,season,xp,stars,race_wins) values(b,current_date,1,1,1);
  raise exception 'Direct score write allowed';
 exception when insufficient_privilege then null;end;
 if not public.ed_valid_design('{"version":1,"platforms":[],"gems":[],"traps":[]}') then raise exception 'Valid design rejected';end if;
 if public.ed_valid_design('{"version":1,"platforms":[{"x":9999}],"gems":[],"traps":[]}') then raise exception 'Bad design accepted';end if;
 raise notice 'PASS: own save, cross-account save protection, profile protection, friendship forgery protection, room & score grants, design validation';
end;$$;
reset role;
rollback;
