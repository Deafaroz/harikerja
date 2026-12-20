-- ============================================================
-- 0027_role_separation.sql — REVISI 2
-- Berlaku sebagai pengganti 0027 versi pertama. Tidak ada 0028.
-- Aman dijalankan ulang.
--
-- Isi perubahan:
--   1. Helper app.is_hr_admin().
--   2. Absen: hanya karyawan dengan is_attendee = true yang boleh absen.
--      Supervisor (HR Supervisor) default-nya tidak ikut absen, tetapi admin
--      boleh menyalakannya lewat rpc_set_employee_attendee().
--   3. RLS + RPC setup (cabang, divisi, jam kerja, kalender, tipe cuti,
--      aturan lembur, gaji pokok, data karyawan, kode aktivasi)
--      = supervisor (HR Supervisor) saja. HR hanya membaca.
--   4. HR dapat dua RPC sempit untuk tugas operasional:
--      rpc_set_employee_status() dan rpc_transfer_branch().
--   5. Jadwal per tanggal (shift_assignments) tetap boleh diatur
--      supervisor (HR Supervisor), HR, dan admin. Template shift hanya admin.
-- ============================================================

begin;

-- ------------------------------------------------------------
-- 1. Helper peran
-- ------------------------------------------------------------
create or replace function app.is_hr_admin()
returns boolean
language sql
stable
security definer
set search_path = 'public', 'pg_temp'
as $$
  select app.current_role() = 'hr_admin';
$$;

comment on function app.is_hr_admin() is
  'True bila pengguna aktif berperan hr_admin di perusahaan ini.';

-- ------------------------------------------------------------
-- 2. Absensi: blokir sejak event pertama, bukan hanya di attendance_days
--    Pesan error memakai pesan block_non_attendee_punch() yang sudah ada.
-- ------------------------------------------------------------
drop trigger if exists trg_attendance_events_attendee on public.attendance_events;
create trigger trg_attendance_events_attendee
  before insert on public.attendance_events
  for each row execute function app.block_non_attendee_punch();

-- ------------------------------------------------------------
-- 3a. Hapus kebijakan tulis lama pada data setup
-- ------------------------------------------------------------
do $$
declare
  r record;
begin
  for r in
    select p.tablename, p.policyname
    from pg_policies p
    where p.schemaname = 'public'
      and p.tablename in (
        'branches', 'departments', 'shifts', 'attendance_policies', 'holidays',
        'leave_types', 'leave_policies', 'overtime_rules',
        'employee_compensations', 'employees'
      )
      and p.cmd in ('INSERT', 'UPDATE', 'DELETE', 'ALL')
  loop
    execute format('drop policy %I on public.%I', r.policyname, r.tablename);
  end loop;
end $$;

-- ------------------------------------------------------------
-- 3b. Kebijakan tulis baru: company_admin saja
-- ------------------------------------------------------------
create policy branches_admin_write on public.branches
  for all to authenticated
  using (company_id = app.current_company_id() and app.is_company_admin())
  with check (company_id = app.current_company_id() and app.is_company_admin());

create policy departments_admin_write on public.departments
  for all to authenticated
  using (company_id = app.current_company_id() and app.is_company_admin())
  with check (company_id = app.current_company_id() and app.is_company_admin());

create policy shifts_admin_write on public.shifts
  for all to authenticated
  using (company_id = app.current_company_id() and app.is_company_admin())
  with check (company_id = app.current_company_id() and app.is_company_admin());

create policy attendance_policies_admin_write on public.attendance_policies
  for all to authenticated
  using (company_id = app.current_company_id() and app.is_company_admin())
  with check (company_id = app.current_company_id() and app.is_company_admin());

create policy holidays_admin_write on public.holidays
  for all to authenticated
  using (company_id = app.current_company_id() and app.is_company_admin())
  with check (company_id = app.current_company_id() and app.is_company_admin());

create policy leave_types_admin_write on public.leave_types
  for all to authenticated
  using (company_id = app.current_company_id() and app.is_company_admin())
  with check (company_id = app.current_company_id() and app.is_company_admin());

create policy leave_policies_admin_write on public.leave_policies
  for all to authenticated
  using (company_id = app.current_company_id() and app.is_company_admin())
  with check (company_id = app.current_company_id() and app.is_company_admin());

create policy overtime_rules_admin_write on public.overtime_rules
  for all to authenticated
  using (company_id = app.current_company_id() and app.is_company_admin())
  with check (company_id = app.current_company_id() and app.is_company_admin());

create policy compensations_admin_insert on public.employee_compensations
  for insert to authenticated
  with check (company_id = app.current_company_id() and app.is_company_admin());

create policy compensations_admin_update on public.employee_compensations
  for update to authenticated
  using (company_id = app.current_company_id() and app.is_company_admin())
  with check (company_id = app.current_company_id() and app.is_company_admin());

-- employees: HR boleh menyentuh baris supaya penjaga di bagian 4 yang
-- menolak dengan pesan jelas (42501). Tanpa ini RLS hanya diam (0 baris).
create policy employees_write_insert on public.employees
  for insert to authenticated
  with check (company_id = app.current_company_id() and app.can_manage_hr());

