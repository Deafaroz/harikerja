-- ============================================================
-- 0036_geofence_messages.sql
-- Perbaikan pesan geofence pada rpc_punch:
--   - GPS tidak terbaca -> pesan jelas, bukan "0 meter".
--   - Titik cabang belum diatur -> pesan jelas.
--   - Cek jarak hanya jika koordinat cabang tersedia.
-- Aman dijalankan ulang.
-- ============================================================

begin;

DO $$
DECLARE def text;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO def
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public' AND p.proname = 'rpc_punch';

  def := replace(def,
    '  if v_branch.id is not null and p_latitude is not null and p_longitude is not null
     and v_branch.latitude is not null and v_branch.longitude is not null then
    v_distance := app.haversine_m(p_latitude, p_longitude, v_branch.latitude, v_branch.longitude);
    v_inside := v_distance <= v_branch.geofence_radius_m;
  end if;',
    '  if v_branch.id is not null and v_branch.latitude is not null and v_branch.longitude is not null
     and (p_latitude is null or p_longitude is null) then
    raise exception ''Lokasi GPS tidak terbaca. Aktifkan izin lokasi lalu coba lagi.''
      using errcode = ''45003'';
  end if;

  if v_branch.id is not null and p_latitude is not null and p_longitude is not null
     and v_branch.latitude is not null and v_branch.longitude is not null then
    v_distance := app.haversine_m(p_latitude, p_longitude, v_branch.latitude, v_branch.longitude);
    v_inside := v_distance <= v_branch.geofence_radius_m;
  end if;');

  def := replace(def,
    '  if coalesce(v_policy.require_geofence, true) and v_branch.id is null and v_visit_id is null then',
    '  if coalesce(v_policy.require_geofence, true) and (v_branch.id is null or v_branch.latitude is null or v_branch.longitude is null) and v_visit_id is null then');

  def := replace(def,
    '  if coalesce(v_policy.require_geofence, true) and v_branch.id is not null
     and not coalesce(v_inside, false) and v_visit_id is null then',
    '  if coalesce(v_policy.require_geofence, true) and v_branch.id is not null
     and v_branch.latitude is not null and v_branch.longitude is not null
     and not coalesce(v_inside, false) and v_visit_id is null then');

  EXECUTE def;
END $$;

commit;