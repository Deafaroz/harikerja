-- ============================================================
-- 0034_visit_schedule_time_and_office_skip.sql
-- Aturan hari kerja dengan kunjungan:
-- 1. Setiap jadwal kunjungan punya jam mulai (scheduled_time).
-- 2. Karyawan boleh melewati absen masuk kantor dengan alasan.
-- 3. Bila kantor dilewati, patokan telat = jam kunjungan pertama,
--    bukan jam masuk kantor. Contoh: kunjungan 1 jam 08.00, tiba 08.10
--    berarti telat 10 menit.
-- Tanpa kunjungan hari itu, absen kantor biasa (jam shift) tidak berubah.
-- Aman dijalankan ulang.
-- ============================================================

begin;

-- 1. Jam jadwal kunjungan -------------------------------------
alter table public.visit_schedules
  add column if not exists scheduled_time time without time zone;

comment on column public.visit_schedules.scheduled_time is
  'Jam mulai kunjungan. Menjadi patokan telat bila absen masuk kantor dilewati.';

create index if not exists visit_schedules_emp_date_time_idx
  on public.visit_schedules (employee_id, visit_date, scheduled_time);

-- 2. Catatan lewati kantor ------------------------------------
create table if not exists public.office_skip_log (
  id         uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  work_date  date not null,
  reason     text not null,
  created_at timestamptz not null default now(),
  unique (employee_id, work_date)
);

alter table public.office_skip_log enable row level security;

drop policy if exists office_skip_select on public.office_skip_log;
create policy office_skip_select on public.office_skip_log
  for select using (
    company_id = app.current_company_id()
    and (employee_id = app.current_employee_id()
         or app.is_company_admin()
         or app.is_hr_supervisor())
  );

revoke insert, update, delete on public.office_skip_log from authenticated, anon;
grant select on public.office_skip_log to authenticated;

-- 3. Patokan jam telat ----------------------------------------
create or replace function app.day_late_start(
  p_employee_id uuid,
  p_work_date   date,
  p_sched_start timestamptz
)
returns timestamptz
language plpgsql
stable
security definer
set search_path = 'public', 'pg_temp'
as $fn$
declare
  v_skipped boolean := false;
  v_first   timestamptz;
begin
  select true into v_skipped
  from public.office_skip_log os
  where os.employee_id = p_employee_id
    and os.work_date = p_work_date;

  if not coalesce(v_skipped, false) then
    return p_sched_start;
  end if;

  select (p_work_date + vs.scheduled_time)
           at time zone coalesce(b.timezone, 'Asia/Jakarta')
    into v_first
  from public.visit_schedules vs
  join public.employees e on e.id = vs.employee_id
  left join public.branches b on b.id = e.branch_id
  where vs.employee_id = p_employee_id
    and vs.visit_date = p_work_date
    and vs.scheduled_time is not null
    and vs.status <> 'cancelled'
  order by vs.scheduled_time
  limit 1;

  return coalesce(v_first, p_sched_start);
end;
$fn$;

comment on function app.day_late_start(uuid, date, timestamptz) is
  'Jam patokan telat. Bila kantor dilewati, pakai jam kunjungan pertama.';

-- 4. RPC lewati kantor ----------------------------------------
create or replace function public.rpc_skip_office(
  p_reason    text,
  p_work_date date default null
)
returns jsonb
language plpgsql
security definer
set search_path = 'public', 'pg_temp'
as $fn$
declare
  v_emp     uuid := app.current_employee_id();
  v_company uuid;
  v_tz      text;
  v_date    date;
  v_reason  text := nullif(btrim(coalesce(p_reason, '')), '');
  v_visits  integer;
begin
  if v_emp is null then
    raise exception 'Akun ini tidak terhubung ke data karyawan aktif.' using errcode = '42501';
  end if;

  select e.company_id, coalesce(b.timezone, 'Asia/Jakarta')
    into v_company, v_tz
  from public.employees e
  left join public.branches b on b.id = e.branch_id
  where e.id = v_emp;

  v_date := coalesce(p_work_date, (now() at time zone v_tz)::date);

  if v_reason is null or length(v_reason) < 5 then
    raise exception 'Isi alasan dulu, minimal 5 huruf.' using errcode = '22023';
  end if;

  select count(*) into v_visits
  from public.visit_schedules vs
  where vs.employee_id = v_emp
    and vs.visit_date = v_date
    and vs.status in ('planned', 'in_progress');

  if v_visits = 0 then
    raise exception 'Tidak ada jadwal kunjungan hari itu. Absen kantor seperti biasa.'
      using errcode = '45013';
  end if;

  if exists (
    select 1 from public.attendance_days d
    where d.employee_id = v_emp and d.work_date = v_date
      and d.first_check_in_at is not null
  ) then
    raise exception 'Kamu sudah absen masuk hari ini.' using errcode = '45014';
  end if;

  insert into public.office_skip_log (company_id, employee_id, work_date, reason)
  values (v_company, v_emp, v_date, v_reason)
  on conflict (employee_id, work_date)
  do update set reason = excluded.reason, created_at = now();

  return jsonb_build_object('status', 'ok', 'work_date', v_date, 'reason', v_reason);