create policy employees_write_update on public.employees
  for update to authenticated
  using (company_id = app.current_company_id() and app.can_manage_hr())
  with check (company_id = app.current_company_id() and app.can_manage_hr());

-- ------------------------------------------------------------
-- 4. Penjaga data karyawan
--    HR tidak boleh menulis langsung. RPC operasional HR membuka
--    kunci sementara lewat setelan app.hr_ops di dalam transaksinya.
-- ------------------------------------------------------------
create or replace function app.guard_employee_write()
returns trigger
language plpgsql
security definer
set search_path = 'public', 'pg_temp'
as $$
declare
  v_privileged boolean;
  v_hr_ops     boolean;
begin
  if auth.uid() is null then
    return coalesce(new, old);
  end if;

  v_hr_ops := coalesce(current_setting('app.hr_ops', true), '') = 'on';
  if v_hr_ops then
    return new;
  end if;

  v_privileged := app.is_company_admin() or app.is_superadmin();

  if tg_op = 'INSERT' then
    if not v_privileged then
      raise exception 'Hanya admin perusahaan yang boleh menambah karyawan.'
        using errcode = '42501';
    end if;
    return new;
  end if;

  if new.company_id <> old.company_id then
    raise exception 'Karyawan tidak boleh dipindahkan ke perusahaan lain.' using errcode = '42501';
  end if;

  if (to_jsonb(new) - 'updated_at') is distinct from (to_jsonb(old) - 'updated_at')
     and not v_privileged then
    raise exception 'Hanya admin perusahaan yang boleh mengubah data karyawan (nama, cabang, gaji, jadwal tetap). Hubungi admin perusahaan.'
      using errcode = '42501';
  end if;

  return new;
end;
$$;

-- ------------------------------------------------------------
-- 5. RPC sempit untuk HR
-- ------------------------------------------------------------

-- 5a. Ubah status kepegawaian (resign / nonaktif / aktif lagi)
create or replace function public.rpc_set_employee_status(
  p_employee_id uuid,
  p_employment_status text default null,
  p_is_active boolean default null,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = 'public', 'pg_temp'
as $$
declare
  v_company uuid := app.current_company_id();
  v_emp     public.employees%rowtype;
  v_status  text;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or not app.can_manage_hr() then
    raise exception 'Hanya HR perusahaan ini yang boleh mengubah status karyawan.'
      using errcode = '42501';
  end if;

  select * into v_emp
  from public.employees e
  where e.id = p_employee_id and e.company_id = v_company;

  if v_emp.id is null then
    raise exception 'Karyawan tidak ditemukan di perusahaan ini.' using errcode = '45006';
  end if;

  v_status := coalesce(p_employment_status, v_emp.employment_status);

  if v_status not in ('permanent', 'contract', 'probation', 'intern', 'resigned') then
    raise exception 'Status kepegawaian tidak dikenal.' using errcode = '22023';
  end if;

  perform set_config('app.hr_ops', 'on', true);

  update public.employees
     set employment_status = v_status,
         is_active = coalesce(p_is_active, is_active),
         resigned_at = case
                         when v_status = 'resigned' then coalesce(resigned_at, current_date)
                         else resigned_at
                       end
   where id = v_emp.id;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), app.is_superadmin(), v_company, 'employee.status', 'employees', v_emp.id::text,
    jsonb_build_object(
      'employment_status', v_status,
      'is_active', coalesce(p_is_active, v_emp.is_active),
      'note', nullif(btrim(coalesce(p_note, '')), '')
    )
  );

  return jsonb_build_object(
    'status', 'ok',
    'employee_id', v_emp.id,
    'employment_status', v_status,
    'is_active', coalesce(p_is_active, v_emp.is_active)
  );
end;
$$;

-- 5b. Pindah cabang (mutasi)
create or replace function public.rpc_transfer_branch(
  p_employee_id uuid,
  p_branch_id uuid,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = 'public', 'pg_temp'
as $$
declare
  v_company uuid := app.current_company_id();
  v_emp     public.employees%rowtype;
  v_branch  public.branches%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or not app.can_manage_hr() then
    raise exception 'Hanya HR perusahaan ini yang boleh memindahkan cabang karyawan.'
      using errcode = '42501';
  end if;

  select * into v_emp
  from public.employees e
  where e.id = p_employee_id and e.company_id = v_company;

  if v_emp.id is null then
    raise exception 'Karyawan tidak ditemukan di perusahaan ini.' using errcode = '45006';
  end if;

  select * into v_branch
  from public.branches b
  where b.id = p_branch_id and b.company_id = v_company and b.is_active;

  if v_branch.id is null then
    raise exception 'Cabang tidak ditemukan atau sudah tidak aktif.' using errcode = '45006';
  end if;

  if v_emp.branch_id = v_branch.id then
    return jsonb_build_object('status', 'unchanged', 'employee_id', v_emp.id, 'branch_id', v_branch.id);
  end if;

  perform set_config('app.hr_ops', 'on', true);

  update public.employees
     set branch_id = v_branch.id
   where id = v_emp.id;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), app.is_superadmin(), v_company, 'employee.transfer', 'employees', v_emp.id::text,
    jsonb_build_object(
      'from_branch', v_emp.branch_id,
      'to_branch', v_branch.id,
      'note', nullif(btrim(coalesce(p_note, '')), '')
    )
  );

  return jsonb_build_object(
    'status', 'ok',
    'employee_id', v_emp.id,
    'branch_id', v_branch.id,
    'branch_name', v_branch.name
  );
