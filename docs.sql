-- Mi Seguro · Documentos de las pólizas (PDF de póliza, certificado de cobertura, cupones y endosos)
-- Correr en Supabase → SQL Editor DESPUÉS de app.sql. Se puede volver a correr sin problema.
-- La oficina sube los PDF desde el portal (Oficina → App de asegurados → Subir documentos).
-- El asegurado ve solo los documentos de las pólizas que tiene vigentes en la última cartera publicada.

-- 1) Carpeta privada para los PDF. Cada archivo se guarda como  SM/<póliza>/<archivo>.pdf  o  EN/<póliza>/<archivo>.pdf
insert into storage.buckets (id, name, public) values ('documentos', 'documentos', false) on conflict (id) do nothing;

-- 2) Lista de documentos
create table if not exists public.app_docs (
  id         uuid primary key default gen_random_uuid(),
  cia        text not null check (cia in ('SM', 'EN')),
  poliza     text not null,
  tipo       text not null check (tipo in ('poliza', 'certificado', 'cupon', 'endoso')),
  nombre     text not null default '',      -- nombre original del archivo
  asegurado  text not null default '',      -- cómo figura en la cartera (para buscar en el portal)
  path       text not null unique,
  subido_por uuid default auth.uid(),
  creado     timestamptz not null default now()
);
create index if not exists app_docs_pol on public.app_docs (cia, poliza);

-- 3) Las pólizas vigentes del asegurado que está conectado, como 'SM/12345'
create or replace function public.app_mis_polizas() returns text[]
language sql stable security definer set search_path = public as $$
  with a as (select * from app_asegurados where id = auth.uid() and activo),
  ult as (select compania, max(periodo) per from reportes where tipo = 'cartera' group by compania)
  select coalesce(array_agg(distinct (case when g.compania = 'Segurometal' then 'SM' else 'EN' end) || '/' || (g.datos ->> 'p')), '{}')
  from registros g join ult u on u.compania = g.compania and u.per = g.periodo, a
  where g.tipo = 'cartera' and (g.datos ->> 't' = any(a.nombres) or g.datos ->> 'p' = any(a.polizas));
$$;
grant execute on function public.app_mis_polizas() to authenticated;

alter table public.app_docs enable row level security;
drop policy if exists app_docs_ver on public.app_docs;
create policy app_docs_ver on public.app_docs for select to authenticated
  using ((select public.es_admin()) or cia || '/' || poliza = any((select public.app_mis_polizas())::text[]));
drop policy if exists app_docs_admin on public.app_docs;
create policy app_docs_admin on public.app_docs for all to authenticated
  using ((select public.es_admin())) with check ((select public.es_admin()));
grant select, insert, update, delete on public.app_docs to authenticated;

drop policy if exists documentos_admin on storage.objects;
create policy documentos_admin on storage.objects for all to authenticated
  using (bucket_id = 'documentos' and (select public.es_admin()))
  with check (bucket_id = 'documentos' and (select public.es_admin()));
drop policy if exists documentos_asegurado on storage.objects;
create policy documentos_asegurado on storage.objects for select to authenticated
  using (bucket_id = 'documentos' and (storage.foldername(name))[1] || '/' || (storage.foldername(name))[2] = any((select public.app_mis_polizas())::text[]));

-- 4) Para el portal: todas las pólizas de la última cartera de cada compañía (para reconocer de quién es cada PDF)
create or replace function public.polizas_vigentes() returns table (cia text, p text, t text, r text)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.es_admin() then raise exception 'Solo la oficina'; end if;
  return query
    with ult as (select compania, max(periodo) per from reportes where tipo = 'cartera' group by compania)
    select distinct (case when g.compania = 'Segurometal' then 'SM' else 'EN' end), g.datos ->> 'p', g.datos ->> 't', g.datos ->> 'r'
    from registros g join ult u on u.compania = g.compania and u.per = g.periodo where g.tipo = 'cartera';
end $$;
grant execute on function public.polizas_vigentes() to authenticated;

-- 5) La app lee los documentos junto con el resto de sus datos
create or replace function public.app_docs_mios() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'cia', case when d.cia = 'SM' then 'Segurometal' else 'El Norte' end,
           'p', d.poliza, 'tipo', d.tipo, 'path', d.path, 'fecha', d.creado) order by d.creado desc), '[]')
  from app_docs d where d.cia || '/' || d.poliza = any(public.app_mis_polizas());
$$;
grant execute on function public.app_docs_mios() to authenticated;

notify pgrst, 'reload schema';
