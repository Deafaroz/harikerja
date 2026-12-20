-- 0031_remove_hr_admin.sql
-- Hapus role hr_admin: normalisasi ke supervisor dan perbarui fungsi/kebijakan.
-- Aman dijalankan ulang.

begin;

update public.employees set role='supervisor' where role='hr_admin';

CREATE OR REPLACE FUNCTION app.is_hr_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select false;
$function$
;

CREATE OR REPLACE FUNCTION app.sees_all_employees()
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  return app.is_superadmin()
            or app.is_hr_supervisor();
end;
$function$
;

CREATE OR REPLACE FUNCTION app.can_manage_hr()
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  return app.current_role() in ('supervisor');
end;
$function$
;

CREATE OR REPLACE FUNCTION app.department_upper(p_company uuid, p_head uuid)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select e.id
  from public.employees e
  where e.company_id = p_company
    and e.is_active
    and e.id <> p_head
    and e.role in ('supervisor')
  order by e.created_at asc
  limit 1;
$function$
;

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

  if v_role not in ('employee', 'supervisor') then
    raise exception 'Peran karyawan tidak dikenal.' using errcode = '22023';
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
$function$
;

CREATE OR REPLACE FUNCTION public.rpc_clear_shift_assignment(p_employee_id uuid, p_work_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_company  uuid := app.current_company_id();
  v_role     app.member_role := app.current_role();
  v_emp      public.employees%rowtype;
  v_deleted  integer := 0;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or v_role not in ('supervisor') then
    raise exception 'Hanya atasan, HR, atau admin yang boleh mengatur jadwal shift.'
      using errcode = '42501';
  end if;

  select * into v_emp
  from public.employees e
  where e.id = p_employee_id and e.company_id = v_company and e.is_active;

  if v_emp.id is null then
    raise exception 'Karyawan tidak ditemukan atau sudah tidak aktif.' using errcode = '45006';
  end if;

  delete from public.shift_assignments sa
   where sa.employee_id = v_emp.id
     and sa.work_date = p_work_date;
  get diagnostics v_deleted = row_count;

  if v_deleted > 0 then
    insert into public.audit_log (
      actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
    ) values (
      auth.uid(), false, v_company, 'shift_assignment.clear', 'shift_assignments',
      v_emp.id::text,
      jsonb_build_object('employee_id', v_emp.id, 'work_date', p_work_date)
    );
  end if;

  return jsonb_build_object(
    'status', 'ok',
    'reset', true,
    'employee_id', v_emp.id,
    'employee_name', v_emp.full_name,
    'work_date', p_work_date,
    'deleted', v_deleted
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.rpc_decide_leave(p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_req              public.leave_requests;
  v_me               uuid := app.current_employee_id();
  v_balance          public.leave_balances;
  v_direct_supervisor uuid;
  v_dept_head        uuid;
  v_hr               record;
  v_decision_text    text := case when p_approve then 'disetujui' else 'ditolak' end;
begin
  select * into v_req from public.leave_requests where id = p_request_id for update;

  if v_req.id is null then
    raise exception 'Pengajuan tidak ditemukan.' using errcode = '45006';
  end if;

  if v_req.status <> 'pending' then
    raise exception 'Pengajuan ini sudah diputuskan (status: %).', v_req.status using errcode = '45009';
  end if;

  if not (v_req.approver_id = v_me or app.can_manage_hr()) then
    raise exception 'Hanya atasan terkait atau HR yang boleh memutuskan pengajuan ini.'
      using errcode = '42501';
  end if;

  update public.leave_requests
     set status = case when p_approve then 'approved'::app.leave_status
                       else 'rejected'::app.leave_status end,
         decided_at = now(),
         decision_note = p_note
   where id = p_request_id;

  select * into v_balance
  from public.leave_balances
  where employee_id = v_req.employee_id
    and leave_type_id = v_req.leave_type_id
    and balance_year = v_req.balance_year
  for update;

  if p_approve then
    update public.leave_balances
       set pending_days = greatest(pending_days - v_req.working_days, 0),
           used_days = used_days + v_req.working_days
     where id = v_balance.id;

    insert into public.leave_ledger (
      company_id, employee_id, leave_type_id, leave_request_id,
      balance_year, entry_type, days, note, created_by
    ) values
      (v_req.company_id, v_req.employee_id, v_req.leave_type_id, v_req.id,
       v_req.balance_year, 'consume', -v_req.working_days, 'Cuti terpakai', auth.uid()),
      (v_req.company_id, v_req.employee_id, v_req.leave_type_id, v_req.id,
       v_req.balance_year, 'release', v_req.working_days, 'Saldo tertahan dibebaskan', auth.uid());

    update public.attendance_days d
       set day_status = 'on_leave',
           leave_request_id = v_req.id
     where d.employee_id = v_req.employee_id
       and d.work_date between v_req.start_date and v_req.end_date
       and d.day_status not in ('present', 'late');

    perform app.notify(
      v_req.company_id, 'user',
      (select user_id from public.employees where id = v_req.employee_id),
      'approval', 'Pengajuan cuti disetujui',
      format('Cuti %s s.d. %s disetujui.%s', v_req.start_date, v_req.end_date,
             coalesce(' Catatan: ' || p_note, '')),
      'leave_requests', v_req.id
    );
  else
    update public.leave_balances
       set pending_days = greatest(pending_days - v_req.working_days, 0)
     where id = v_balance.id;

    insert into public.leave_ledger (
      company_id, employee_id, leave_type_id, leave_request_id,
      balance_year, entry_type, days, note, created_by
    ) values (
      v_req.company_id, v_req.employee_id, v_req.leave_type_id, v_req.id,
      v_req.balance_year, 'release', v_req.working_days, 'Pengajuan ditolak', auth.uid()
    );

    perform app.notify(
      v_req.company_id, 'user',
      (select user_id from public.employees where id = v_req.employee_id),
      'approval', 'Pengajuan cuti ditolak',
      format('Cuti %s s.d. %s ditolak.%s', v_req.start_date, v_req.end_date,
             coalesce(' Catatan: ' || p_note, '')),
      'leave_requests', v_req.id
    );
  end if;

  -- ambil atasan langsung dan kepala divisi pemohon
  select e.supervisor_id, d.head_employee_id
    into v_direct_supervisor, v_dept_head
  from public.employees e
  left join public.departments d on d.id = e.department_id
  where e.id = v_req.employee_id;

  -- notifikasi silang
  if app.can_manage_hr() then
    -- HR memutuskan: beri tahu atasan langsung dan kepala divisi (jika ada)
    if v_direct_supervisor is not null and v_direct_supervisor <> v_me then
      perform app.notify(
        v_req.company_id, 'user',
        (select user_id from public.employees where id = v_direct_supervisor and is_active),
        'approval', 'Pengajuan cuti diputuskan HR',
        format('Cuti %s (%s s.d. %s) %s oleh HR.',
          (select full_name from public.employees where id = v_req.employee_id),
          v_req.start_date, v_req.end_date, v_decision_text),
        'leave_requests', v_req.id
      );
    end if;
    if v_dept_head is not null and v_dept_head <> v_me and v_dept_head <> v_direct_supervisor then
      perform app.notify(
        v_req.company_id, 'user',
        (select user_id from public.employees where id = v_dept_head and is_active),
        'approval', 'Pengajuan cuti diputuskan HR',
        format('Cuti %s (%s s.d. %s) %s oleh HR.',
          (select full_name from public.employees where id = v_req.employee_id),
          v_req.start_date, v_req.end_date, v_decision_text),
        'leave_requests', v_req.id
      );
    end if;
  else
    -- non-HR memutuskan: beri tahu semua HR aktif
    for v_hr in
      select e.user_id
      from public.employees e
      where e.company_id = v_req.company_id
        and e.is_active
        and e.role in ('supervisor')
        and e.id <> v_me
    loop
      perform app.notify(
        v_req.company_id, 'user', v_hr.user_id,
        'approval', 'Pengajuan cuti diputuskan',
        format('Cuti %s (%s s.d. %s) %s oleh atasan.',
          (select full_name from public.employees where id = v_req.employee_id),
          v_req.start_date, v_req.end_date, v_decision_text),
        'leave_requests', v_req.id
      );
    end loop;
  end if;

  return jsonb_build_object(
    'status', 'ok',
    'leave_request_id', p_request_id,
    'approved', p_approve,
    'remaining_days', (select remaining_days from public.leave_balances where id = v_balance.id)
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.rpc_decide_overtime(p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_req              public.overtime_requests;
  v_me               uuid := app.current_employee_id();
  v_direct_supervisor uuid;
  v_dept_head        uuid;
  v_hr               record;
  v_decision_text    text := case when p_approve then 'disetujui' else 'ditolak' end;
begin
  select * into v_req from public.overtime_requests where id = p_request_id for update;

  if v_req.id is null then
    raise exception 'Pengajuan lembur tidak ditemukan.' using errcode = '45006';
  end if;
  if v_req.status <> 'pending' then
    raise exception 'Pengajuan lembur ini sudah diputuskan.' using errcode = '45009';
  end if;
  if not (v_req.approver_id = v_me or app.can_manage_hr()) then
    raise exception 'Hanya atasan terkait atau HR yang boleh memutuskan.' using errcode = '42501';
  end if;

  update public.overtime_requests
     set status = case when p_approve then 'approved'::app.overtime_status
                       else 'rejected'::app.overtime_status end,
         decided_at = now(),
         decision_note = p_note
   where id = p_request_id;

  select e.supervisor_id, d.head_employee_id
    into v_direct_supervisor, v_dept_head
  from public.employees e
  left join public.departments d on d.id = e.department_id
  where e.id = v_req.employee_id;

  if app.can_manage_hr() then
    if v_direct_supervisor is not null and v_direct_supervisor <> v_me then
      perform app.notify(
        v_req.company_id, 'user',
        (select user_id from public.employees where id = v_direct_supervisor and is_active),
        'approval', 'Pengajuan lembur diputuskan HR',
        format('Lembur %s (%s) %s oleh HR.',
          (select full_name from public.employees where id = v_req.employee_id),
          v_req.work_date, v_decision_text),
        'overtime_requests', v_req.id
      );
    end if;
    if v_dept_head is not null and v_dept_head <> v_me and v_dept_head <> v_direct_supervisor then
      perform app.notify(
        v_req.company_id, 'user',
        (select user_id from public.employees where id = v_dept_head and is_active),
        'approval', 'Pengajuan lembur diputuskan HR',
        format('Lembur %s (%s) %s oleh HR.',
          (select full_name from public.employees where id = v_req.employee_id),
          v_req.work_date, v_decision_text),
        'overtime_requests', v_req.id
      );
    end if;
  else
    for v_hr in
      select e.user_id
      from public.employees e
      where e.company_id = v_req.company_id
        and e.is_active
        and e.role in ('supervisor')
        and e.id <> v_me
    loop
      perform app.notify(
        v_req.company_id, 'user', v_hr.user_id,
        'approval', 'Pengajuan lembur diputuskan',
        format('Lembur %s (%s) %s oleh atasan.',
          (select full_name from public.employees where id = v_req.employee_id),
          v_req.work_date, v_decision_text),
        'overtime_requests', v_req.id
      );
    end loop;
  end if;

  return jsonb_build_object('status', 'ok', 'overtime_request_id', p_request_id, 'approved', p_approve);
end;

$function$
;

CREATE OR REPLACE FUNCTION public.rpc_save_shift_assignment(p_assignment jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_company     uuid := app.current_company_id();
  v_role        app.member_role := app.current_role();
  v_emp_text    text := btrim(coalesce(p_assignment ->> 'employee_id', ''));
  v_emp         public.employees%rowtype;
  v_date_text   text := btrim(coalesce(p_assignment ->> 'work_date', ''));
  v_date        date;
  v_off         boolean := coalesce(
                   nullif(btrim(coalesce(p_assignment ->> 'is_day_off', '')), '')::boolean, false);
  v_shift_text  text := btrim(coalesce(p_assignment ->> 'shift_id', ''));
  v_shift       public.shifts%rowtype;
  v_note        text := btrim(coalesce(p_assignment ->> 'note', ''));
  v_default     public.shifts%rowtype;
  v_row         public.shift_assignments%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null or v_role not in ('supervisor') then
    raise exception 'Hanya atasan, HR, atau admin yang boleh mengatur jadwal shift.'
      using errcode = '42501';
  end if;

  if v_emp_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    raise exception 'Karyawan tidak dikenal.' using errcode = '22023';
  end if;

  select * into v_emp
  from public.employees e
  where e.id = v_emp_text::uuid
    and e.company_id = v_company
    and e.is_active;

  if v_emp.id is null then
    raise exception 'Karyawan tidak ditemukan atau sudah tidak aktif.' using errcode = '45006';
  end if;

  if v_date_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
    raise exception 'Tanggal belum benar.' using errcode = '22023';
  end if;

  v_date := v_date_text::date;

  -- Jendela penyuntingan: koreksi beberapa hari ke belakang, rencana setahun ke depan.
  if v_date < current_date - 30 or v_date > current_date + 366 then
    raise exception 'Tanggal di luar rentang yang bisa diatur.' using errcode = '22023';
  end if;

  if char_length(v_note) > 200 then
    raise exception 'Catatan terlalu panjang (maksimal 200 huruf).' using errcode = '22023';
  end if;

  if v_off then
    v_shift_text := '';
  end if;

  if v_shift_text <> '' then
    if v_shift_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Jam kerja tidak dikenal.' using errcode = '22023';
    end if;

    select * into v_shift
    from public.shifts s
    where s.id = v_shift_text::uuid
      and s.company_id = v_company;

    if v_shift.id is null then
      raise exception 'Jam kerja tidak ditemukan di perusahaan ini.' using errcode = '45006';
    end if;

    if not v_shift.is_active then
      raise exception 'Jam kerja ini sudah nonaktif. Pilih yang masih aktif.'
        using errcode = '45009';
    end if;

    -- Cabang shift tidak boleh bertabrakan dengan cabang karyawan.
    if v_shift.branch_id is not null
       and v_emp.branch_id is not null
       and v_shift.branch_id <> v_emp.branch_id then
      raise exception 'Jam kerja ini hanya berlaku di cabang lain.' using errcode = '45009';
    end if;
  elsif not v_off then
    raise exception 'Pilih jam kerja atau tandai libur.' using errcode = '22023';
  end if;

  insert into public.shift_assignments (
    company_id, employee_id, work_date, shift_id, is_day_off, note, created_by
  ) values (
    v_company, v_emp.id, v_date, nullif(v_shift_text, '')::uuid, v_off,
    nullif(v_note, ''), auth.uid()
  )
  on conflict (employee_id, work_date) do update
    set shift_id   = excluded.shift_id,
        is_day_off = excluded.is_day_off,
        note       = excluded.note,
        created_by = excluded.created_by
  returning * into v_row;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), false, v_company, 'shift_assignment.save', 'shift_assignments',
    v_row.id::text,
    jsonb_build_object(
      'employee_id', v_emp.id,
      'work_date', v_date,
      'shift_id', v_row.shift_id,
      'is_day_off', v_row.is_day_off
    )
  );

  select * into v_default from public.shifts s where s.id = v_emp.default_shift_id;

  return jsonb_build_object(
    'status', 'ok',
    'reset', false,
    'assignment_id', v_row.id,
    'employee_id', v_emp.id,
    'employee_name', v_emp.full_name,
    'work_date', v_date,
    'shift_id', v_row.shift_id,
    'shift_name', v_shift.name,
    'is_day_off', v_row.is_day_off,
    'default_shift_id', v_emp.default_shift_id,
    'default_shift_name', v_default.name
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.rpc_set_employee_shift(p_employee_id uuid, p_shift_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_company        uuid := app.current_company_id();
  v_role           app.member_role := app.current_role();
  v_me             uuid := app.current_employee_id();
  v_supervisor_dept uuid;
  v_emp            public.employees%rowtype;
  v_shift          public.shifts%rowtype;
  v_privileged     boolean;
begin
  if auth.uid() is null then
    raise exception 'Harus login.' using errcode = '42501';
  end if;

  if v_company is null then
    raise exception 'Perusahaan tidak ditemukan.' using errcode = '42501';
  end if;

  select * into v_emp
  from public.employees e
  where e.id = p_employee_id and e.company_id = v_company;

  if v_emp.id is null then
    raise exception 'Karyawan tidak ditemukan di perusahaan ini.' using errcode = '45006';
  end if;

  v_privileged := app.is_company_admin();

  if not v_privileged then
    if v_role <> 'supervisor' then
      raise exception 'Hanya admin perusahaan yang boleh mengatur jam kerja karyawan.'
        using errcode = '42501';
    end if;

    select e.department_id into v_supervisor_dept
    from public.employees e
    where e.id = v_me;

    if v_supervisor_dept is null or v_emp.department_id is null
       or v_emp.department_id <> v_supervisor_dept then
      raise exception 'Anda hanya boleh mengatur jadwal karyawan di divisi Anda.'
        using errcode = '42501';
    end if;
  end if;

  if p_shift_id is not null then
    select * into v_shift
    from public.shifts s
    where s.id = p_shift_id and s.company_id = v_company and s.is_active;

    if v_shift.id is null then
      raise exception 'Jam kerja tidak ditemukan atau sudah nonaktif.' using errcode = '45006';
    end if;
  end if;

  perform set_config('app.hr_ops', 'on', true);

  update public.employees
     set default_shift_id = p_shift_id,
         schedule_type    = case
                              when p_shift_id is null then schedule_type
                              when v_shift.is_default then 'regular'
                              else 'shift'
                            end
   where id = v_emp.id;

  insert into public.audit_log (
    actor_user_id, actor_is_superadmin, company_id, action, table_name, record_id, metadata
  ) values (
    auth.uid(), app.is_superadmin(), v_company, 'employee.shift', 'employees', v_emp.id::text,
    jsonb_build_object(
      'shift_id', p_shift_id,
      'shift_name', case when p_shift_id is null then null else v_shift.name end,
      'scope', case when v_privileged then 'company' else 'division' end
    )
  );

  return jsonb_build_object(
    'status', 'ok',
    'employee_id', v_emp.id,
    'shift_id', p_shift_id,
    'shift_name', case when p_shift_id is null then null else v_shift.name end,
    'start_time', case when p_shift_id is null then null else v_shift.start_time end,
    'end_time', case when p_shift_id is null then null else v_shift.end_time end
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.rpc_submit_leave(p_leave_type_id uuid, p_start_date date, p_end_date date, p_reason text DEFAULT NULL::text, p_attachment_path text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_emp_id      uuid;
  v_company_id  uuid;
  v_approver    uuid;
  v_days        numeric(6, 2) := 0;
  v_cursor      date;
  v_year        integer := extract(year from p_start_date)::int;
  v_balance     public.leave_balances;
  v_request_id  uuid;
  v_emp_name    text;
begin
  v_emp_id := app.current_employee_id();
  if v_emp_id is null then
    raise exception 'Akun ini tidak terhubung ke data karyawan aktif.' using errcode = '42501';
  end if;

  if p_end_date < p_start_date then
    raise exception 'Tanggal selesai tidak boleh sebelum tanggal mulai.' using errcode = '22023';
  end if;

  select company_id, full_name into v_company_id, v_emp_name
  from public.employees where id = v_emp_id;

  -- hanya hari kerja yang dihitung
  v_cursor := p_start_date;
  while v_cursor <= p_end_date loop
    if app.is_working_day(v_company_id, v_emp_id, v_cursor) then
      v_days := v_days + 1;
    end if;
    v_cursor := v_cursor + 1;
  end loop;

  if v_days <= 0 then
    raise exception 'Rentang tanggal yang dipilih tidak mengandung hari kerja.' using errcode = '22023';
  end if;

  v_balance := app.ensure_leave_balance(v_company_id, v_emp_id, p_leave_type_id, v_year);

  -- Kunci baris saldo. Tanpa ini, dua pengajuan yang dikirim hampir bersamaan
  -- sama-sama membaca saldo lama dan sama-sama lolos pemeriksaan, sehingga
  -- saldo bisa menjadi minus.
  select * into v_balance
  from public.leave_balances
  where id = v_balance.id
  for update;

  if v_balance.remaining_days < v_days then
    raise exception 'Sisa cuti tidak mencukupi: tersedia % hari, dibutuhkan % hari.',
      v_balance.remaining_days, v_days using errcode = '45007';
  end if;

  -- snapshot atasan: atasan langsung, lalu kepala divisi, lalu HR
  select coalesce(e.supervisor_id, d.head_employee_id) into v_approver
  from public.employees e
  left join public.departments d on d.id = e.department_id
  where e.id = v_emp_id;

  if v_approver is null or v_approver = v_emp_id then
    select e2.id into v_approver
    from public.employees e2
    where e2.company_id = v_company_id
      and e2.is_active
      and e2.role in ('supervisor')
    order by (e2.role = 'supervisor') desc
    limit 1;
  end if;

  if v_approver is null then
    raise exception 'Belum ada atasan atau HR yang bisa menyetujui. Hubungi HR.' using errcode = '45008';
  end if;

  insert into public.leave_requests (
    company_id, employee_id, leave_type_id, approver_id,
    start_date, end_date, working_days, balance_year,
    reason, status, submitted_at, attachment_path
  ) values (
    v_company_id, v_emp_id, p_leave_type_id, v_approver,
    p_start_date, p_end_date, v_days, v_year,
    p_reason, 'pending', now(), p_attachment_path
  ) returning id into v_request_id;

  update public.leave_balances
     set pending_days = pending_days + v_days
   where id = v_balance.id;

  insert into public.leave_ledger (
    company_id, employee_id, leave_type_id, leave_request_id,
    balance_year, entry_type, days, note, created_by
  ) values (
    v_company_id, v_emp_id, p_leave_type_id, v_request_id,
    v_year, 'reserve', -v_days, 'Saldo ditahan saat pengajuan', auth.uid()
  );

  perform app.notify(
    v_company_id, 'user',
    (select user_id from public.employees where id = v_approver),
    'approval', 'Pengajuan cuti menunggu persetujuan',
    format('%s mengajukan cuti %s s.d. %s (%s hari kerja).', v_emp_name, p_start_date, p_end_date, v_days),
    'leave_requests', v_request_id
  );

  return jsonb_build_object(
    'status', 'ok',
    'leave_request_id', v_request_id,
    'working_days', v_days,
    'approver_id', v_approver,
    'remaining_days', v_balance.remaining_days - v_days
  );
end;
$function$
;

drop policy if exists shift_assignments_insert on public.shift_assignments;
create policy shift_assignments_insert on public.shift_assignments
  for insert to authenticated
  with check (
    company_id = app.current_company_id()
    and app.current_role() in ('supervisor', 'company_admin')
    and app.can_view_employee(employee_id)
  );

drop policy if exists shift_assignments_update on public.shift_assignments;
create policy shift_assignments_update on public.shift_assignments
  for update to authenticated
  using (
    company_id = app.current_company_id()
    and app.current_role() in ('supervisor', 'company_admin')
    and app.can_view_employee(employee_id)
  )
  with check (
    company_id = app.current_company_id()
    and app.current_role() in ('supervisor', 'company_admin')
    and app.can_view_employee(employee_id)
  );

drop policy if exists shift_assignments_delete on public.shift_assignments;
create policy shift_assignments_delete on public.shift_assignments
  for delete to authenticated
  using (
    company_id = app.current_company_id()
    and app.current_role() in ('supervisor', 'company_admin')
    and app.can_view_employee(employee_id)
  );

alter table public.employees drop constraint if exists employees_role_allowed;
alter table public.employees add constraint employees_role_allowed check (role in ('employee','supervisor'));

commit;
