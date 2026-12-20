-- ============================================================
-- 0033_biometric_assertion.sql
-- Verifikasi sidik jari di server, bukan hanya cek data perangkat.
--
-- 1. Kolom assertion_expires_at: tanda bahwa assertion WebAuthn baru saja
--    diverifikasi oleh Edge Function webauthn-assert-verify.
-- 2. Trigger absensi menolak absen tanpa tanda tersebut, lalu memakainya
--    sekali (tanda langsung dihapus).
-- 3. Klien tidak boleh menulis langsung ke tabel sidik jari.
-- Aman dijalankan ulang.
-- ============================================================

begin;

alter table public.webauthn_credentials
  add column if not exists assertion_expires_at timestamptz;

create or replace function app.require_fresh_assertion()
returns trigger
language plpgsql
security definer
set search_path = 'public', 'pg_temp'
as $function$
declare
  v_require boolean;
  v_ok      boolean := false;
begin
  select coalesce(ap.require_biometric, true) into v_require
  from public.attendance_days d
  left join public.attendance_policies ap on ap.id = d.policy_id
  where d.id = new.attendance_day_id;

  if not coalesce(v_require, true) then
    return new;
  end if;

  if new.webauthn_credential_id is not null then
    update public.webauthn_credentials w
       set assertion_expires_at = null
     where w.id = new.webauthn_credential_id
       and w.employee_id = new.employee_id
       and w.revoked_at is null
       and w.assertion_expires_at is not null
       and w.assertion_expires_at > now();
    v_ok := found;
    if v_ok then
      new.webauthn_verified := true;
    end if;
  end if;

  if not v_ok then
    raise exception 'Verifikasi sidik jari/Face ID tidak valid. Daftarkan dan verifikasi perangkat ini lebih dulu.'
      using errcode = '45004';
  end if;

  return new;
end;
$function$;

comment on function app.require_fresh_assertion() is
  'Wajibkan assertion WebAuthn yang baru diverifikasi server untuk setiap absen.';

drop trigger if exists trg_attendance_events_biometric on public.attendance_events;
create trigger trg_attendance_events_biometric
  before insert on public.attendance_events
  for each row execute function app.require_fresh_assertion();

revoke insert, update, delete on public.webauthn_credentials from authenticated, anon;
revoke insert, update, delete on public.webauthn_challenges from authenticated, anon;

commit;