end;
$fn$;

grant execute on function public.rpc_skip_office(text, date) to authenticated;

-- 5. Absen kunjungan memakai patokan baru --------------------
CREATE OR REPLACE FUNCTION public.rpc_visit_punch(p_visit_schedule_id uuid, p_event_type app.event_type, p_client_event_id uuid, p_credential_id uuid DEFAULT NULL::uuid, p_latitude double precision DEFAULT NULL::double precision, p_longitude double precision DEFAULT NULL::double precision, p_accuracy_m double precision DEFAULT NULL::double precision, p_activity_notes text DEFAULT NULL::text, p_client_occurred_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_emp_id uuid;
  v_company_id uuid;
  v_visit public.visit_schedules%rowtype;
  v_va public.visit_attendance%rowtype;
  v_occurred timestamptz := coalesce(p_client_occurred_at, now());
  v_tz text := 'Asia/Jakarta';
  v_work_date date;
  v_local timestamp;
  v_shift_id uuid;
  v_shift public.shifts%rowtype;
  v_policy public.attendance_policies%rowtype;
  v_branch public.branches%rowtype;
  v_day public.attendance_days;
  v_day_id uuid;
  v_distance double precision;
  v_inside boolean := false;
  v_biometric boolean := false;
  v_late integer := 0;
  v_ot integer := 0;
  v_event_id uuid;
  v_sched_start timestamptz;
  v_late_ref timestamptz;
  v_sched_end timestamptz;
begin
  v_emp_id := app.current_employee_id();
  if v_emp_id is null then
    raise exception 'Akun ini tidak terhubung ke data karyawan aktif.' using errcode='42501';
  end if;
  select company_id into v_company_id from public.employees where id = v_emp_id;

  select * into v_visit from public.visit_schedules where id = p_visit_schedule_id;
  if not found or v_visit.employee_id <> v_emp_id then
    raise exception 'Jadwal kunjungan tidak ditemukan.' using errcode='42501';
  end if;
  if v_visit.status not in ('planned','in_progress') then
    raise exception 'Kunjungan ini sudah selesai atau dibatalkan.' using errcode='22023';
  end if;

  -- idempotency
  select id into v_event_id from public.attendance_events where employee_id=v_emp_id and client_event_id=p_client_event_id;
  if v_event_id is not null then
    return jsonb_build_object('status','duplicate','event_id',v_event_id);
  end if;

  v_local := v_occurred at time zone v_tz;
  v_work_date := v_local::date;

  -- biometric
  if p_credential_id is not null then
    v_biometric := exists (select 1 from public.webauthn_credentials w where w.id=p_credential_id and w.employee_id=v_emp_id and w.revoked_at is null);
    if v_biometric then update public.webauthn_credentials set last_used_at=now() where id=p_credential_id; end if;
  end if;
  select * into v_policy from public.attendance_policies ap where ap.company_id=v_company_id and ap.effective_from <= v_work_date and (ap.effective_to is null or ap.effective_to >= v_work_date) order by ap.effective_from desc limit 1;
  if coalesce(v_policy.require_biometric,true) and not v_biometric then
    raise exception 'Verifikasi sidik jari/Face ID tidak valid.' using errcode='45004';
  end if;

  -- geofence against visit location
  if p_latitude is not null and p_longitude is not null then
    v_distance := app.haversine_m(p_latitude,p_longitude,v_visit.latitude,v_visit.longitude);
    v_inside := v_distance <= v_visit.radius_m;
  end if;
  if not coalesce(v_inside,false) then
    raise exception 'Absen ditolak: Anda berada %.0f meter dari lokasi kunjungan (maksimal % meter).', round(coalesce(v_distance,0)), v_visit.radius_m using errcode='45002';
  end if;

  -- shift for the day
  select coalesce(sa.shift_id, e.default_shift_id) into v_shift_id
  from public.employees e left join public.shift_assignments sa on sa.employee_id=e.id and sa.work_date=v_work_date
  where e.id=v_emp_id;
  if v_shift_id is not null then
    select * into v_shift from public.shifts where id=v_shift_id;
    if coalesce(v_shift.crosses_midnight,false) and v_local::time < v_shift.end_time then
      v_work_date := v_work_date - 1;
      select coalesce(sa.shift_id, e.default_shift_id) into v_shift_id
      from public.employees e left join public.shift_assignments sa on sa.employee_id=e.id and sa.work_date=v_work_date
      where e.id=v_emp_id;
      if v_shift_id is not null then select * into v_shift from public.shifts where id=v_shift_id; end if;
    end if;
  end if;
  if v_shift.id is not null then
    v_sched_start := (v_work_date + v_shift.start_time) at time zone v_tz;
    v_sched_end := (v_work_date + v_shift.end_time + case when v_shift.crosses_midnight then interval '1 day' else interval '0 day' end) at time zone v_tz;
  end if;

  -- ensure attendance_day exists (aggregate daily)
  insert into public.attendance_days (company_id, employee_id, branch_id, work_date, shift_id, scheduled_start, scheduled_end, policy_id)
  values (v_company_id, v_emp_id, (select branch_id from public.employees where id=v_emp_id), v_work_date, v_shift_id, v_sched_start, v_sched_end, v_policy.id)
  on conflict (employee_id, work_date) do update
    set scheduled_start = coalesce(public.attendance_days.scheduled_start, excluded.scheduled_start),
        scheduled_end = coalesce(public.attendance_days.scheduled_end, excluded.scheduled_end),
        policy_id = coalesce(public.attendance_days.policy_id, excluded.policy_id)
  returning id into v_day_id;
  select * into v_day from public.attendance_days where id=v_day_id for update;

  -- insert audit event
  insert into public.attendance_events (client_event_id, company_id, employee_id, attendance_day_id, branch_id, event_type, source, occurred_at, client_occurred_at, latitude, longitude, accuracy_m, distance_m, is_inside_geofence, webauthn_credential_id, webauthn_verified, notes, created_by, visit_schedule_id)
  values (p_client_event_id, v_company_id, v_emp_id, v_day_id, (select branch_id from public.employees where id=v_emp_id), p_event_type, 'mobile', v_occurred, p_client_occurred_at, p_latitude, p_longitude, p_accuracy_m, v_distance, true, p_credential_id, v_biometric, p_activity_notes, auth.uid(), p_visit_schedule_id)
  on conflict (employee_id, client_event_id) do nothing
  returning id into v_event_id;
  if v_event_id is null then
    select id into v_event_id from public.attendance_events where employee_id=v_emp_id and client_event_id=p_client_event_id;
    return jsonb_build_object('status','duplicate','event_id',v_event_id);
  end if;

  -- upsert visit_attendance
  select * into v_va from public.visit_attendance where visit_schedule_id = p_visit_schedule_id;
  if not found then
    insert into public.visit_attendance (visit_schedule_id, employee_id, company_id, check_in_at, check_out_at, activity_notes)
    values (p_visit_schedule_id, v_emp_id, v_company_id,
      case when p_event_type='check_in' then v_occurred else null end,
      case when p_event_type='check_out' then v_occurred else null end,
      p_activity_notes)
    returning * into v_va;
  else
    if p_event_type='check_in' then
      update public.visit_attendance set check_in_at = coalesce(check_in_at, v_occurred), activity_notes = coalesce(p_activity_notes, activity_notes), updated_at=now() where id=v_va.id returning * into v_va;
    else
      update public.visit_attendance set check_out_at = v_occurred, activity_notes = coalesce(p_activity_notes, activity_notes), updated_at=now() where id=v_va.id returning * into v_va;
    end if;
  end if;

  -- update visit status
  if p_event_type='check_in' then
    update public.visit_schedules set status='in_progress', updated_at=now() where id=p_visit_schedule_id and status='planned';
  else
    update public.visit_schedules set status='completed', updated_at=now() where id=p_visit_schedule_id;
  end if;

  -- update daily aggregate
  if p_event_type='check_in' then
    if v_day.first_check_in_at is null then
      v_late := 0;
      v_late_ref := app.day_late_start(v_emp_id, v_work_date, v_sched_start);
      if v_late_ref is not null then
        v_late := greatest(0, ceil(extract(epoch from (v_occurred - v_late_ref))/60)::int - coalesce(v_shift.late_tolerance_minutes, v_policy.late_grace_minutes,0));
      end if;
      update public.attendance_days set first_check_in_at = coalesce(first_check_in_at, v_occurred), late_minutes = greatest(late_minutes, v_late), day_status = case when v_late>0 then 'late'::app.day_status else 'present'::app.day_status end where id=v_day_id;
    end if;
  else
    if v_day.first_check_in_at is null then
      raise exception 'Belum ada absen masuk hari ini. Absen masuk lebih dulu.' using errcode='45009';
    end if;
    if v_sched_end is not null and v_occurred > v_sched_end then
      v_ot := ceil(extract(epoch from (v_occurred - v_sched_end))/60)::int;
    end if;
    update public.attendance_days set last_check_out_at = v_occurred, overtime_minutes = greatest(overtime_minutes, greatest(coalesce(v_ot,0),0)), worked_minutes = greatest(0, (extract(epoch from (v_occurred - coalesce(first_check_in_at,v_occurred)))/60)::int - coalesce(v_shift.break_minutes,0)) where id=v_day_id;
  end if;

  return jsonb_build_object(
    'status','ok',
    'event_id',v_event_id,
    'visit_attendance_id',v_va.id,
    'visit_schedule_id',p_visit_schedule_id,
    'occurred_at',v_occurred,
    'distance_m',v_distance,
    'is_inside_geofence',true,
    'late_minutes',v_late,
    'overtime_minutes',v_ot
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_punch(p_client_event_id uuid, p_event_type app.event_type, p_latitude double precision DEFAULT NULL::double precision, p_longitude double precision DEFAULT NULL::double precision, p_accuracy_m double precision DEFAULT NULL::double precision, p_branch_id uuid DEFAULT NULL::uuid, p_credential_id uuid DEFAULT NULL::uuid, p_client_occurred_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_source app.event_source DEFAULT 'mobile'::app.event_source, p_device_label text DEFAULT NULL::text, p_photo_path text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_emp_id      uuid;
  v_company_id  uuid;
  v_branch      public.branches%rowtype;
  v_shift       public.shifts%rowtype;
  v_shift_id    uuid;
  v_policy      public.attendance_policies%rowtype;
  v_tz          text;
  v_occurred    timestamptz := coalesce(p_client_occurred_at, now());
  v_local       timestamp;
  v_work_date   date;
  v_sched_start timestamptz;
  v_sched_end   timestamptz;
  v_distance    double precision;
  v_inside      boolean;
  v_late        integer := 0;
  v_early       integer := 0;
  v_ot          integer := 0;
  v_late_ref    timestamptz;
  v_biometric   boolean := false;
  v_day         public.attendance_days;
  v_day_id      uuid;
  v_event_id    uuid;
  v_drift       integer;
  v_visit_id    uuid;
begin
  v_emp_id := app.current_employee_id();
  if v_emp_id is null then
    raise exception 'Akun ini tidak terhubung ke data karyawan aktif.' using errcode = '42501';
  end if;

  select company_id into v_company_id from public.employees where id = v_emp_id;

  select ae.id into v_event_id
  from public.attendance_events ae
  where ae.employee_id = v_emp_id and ae.client_event_id = p_client_event_id;

  if v_event_id is not null then
    return jsonb_build_object('status', 'duplicate', 'event_id', v_event_id);
  end if;

  v_drift := abs(extract(epoch from (now() - v_occurred)))::int;

  if v_occurred > now() + interval '10 minutes' then
    raise exception 'Jam perangkat lebih maju dari server (%). Perbaiki jam HP lalu coba lagi.',
      to_char(v_occurred, 'YYYY-MM-DD HH24:MI') using errcode = '22023';
  end if;

  if v_occurred < now() - interval '72 hours' then
    raise exception 'Absen untuk kejadian lebih dari 72 jam lalu tidak bisa dicatat.' using errcode = '22023';
  end if;

  if p_branch_id is not null then
    select * into v_branch from public.branches b
    where b.id = p_branch_id and b.company_id = v_company_id and b.is_active;
    if not found then
      raise exception 'Cabang tidak ditemukan untuk perusahaan ini.' using errcode = '22023';
    end if;
  else
    select b.* into v_branch
    from public.employees e
    join public.branches b on b.id = e.branch_id
    where e.id = v_emp_id;
  end if;

  v_tz := coalesce(v_branch.timezone, 'Asia/Jakarta');
  v_local := v_occurred at time zone v_tz;
  v_work_date := v_local::date;

  select coalesce(sa.shift_id, e.default_shift_id) into v_shift_id
  from public.employees e
  left join public.shift_assignments sa
    on sa.employee_id = e.id and sa.work_date = v_work_date
  where e.id = v_emp_id;

  if v_shift_id is not null then
    select * into v_shift from public.shifts where id = v_shift_id;

    if coalesce(v_shift.crosses_midnight, false) and v_local::time < v_shift.end_time then
      v_work_date := v_work_date - 1;
      v_shift_id := null;
      select coalesce(sa.shift_id, e.default_shift_id) into v_shift_id
      from public.employees e
      left join public.shift_assignments sa
        on sa.employee_id = e.id and sa.work_date = v_work_date
      where e.id = v_emp_id;
      if v_shift_id is not null then
        select * into v_shift from public.shifts where id = v_shift_id;
      end if;
    end if;
  end if;

  select * into v_policy
  from public.attendance_policies ap
  where ap.company_id = v_company_id
    and ap.effective_from <= v_work_date
    and (ap.effective_to is null or ap.effective_to >= v_work_date)
  order by ap.effective_from desc
  limit 1;

  if v_shift.id is not null then
    v_sched_start := (v_work_date + v_shift.start_time) at time zone v_tz;
    v_sched_end := (v_work_date + v_shift.end_time
                    + case when v_shift.crosses_midnight then interval '1 day' else interval '0 day' end)
                   at time zone v_tz;
  end if;

  if v_branch.id is not null and p_latitude is not null and p_longitude is not null
     and v_branch.latitude is not null and v_branch.longitude is not null then
    v_distance := app.haversine_m(p_latitude, p_longitude, v_branch.latitude, v_branch.longitude);
    v_inside := v_distance <= v_branch.geofence_radius_m;
  end if;

  if p_latitude is not null and p_longitude is not null then
    select vs.id into v_visit_id
    from public.visit_schedules vs
    where vs.employee_id = v_emp_id
      and vs.visit_date = v_work_date
      and vs.status = 'planned'
      and app.haversine_m(p_latitude, p_longitude, vs.latitude, vs.longitude) <= vs.radius_m
    order by vs.created_at
    limit 1;
  end if;

  if v_branch.id is not null and p_accuracy_m is not null
     and p_accuracy_m > coalesce(v_branch.max_gps_accuracy_m, 100) then
    raise exception 'Akurasi GPS terlalu rendah (%.0f m). Pindah ke area terbuka lalu coba lagi.', p_accuracy_m
      using errcode = '45003';
  end if;

  if coalesce(v_policy.require_geofence, true) and v_branch.id is null and v_visit_id is null then
    raise exception 'Titik cabang kerja Anda belum diatur. Hubungi HR untuk melengkapi lokasi kantor.'
      using errcode = '45002';
  end if;

  if coalesce(v_policy.require_geofence, true) and v_branch.id is not null
     and not coalesce(v_inside, false) and v_visit_id is null then
    raise exception 'Absen ditolak: Anda berada %.0f meter dari titik cabang (maksimal % meter).',
      round(coalesce(v_distance, 0)), v_branch.geofence_radius_m
      using errcode = '45002';
  end if;

  if p_credential_id is not null then
    v_biometric := exists (
      select 1 from public.webauthn_credentials w
      where w.id = p_credential_id and w.employee_id = v_emp_id and w.revoked_at is null
    );
    if v_biometric then
      update public.webauthn_credentials set last_used_at = now() where id = p_credential_id;
    end if;
  end if;

  if coalesce(v_policy.require_biometric, true) and not v_biometric then
    raise exception 'Verifikasi sidik jari/Face ID tidak valid. Daftarkan perangkat ini lebih dulu.'
      using errcode = '45004';
  end if;

  insert into public.attendance_days (
    company_id, employee_id, branch_id, work_date, shift_id,
    scheduled_start, scheduled_end, policy_id
  ) values (
    v_company_id, v_emp_id, v_branch.id, v_work_date, v_shift_id,
    v_sched_start, v_sched_end, v_policy.id
  )
  on conflict (employee_id, work_date) do update
    set branch_id       = coalesce(public.attendance_days.branch_id, excluded.branch_id),
        scheduled_start = coalesce(public.attendance_days.scheduled_start, excluded.scheduled_start),
        scheduled_end   = coalesce(public.attendance_days.scheduled_end, excluded.scheduled_end),
        policy_id       = coalesce(public.attendance_days.policy_id, excluded.policy_id)
  returning id into v_day_id;

  select * into v_day
  from public.attendance_days d
  where d.id = v_day_id
  for update;

  if p_event_type = 'check_in' and v_day.first_check_in_at is not null then
    raise exception 'Anda sudah absen masuk hari ini pukul %.',
      to_char(v_day.first_check_in_at at time zone v_tz, 'HH24:MI') using errcode = '45009';
  end if;

  if p_event_type = 'check_out' then
    if v_day.first_check_in_at is null then
      raise exception 'Belum ada absen masuk hari ini. Absen masuk lebih dulu.' using errcode = '45009';
    end if;
    if v_day.last_check_out_at is not null then
      raise exception 'Anda sudah absen keluar hari ini pukul %.',
        to_char(v_day.last_check_out_at at time zone v_tz, 'HH24:MI') using errcode = '45009';
    end if;
  end if;

  insert into public.attendance_events (
    client_event_id, company_id, employee_id, attendance_day_id, branch_id,
    event_type, source, occurred_at, client_occurred_at,
    latitude, longitude, accuracy_m, distance_m, is_inside_geofence,
    is_offline_sync, webauthn_credential_id, webauthn_verified,
    device_label, photo_path, notes, created_by, visit_schedule_id
  ) values (
    p_client_event_id, v_company_id, v_emp_id, v_day_id, v_branch.id,
    p_event_type, p_source, v_occurred, p_client_occurred_at,
    p_latitude, p_longitude, p_accuracy_m, v_distance, coalesce(v_inside,false) or (v_visit_id is not null),
    (p_source = 'offline_sync' or v_drift > 900), p_credential_id, v_biometric,
    p_device_label, p_photo_path, p_notes, auth.uid(), v_visit_id
  )
  on conflict (employee_id, client_event_id) do nothing
  returning id into v_event_id;

  if v_event_id is null then
    select id into v_event_id
    from public.attendance_events
    where employee_id = v_emp_id and client_event_id = p_client_event_id;

    return jsonb_build_object(
      'status', 'duplicate',
      'event_id', v_event_id,
      'attendance_day_id', v_day_id
    );
  end if;

  if p_event_type = 'check_in' then
    v_late_ref := app.day_late_start(v_emp_id, v_work_date, v_sched_start);
    if v_late_ref is not null then
      v_late := greatest(0,
        ceil(extract(epoch from (v_occurred - v_late_ref)) / 60)::int
        - coalesce(v_shift.late_tolerance_minutes, v_policy.late_grace_minutes, 0));
    end if;

    update public.attendance_days
       set first_check_in_at = coalesce(first_check_in_at, v_occurred),
           late_minutes = greatest(late_minutes, v_late),
           day_status = case when v_late > 0 then 'late'::app.day_status
                             else 'present'::app.day_status end
     where id = v_day_id;

  elsif p_event_type = 'check_out' then
    if v_sched_end is not null then
      if v_occurred > v_sched_end then
        v_ot := ceil(extract(epoch from (v_occurred - v_sched_end)) / 60)::int;
      elsif v_occurred < v_sched_end then
        v_early := ceil(extract(epoch from (v_sched_end - v_occurred)) / 60)::int;
      end if;
    end if;

    update public.attendance_days
       set last_check_out_at = v_occurred,
           early_leave_minutes = greatest(early_leave_minutes, v_early),
           overtime_minutes = greatest(overtime_minutes, greatest(coalesce(v_ot, 0), 0)),
           worked_minutes = greatest(0,
             (extract(epoch from (v_occurred - coalesce(first_check_in_at, v_occurred))) / 60)::int
             - coalesce(v_shift.break_minutes, 0))
     where id = v_day_id;
  end if;

  return jsonb_build_object(
    'status', 'ok',
    'event_id', v_event_id,
    'attendance_day_id', v_day_id,
    'work_date', v_work_date,
    'day_status', (select day_status from public.attendance_days where id = v_day_id),
    'distance_m', v_distance,
    'is_inside_geofence', coalesce(v_inside,false) or (v_visit_id is not null),
    'late_minutes', v_late,
    'overtime_minutes', v_ot,
    'visit_schedule_id', v_visit_id
  );
end;
$function$

commit;