end;
$$;

-- ------------------------------------------------------------
-- 6. RPC setup: ubah penjaga dari can_manage_hr() menjadi is_company_admin()
--    Badan fungsi diambil apa adanya dari database, hanya baris penjaga
--    dan pesan errornya yang diubah.
-- ------------------------------------------------------------

-- rpc_save_branch
CREATE OR REPLACE FUNCTION public.rpc_save_branch(p_branch jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_company     uuid := app.current_company_id();
  v_company_row public.companies%rowtype;
  v_id_text     text := btrim(coalesce(p_branch ->> 'id', ''));
  v_id          uuid;
  v_name        text := btrim(coalesce(p_branch ->> 'name', ''));
  v_address     text := btrim(coalesce(p_branch ->> 'address', ''));
  v_lat         double precision := nullif(btrim(coalesce(p_branch ->> 'latitude', '')), '')::double precision;
  v_lng         double precision := nullif(btrim(coalesce(p_branch ->> 'longitude', '')), '')::double precision;
  v_radius      integer := coalesce(nullif(btrim(coalesce(p_branch ->> 'geofence_radius_m', '')), '')::integer, 100);
  v_head        boolean := coalesce(nullif(btrim(coalesce(p_branch ->> 'is_head_office', '')), '')::boolean, false);
  v_active      boolean := coalesce(nullif(btrim(coalesce(p_branch ->> 'is_active', '')), '')::boolean, true);
  v_tz          text := coalesce(nullif(btrim(coalesce(p_branch ->> 'timezone', '')), ''), 'Asia/Jakarta');
  v_row         public.branches%rowtype;
  v_old         public.branches%rowtype;
  v_code        text;
  v_employees   integer := 0;
  v_assigned    integer := 0;
  v_try         integer;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or not app.is_company_admin() then
    raise exception 'Hanya admin perusahaan yang boleh mengatur cabang.'
      using errcode = '42501';
  end if;

  select * into v_company_row from public.companies where id = v_company;
  if v_company_row.status in ('suspended', 'closed') then
    raise exception 'Langganan perusahaan sedang tidak aktif. Hubungi admin platform.'
      using errcode = '45011';
  end if;

  if char_length(v_name) < 2 then
    raise exception 'Nama cabang belum diisi.' using errcode = '22023';
  end if;

  if char_length(v_name) > 80 then
    raise exception 'Nama cabang terlalu panjang (maksimal 80 huruf).' using errcode = '22023';
  end if;

  if (v_lat is null) <> (v_lng is null) then
    raise exception 'Titik lokasi harus berisi lintang dan bujur sekaligus.'
      using errcode = '22023';
  end if;

  if v_lat is not null and (v_lat < -90 or v_lat > 90) then
    raise exception 'Lintang tidak valid.' using errcode = '22023';
  end if;

  if v_lng is not null and (v_lng < -180 or v_lng > 180) then
    raise exception 'Bujur tidak valid.' using errcode = '22023';
  end if;

  if v_radius is null or v_radius < 10 or v_radius > 5000 then
    raise exception 'Radius absen harus antara 10 dan 5000 meter.' using errcode = '22023';
  end if;

  if v_tz not in ('Asia/Jakarta', 'Asia/Makassar', 'Asia/Jayapura') then
    raise exception 'Zona waktu tidak dikenal.' using errcode = '22023';
  end if;

  -- Cabang yang sedang diubah harus milik perusahaan sendiri.
  if v_id_text <> '' then
    if v_id_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Cabang tidak dikenal.' using errcode = '22023';
    end if;

    v_id := v_id_text::uuid;

    select * into v_old
    from public.branches b
    where b.id = v_id and b.company_id = v_company
    for update;

    if v_old.id is null then
      raise exception 'Cabang tidak ditemukan di perusahaan ini.' using errcode = '45006';
    end if;

    -- Menonaktifkan cabang yang masih berisi karyawan aktif akan membuat
    -- mereka tidak bisa absen. Tolak, dan minta pindahkan dulu.
    if v_old.is_active and not v_active then
      select count(*) into v_employees
      from public.employees e
      where e.company_id = v_company
        and e.branch_id = v_id
        and e.is_active
        and e.employment_status <> 'resigned';

      if v_employees > 0 then
        raise exception 'Masih ada % karyawan aktif di cabang ini. Pindahkan mereka ke cabang lain dulu.',
          v_employees using errcode = '45009';
      end if;
    end if;
  end if;

  -- Cabang pertama otomatis jadi kantor pusat.
  if v_id is null and not exists (
    select 1 from public.branches b where b.company_id = v_company and b.is_active
  ) then
    v_head := true;
  end if;

  -- Hanya satu kantor pusat.
  if v_head then
    update public.branches
       set is_head_office = false
     where company_id = v_company
       and is_head_office
       and (v_id is null or id <> v_id);
  end if;

  if v_id is null then
    -- Kode internal unik per perusahaan, dibuat dari nama cabang.
    for v_try in 1..50 loop
      v_code := upper(substr(regexp_replace(v_name, '[^A-Za-z0-9]', '', 'g'), 1, 8));
      if v_try > 1 then
        v_code := v_code || v_try::text;
      end if;
      exit when not exists (
        select 1 from public.branches b where b.company_id = v_company and b.code = v_code
      );
    end loop;

    insert into public.branches (
      company_id, name, code, address, timezone, latitude, longitude,
      geofence_radius_m, is_head_office, is_active
    ) values (
      v_company, v_name, v_code, nullif(v_address, ''), v_tz, v_lat, v_lng,
      v_radius, v_head, v_active
    ) returning * into v_row;

    -- Karyawan yang dibuat sebelum cabang ada langsung ditempatkan di cabang
    -- pertama, supaya mereka tidak tertinggal tanpa titik absen.
    update public.employees
       set branch_id = v_row.id
     where company_id = v_company
       and branch_id is null;
    get diagnostics v_assigned = row_count;
  else
    update public.branches
       set name              = v_name,
           address           = nullif(v_address, ''),
           timezone          = v_tz,
           latitude          = v_lat,
           longitude         = v_lng,
           geofence_radius_m = v_radius,
           is_head_office    = v_head,
           is_active         = v_active
     where id = v_id
     returning * into v_row;
  end if;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), app.is_superadmin(), v_company,
    case when v_id is null then 'branch.create' else 'branch.update' end,
    'branches', v_row.id::text,
    jsonb_build_object(
      'name', v_row.name,
      'is_head_office', v_row.is_head_office,
      'is_active', v_row.is_active,
      'has_point', v_row.latitude is not null
    )
  );

  return jsonb_build_object(
    'status', 'ok',
    'branch_id', v_row.id,
    'name', v_row.name,
    'code', v_row.code,
    'is_head_office', v_row.is_head_office,
    'is_active', v_row.is_active,
    'has_point', v_row.latitude is not null,
    'assigned_employees', v_assigned
  );
