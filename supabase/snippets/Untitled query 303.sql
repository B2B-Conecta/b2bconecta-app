select set_config('b2b.profile_privilege_ok', '1', true);

update public.profiles
set
  account_access_status = 'active',
  kyc_status = 'aprobado'
where id = 'c2000001-0000-4000-8000-000000000001'
returning id, role, account_access_status, kyc_status;