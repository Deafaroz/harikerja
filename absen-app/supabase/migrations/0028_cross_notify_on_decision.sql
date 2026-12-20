-- Notifikasi silang saat persetujuan diputuskan:
-- - Jika HR yang memutuskan, beri tahu atasan langsung dan kepala divisi karyawan.
-- - Jika atasan/divisi yang memutuskan, beri tahu semua HR aktif.
-- Tetap satu tingkat persetujuan.

create or replace function public.rpc_decide_leave(
  p_request_id uuid,
  p_approve boolean,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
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
        and e.role in ('hr_admin', 'supervisor')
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
$function$;

create or replace function public.rpc_decide_overtime(
  p_request_id uuid,
  p_approve boolean,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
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
        and e.role in ('hr_admin', 'supervisor')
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

$function$;