end;
$function$;

-- rpc_save_shift
CREATE OR REPLACE FUNCTION public.rpc_save_shift(p_shift jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_company     uuid := app.current_company_id();
  v_id_text     text := btrim(coalesce(p_shift ->> 'id', ''));
  v_id          uuid;
  v_name        text := btrim(coalesce(p_shift ->> 'name', ''));
  v_code        text := upper(btrim(coalesce(p_shift ->> 'code', '')));
  v_start_text  text := btrim(coalesce(p_shift ->> 'start_time', ''));
  v_end_text    text := btrim(coalesce(p_shift ->> 'end_time', ''));
  v_start       time;
  v_end         time;
  v_break       integer := coalesce(
                   nullif(btrim(coalesce(p_shift ->> 'break_minutes', '')), '')::integer, 60);
  v_late        integer := coalesce(
                   nullif(btrim(coalesce(p_shift ->> 'late_tolerance_minutes', '')), '')::integer, 10);
  v_days        smallint[];
  v_branch_text text := btrim(coalesce(p_shift ->> 'branch_id', ''));
  v_branch      uuid;
  v_default     boolean := coalesce(
                   nullif(btrim(coalesce(p_shift ->> 'is_default', '')), '')::boolean, false);
  v_active      boolean := coalesce(
                   nullif(btrim(coalesce(p_shift ->> 'is_active', '')), '')::boolean, true);
  v_row         public.shifts%rowtype;
  v_others      integer;
  v_replacement uuid;
  v_moved       integer := 0;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or not app.is_company_admin() then
    raise exception 'Hanya admin perusahaan yang boleh mengatur jam kerja.'
      using errcode = '42501';
  end if;

  if char_length(v_name) < 2 then
    raise exception 'Nama jam kerja belum diisi.' using errcode = '22023';
  end if;

  if char_length(v_name) > 60 then
    raise exception 'Nama jam kerja terlalu panjang (maksimal 60 huruf).' using errcode = '22023';
  end if;

  if v_start_text !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     or v_end_text !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then
    raise exception 'Jam belum benar. Contoh: 08:00 dan 17:00.' using errcode = '22023';
  end if;

  v_start := v_start_text::time;
  v_end := v_end_text::time;

  if v_start = v_end then
    raise exception 'Jam mulai dan jam selesai tidak boleh sama.' using errcode = '22023';
  end if;

  if v_break < 0 or v_break > 240 then
    raise exception 'Istirahat harus antara 0 dan 240 menit.' using errcode = '22023';
  end if;

  if v_late < 0 or v_late > 120 then
    raise exception 'Toleransi terlambat harus antara 0 dan 120 menit.' using errcode = '22023';
  end if;

  if jsonb_typeof(p_shift -> 'work_days') = 'array'
     and jsonb_array_length(p_shift -> 'work_days') > 0 then
    select array_agg(distinct d.day::smallint order by d.day::smallint) into v_days
    from jsonb_array_elements_text(p_shift -> 'work_days') as d(day);
  else
    v_days := '{1,2,3,4,5}'::smallint[];
  end if;

  if v_days is null or not (v_days <@ '{1,2,3,4,5,6,7}'::smallint[]) then
    raise exception 'Hari kerja tidak dikenal.' using errcode = '22023';
  end if;

  if v_branch_text <> '' then
    if v_branch_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Cabang tidak dikenal.' using errcode = '22023';
    end if;

    select b.id into v_branch
    from public.branches b
    where b.id = v_branch_text::uuid
      and b.company_id = v_company
      and b.is_active;

    if v_branch is null then
      raise exception 'Cabang tidak ditemukan atau sudah tidak aktif.' using errcode = '45006';
    end if;
  end if;

  if not v_active and v_default then
    raise exception 'Jam kerja yang nonaktif tidak bisa menjadi default.' using errcode = '22023';
  end if;

  if v_id_text <> '' then
    if v_id_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Jam kerja tidak dikenal.' using errcode = '22023';
    end if;

    v_id := v_id_text::uuid;

    select * into v_row
    from public.shifts s
    where s.id = v_id and s.company_id = v_company
    for update;

    if v_row.id is null then
      raise exception 'Jam kerja tidak ditemukan di perusahaan ini.' using errcode = '45006';
    end if;

    -- Jangan sampai perusahaan kehilangan semua jam kerja aktif.
    if v_row.is_active and not v_active then
      select count(*) into v_others
      from public.shifts s
      where s.company_id = v_company and s.is_active and s.id <> v_id;

      if v_others = 0 then
        raise exception 'Minimal satu jam kerja harus tetap aktif.' using errcode = '45009';
      end if;
    end if;
  end if;

  -- Hanya satu default aktif per perusahaan.
  if v_default then
    update public.shifts
       set is_default = false
     where company_id = v_company
       and is_default
       and (v_id is null or id <> v_id);
  end if;

  if v_id is null then
    begin
      insert into public.shifts (
        company_id, branch_id, name, code, start_time, end_time,
        break_minutes, late_tolerance_minutes, work_days, is_default, is_active
      ) values (
        v_company, v_branch, v_name, nullif(v_code, ''), v_start, v_end,
        v_break, v_late, v_days, v_default, v_active
      ) returning * into v_row;
    exception
      when unique_violation then
        raise exception 'Nama jam kerja "%" sudah dipakai.', v_name using errcode = '45009';
    end;
  else
    begin
      update public.shifts
         set branch_id              = v_branch,
             name                   = v_name,
             code                   = nullif(v_code, ''),
             start_time             = v_start,
             end_time               = v_end,
             break_minutes          = v_break,
             late_tolerance_minutes = v_late,
             work_days              = v_days,
             is_default             = v_default,
             is_active              = v_active
       where id = v_id
       returning * into v_row;
    exception
      when unique_violation then
        raise exception 'Nama jam kerja "%" sudah dipakai.', v_name using errcode = '45009';
    end;

    -- Karyawan yang memakai jam ini dipindahkan ke jam aktif lain saat
    -- jam kerjanya dinonaktifkan, supaya mereka tidak kehilangan jadwal.
    if not v_active then
      select s.id into v_replacement
      from public.shifts s
      where s.company_id = v_company and s.is_active and s.id <> v_id
      order by s.is_default desc, s.created_at asc
      limit 1;

      update public.employees
         set default_shift_id = v_replacement
       where company_id = v_company
         and default_shift_id = v_id;
      get diagnostics v_moved = row_count;
    end if;
  end if;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), false, v_company,
    case when v_id is null then 'shift.create' else 'shift.update' end,
    'shifts', v_row.id::text,
    jsonb_build_object(
      'name', v_row.name,
      'start_time', v_row.start_time,
      'end_time', v_row.end_time,
      'is_default', v_row.is_default,
      'is_active', v_row.is_active,
      'moved_employees', v_moved
    )
  );

  return jsonb_build_object(
    'status', 'ok',
    'shift_id', v_row.id,
    'name', v_row.name,
    'start_time', v_row.start_time,
    'end_time', v_row.end_time,
    'crosses_midnight', v_row.crosses_midnight,
    'is_default', v_row.is_default,
    'is_active', v_row.is_active,
    'moved_employees', v_moved
  );
