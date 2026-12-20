-- ============================================================
-- 0032_supervisor_can_punch.sql
-- Supervisor juga bisa absen, walaupun is_attendee = false.
-- Aman dijalankan ulang.
-- ============================================================

begin;

create or replace function app.block_non_attendee_punch()
returns trigger
language plpgsql
security definer
set search_path = 'public', 'pg_temp'
as $function$
declare
  v_attendee boolean;
  v_name     text;
  v_role     text;
begin
  select e.is_attendee, e.full_name, e.role into v_attendee, v_name, v_role
  from public.employees e
  where e.id = new.employee_id;

  /* Supervisor (HR) selalu boleh absen. */
  if v_role = 'supervisor' then
    return new;
  end if;

  if v_attendee is not null and not v_attendee then
    raise exception 'Akun % tidak ikut absensi. Admin perusahaan dapat menyalakan "ikut absen" di halaman karyawan bila memang perlu.', v_name
      using errcode = '45012';
  end if;

  return new;
end;
$function$;

comment on function app.block_non_attendee_punch() is
  'Blokir absen untuk karyawan non-peserta absen. Supervisor selalu boleh absen.';

commit;