end;
$function$;

-- rpc_save_department
CREATE OR REPLACE FUNCTION public.rpc_save_department(p_name text, p_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_company uuid := app.current_company_id();
  v_name    text := btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
  v_row     public.departments%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or not app.is_company_admin() then
    raise exception 'Hanya admin perusahaan yang boleh mengatur divisi.'
      using errcode = '42501';
  end if;

  if char_length(v_name) < 2 then
    raise exception 'Nama divisi belum diisi.' using errcode = '22023';
  end if;

  if char_length(v_name) > 60 then
    raise exception 'Nama divisi terlalu panjang, maksimal 60 huruf.' using errcode = '22023';
  end if;

  if p_id is not null then
    select * into v_row
    from public.departments d
    where d.id = p_id and d.company_id = v_company;

    if v_row.id is null then
      raise exception 'Divisi tidak ditemukan.' using errcode = '45006';
    end if;

    update public.departments d
       set name = v_name
     where d.id = v_row.id
    returning * into v_row;
  else
    select * into v_row
    from public.departments d
    where d.company_id = v_company and lower(d.name) = lower(v_name)
    limit 1;

    if v_row.id is null then
      insert into public.departments (company_id, name)
      values (v_company, v_name)
      returning * into v_row;
    end if;
  end if;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), false, v_company, 'department.save', 'departments', v_row.id::text,
    jsonb_build_object('name', v_row.name)
  );

  return jsonb_build_object('status', 'ok', 'id', v_row.id, 'name', v_row.name);
exception
  when unique_violation then
    raise exception 'Nama divisi ini sudah dipakai.' using errcode = '45009';
end;
$function$;

-- rpc_seed_shift_templates
CREATE OR REPLACE FUNCTION public.rpc_seed_shift_templates()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_company uuid := app.current_company_id();
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or not app.is_company_admin() then
    raise exception 'Hanya admin perusahaan yang boleh menyiapkan jam kerja.'
      using errcode = '42501';
  end if;

  perform app.seed_shift_templates(v_company);

  return jsonb_build_object(
    'status', 'ok',
    'shifts', (
      select count(*) from public.shifts s where s.company_id = v_company and s.is_active
    )
  );
end;
$function$;

-- rpc_create_employee
CREATE OR REPLACE FUNCTION public.rpc_create_employee(p_employee jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_company     uuid := app.current_company_id();
  v_name        text := btrim(coalesce(p_employee ->> 'full_name', ''));
  v_email       text := lower(btrim(coalesce(p_employee ->> 'email', '')));
  v_phone       text := btrim(coalesce(p_employee ->> 'phone', ''));
  v_position    text := btrim(coalesce(p_employee ->> 'position', ''));
  v_role        app.member_role := coalesce(nullif(p_employee ->> 'role', ''), 'employee')::app.member_role;
  v_branch_text text := btrim(coalesce(p_employee ->> 'branch_id', ''));
  v_branch_id   uuid;
  v_branch_name text;
  v_shift_text  text := btrim(coalesce(p_employee ->> 'shift_id', ''));
  v_shift_id    uuid;
  v_shift_name  text;
  v_shift_default boolean := false;
  v_dept_text   text := btrim(regexp_replace(
                     coalesce(p_employee ->> 'department_name', p_employee ->> 'department', ''),
                     '\s+', ' ', 'g'));
  v_dept_id     uuid;
  v_dept_name   text;
  v_company_row public.companies%rowtype;
  v_employee_id uuid;
  v_no          text;
  v_try         integer;
  v_supervisor  text;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or not app.is_company_admin() then
    raise exception 'Hanya admin perusahaan yang boleh menambah karyawan.'
      using errcode = '42501';
  end if;

  select * into v_company_row from public.companies where id = v_company;
  if v_company_row.status in ('suspended', 'closed') then
    raise exception 'Langganan perusahaan sedang tidak aktif. Hubungi admin platform.'
      using errcode = '45011';
  end if;

  if char_length(v_name) < 2 then
    raise exception 'Nama karyawan belum diisi.' using errcode = '22023';
  end if;

  if v_email <> '' and v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]{2,}$' then
    raise exception 'Email karyawan belum benar.' using errcode = '22023';
  end if;

  if v_phone <> '' and v_phone !~ '^(\+?62|0)8[0-9]{7,13}$' then
    raise exception 'Nomor WhatsApp belum benar. Contoh: 081234567890.' using errcode = '22023';
  end if;

  if v_role not in ('employee', 'supervisor', 'hr_admin') then
    raise exception 'Peran karyawan tidak dikenal.' using errcode = '22023';
  end if;

  -- Hanya admin perusahaan yang boleh membuat HR lain.
  if v_role = 'hr_admin' and not app.is_company_admin() then
    raise exception 'Hanya admin perusahaan yang boleh menambah HR.' using errcode = '42501';
  end if;

  if v_email <> '' and exists (
    select 1 from public.employees e where e.company_id = v_company and lower(e.email) = v_email
  ) then
    raise exception 'Email ini sudah dipakai karyawan lain.' using errcode = '45009';
  end if;

  -- Divisi: pakai yang sudah ada (tanpa beda huruf besar/kecil), atau buat baru.
  if v_dept_text <> '' then
    if char_length(v_dept_text) < 2 then
      raise exception 'Nama divisi terlalu pendek.' using errcode = '22023';
    end if;

    if char_length(v_dept_text) > 60 then
      raise exception 'Nama divisi terlalu panjang, maksimal 60 huruf.' using errcode = '22023';
    end if;

    select d.id, d.name into v_dept_id, v_dept_name
    from public.departments d
    where d.company_id = v_company
      and d.is_active
      and lower(d.name) = lower(v_dept_text)
    limit 1;

    if v_dept_id is null then
      begin
        insert into public.departments (company_id, name)
        values (v_company, v_dept_text)
        returning id, name into v_dept_id, v_dept_name;
      exception
        when unique_violation then
          select d.id, d.name into v_dept_id, v_dept_name
          from public.departments d
          where d.company_id = v_company and d.name = v_dept_text
          limit 1;
      end;
    end if;
  end if;

  -- Cabang: yang dipilih harus cabang aktif milik perusahaan sendiri.
  if v_branch_text <> '' then
    if v_branch_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Cabang tidak dikenal.' using errcode = '22023';
    end if;

    select b.id, b.name into v_branch_id, v_branch_name
    from public.branches b
    where b.id = v_branch_text::uuid
      and b.company_id = v_company
      and b.is_active;

    if v_branch_id is null then
      raise exception 'Cabang tidak ditemukan atau sudah tidak aktif.' using errcode = '45006';
    end if;
  else
    -- Tanpa pilihan: kantor pusat lebih dulu, lalu cabang aktif terlama.
    select b.id, b.name into v_branch_id, v_branch_name
    from public.branches b
    where b.company_id = v_company and b.is_active
    order by b.is_head_office desc, b.created_at asc
    limit 1;
  end if;

  -- Jam kerja: yang dipilih harus jam aktif milik perusahaan sendiri.
  if v_shift_text <> '' then
    if v_shift_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Jam kerja tidak dikenal.' using errcode = '22023';
    end if;

    select s.id, s.name, s.is_default into v_shift_id, v_shift_name, v_shift_default
    from public.shifts s
    where s.id = v_shift_text::uuid
      and s.company_id = v_company
      and s.is_active;

    if v_shift_id is null then
      raise exception 'Jam kerja tidak ditemukan atau sudah nonaktif.' using errcode = '45006';
    end if;
  else
    select s.id, s.name, s.is_default into v_shift_id, v_shift_name, v_shift_default
    from public.shifts s
    where s.company_id = v_company and s.is_active
    order by s.is_default desc, s.created_at asc
    limit 1;
  end if;

  for v_try in 1..20 loop
    v_no := 'KAR-' || lpad(
      ((select count(*) from public.employees e where e.company_id = v_company) + v_try)::text, 4, '0'
    );

    begin
      insert into public.employees (
        company_id, branch_id, department_id, employee_no, full_name, email, phone, position, role,
        employment_status, schedule_type, default_shift_id, joined_at, is_active
      ) values (
        v_company, v_branch_id, v_dept_id, v_no, v_name, nullif(v_email, ''), nullif(v_phone, ''),
        nullif(v_position, ''), v_role, 'permanent',
        case when coalesce(v_shift_default, false) then 'regular' else 'shift' end,
        v_shift_id, current_date, true
      ) returning id into v_employee_id;
      exit;
    exception
      when unique_violation then
        v_employee_id := null;
    end;
  end loop;

  if v_employee_id is null then
    raise exception 'Gagal menyimpan karyawan. Coba lagi.' using errcode = '45009';
  end if;

  select s.full_name into v_supervisor
  from public.employees e
  left join public.employees s on s.id = e.supervisor_id
  where e.id = v_employee_id;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), false, v_company, 'employee.create', 'employees', v_employee_id::text,
    jsonb_build_object(
      'role', v_role, 'employee_no', v_no,
      'branch_id', v_branch_id, 'shift_id', v_shift_id,
      'department_id', v_dept_id
    )
  );

  return jsonb_build_object(
    'status', 'ok',
    'employee_id', v_employee_id,
    'employee_no', v_no,
    'full_name', v_name,
    'role', v_role,
    'branch_id', v_branch_id,
    'branch_name', v_branch_name,
    'shift_id', v_shift_id,
    'shift_name', v_shift_name,
    'department_id', v_dept_id,
    'department_name', v_dept_name,
    'supervisor_name', v_supervisor
  );
end;
$function$;

-- rpc_create_invite
CREATE OR REPLACE FUNCTION public.rpc_create_invite(p_employee_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_emp        public.employees%rowtype;
  v_company    public.companies%rowtype;
  v_code       text;
  v_invite_id  uuid;
  v_expires    timestamptz := now() + interval '7 days';
  v_try        integer;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if not app.is_company_admin() then
    raise exception 'Hanya admin perusahaan yang boleh membuat kode aktivasi.'
      using errcode = '42501';
  end if;

  select * into v_emp from public.employees where id = p_employee_id;

  if v_emp.id is null or v_emp.company_id <> app.current_company_id() then
    raise exception 'Karyawan tidak ditemukan di perusahaan ini.' using errcode = '45006';
  end if;

  if not v_emp.is_active or v_emp.employment_status = 'resigned' then
    raise exception 'Karyawan ini sudah tidak aktif. Aktifkan dulu datanya.' using errcode = '45009';
  end if;

  if v_emp.user_id is not null then
    raise exception 'Karyawan ini sudah punya akun. Tidak perlu kode aktivasi.' using errcode = '45009';
  end if;

  select * into v_company from public.companies where id = v_emp.company_id;
  if v_company.status in ('suspended', 'closed') then
    raise exception 'Langganan perusahaan sedang tidak aktif. Hubungi admin platform.' using errcode = '45011';
  end if;

  -- Kode lama otomatis dibatalkan: satu karyawan hanya boleh punya satu kode aktif.
  update public.employee_invites
     set revoked_at = now()
   where employee_id = p_employee_id
     and used_at is null
     and revoked_at is null;

  -- Peluang tabrakan kode sangat kecil, tetapi tetap dicoba beberapa kali
  -- karena ada indeks unik untuk kode yang masih aktif.
  for v_try in 1..5 loop
    v_code := app.generate_invite_code();

    begin
      insert into public.employee_invites (company_id, employee_id, code_hash, expires_at, created_by)
      values (
        v_emp.company_id,
        p_employee_id,
        encode(sha256(convert_to(v_code, 'UTF8')), 'hex'),
        v_expires,
        auth.uid()
      )
      returning id into v_invite_id;
      exit;
    exception
      when unique_violation then
        v_invite_id := null;
    end;
  end loop;

  if v_invite_id is null then
    raise exception 'Gagal membuat kode unik. Coba lagi.' using errcode = '45009';
  end if;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), app.is_superadmin(), v_emp.company_id, 'invite.create',
    'employee_invites', v_invite_id::text,
    jsonb_build_object('employee_id', p_employee_id, 'expires_at', v_expires)
  );

  return jsonb_build_object(
    'status', 'ok',
    'invite_id', v_invite_id,
    'code', v_code,
    'expires_at', v_expires,
    'employee_id', v_emp.id,
    'full_name', v_emp.full_name,
    'phone', v_emp.phone,
    'email', v_emp.email,
    'company_name', v_company.name
  );
end;
$function$;

-- rpc_revoke_invite
CREATE OR REPLACE FUNCTION public.rpc_revoke_invite(p_invite_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_inv public.employee_invites%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if not app.is_company_admin() then
    raise exception 'Hanya admin perusahaan yang boleh membatalkan kode aktivasi.'
      using errcode = '42501';
  end if;

  select * into v_inv from public.employee_invites where id = p_invite_id for update;

  if v_inv.id is null or v_inv.company_id <> app.current_company_id() then
    raise exception 'Kode aktivasi tidak ditemukan.' using errcode = '45006';
  end if;

  if v_inv.used_at is not null then
    raise exception 'Kode ini sudah dipakai dan tidak bisa dibatalkan.' using errcode = '45009';
  end if;

  if v_inv.revoked_at is not null then
    return jsonb_build_object('status', 'ok', 'invite_id', v_inv.id, 'state', 'already_revoked');
  end if;

  update public.employee_invites set revoked_at = now() where id = p_invite_id;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id
  ) values (
    auth.uid(), app.is_superadmin(), v_inv.company_id, 'invite.revoke',
    'employee_invites', p_invite_id::text
  );

  return jsonb_build_object('status', 'ok', 'invite_id', p_invite_id, 'state', 'revoked');
end;
$function$;

-- rpc_set_employee_shift
CREATE OR REPLACE FUNCTION public.rpc_set_employee_shift(p_employee_id uuid, p_shift_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_company uuid := app.current_company_id();
  v_role    app.member_role := app.current_role();
  v_emp     public.employees%rowtype;
  v_shift   public.shifts%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or not app.is_company_admin() then
    raise exception 'Hanya admin perusahaan yang boleh mengatur jam kerja karyawan.'
      using errcode = '42501';
  end if;

  select * into v_emp
  from public.employees e
  where e.id = p_employee_id and e.company_id = v_company;

  if v_emp.id is null then
    raise exception 'Karyawan tidak ditemukan di perusahaan ini.' using errcode = '45006';
  end if;

  select * into v_shift
  from public.shifts s
  where s.id = p_shift_id and s.company_id = v_company and s.is_active;

  if v_shift.id is null then
    raise exception 'Jam kerja tidak ditemukan atau sudah nonaktif.' using errcode = '45006';
  end if;

  update public.employees
     set default_shift_id = v_shift.id,
         schedule_type    = case when v_shift.is_default then 'regular' else 'shift' end
   where id = v_emp.id;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), false, v_company, 'employee.shift', 'employees', v_emp.id::text,
    jsonb_build_object(
      'shift_id', v_shift.id,
      'shift_name', v_shift.name,
      'schedule_type', case when v_shift.is_default then 'regular' else 'shift' end
    )
  );

  return jsonb_build_object(
    'status', 'ok',
    'employee_id', v_emp.id,
    'shift_id', v_shift.id,
    'shift_name', v_shift.name,
    'start_time', v_shift.start_time,
    'end_time', v_shift.end_time,
    'schedule_type', case when v_shift.is_default then 'regular' else 'shift' end
  );
end;
$function$;

-- ------------------------------------------------------------
-- 7. Hak akses RPC baru
-- ------------------------------------------------------------
grant execute on function public.rpc_set_employee_status(uuid, text, boolean, text) to authenticated;
grant execute on function public.rpc_transfer_branch(uuid, uuid, text) to authenticated;

commit;
