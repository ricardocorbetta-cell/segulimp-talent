-- Plan anual por marca: volumen por artículo, base de 12 meses por vendedor y lugares de donde puede salir el crecimiento.
-- Las metas de las marcas y los escenarios se guardan en comercial_plan_anual (no van en este archivo: el repo es público).

-- Litros o kilos que trae un artículo, leídos de su nombre (1 litro se toma como 1 kilo).
create or replace function public.comercial_contenido(p_nombre text) returns numeric
language sql immutable set search_path to '' as $f$
  select case
    when p_nombre ~* 'x\s*\d+\s*unid' and p_nombre ~* '\d+\s*(ml|gr)\M'
      then substring(p_nombre from '(?i)x\s*(\d+)\s*unid')::numeric * substring(p_nombre from '(?i)(\d+)\s*(?:ml|gr)\M')::numeric / 1000
    when p_nombre ~* '\d\s*kg(rs?)?\M'
      then replace(substring(p_nombre from '(?i)(\d+(?:[.,]\d+)?)\s*kg(?:rs?)?\M'), ',', '.')::numeric
    when p_nombre ~* '\d\s*(l|lt|lts|ltr|ltrs|litros)\M'
      then replace(substring(p_nombre from '(?i)(\d+(?:[.,]\d+)?)\s*(?:l|lt|lts|ltr|ltrs|litros)\M'), ',', '.')::numeric
    when p_nombre ~* '\d\s*(ml|cc|cm3|gr?|grs)\M'
      then replace(substring(p_nombre from '(?i)(\d+(?:[.,]\d+)?)\s*(?:ml|cc|cm3|grs?|g)\M'), ',', '.')::numeric / 1000
  end
$f$;

create table if not exists public.comercial_plan_anual (
  anio integer primary key check (anio between 2026 and 2100),
  datos jsonb not null default '{}'::jsonb,
  actualizado_por uuid default auth.uid(),
  actualizado_en timestamptz not null default now()
);
alter table public.comercial_plan_anual enable row level security;
revoke all on public.comercial_plan_anual from anon, authenticated;
grant select, insert, update on public.comercial_plan_anual to authenticated;
create policy comercial_plan_anual_select on public.comercial_plan_anual for select to authenticated using ((select public.comercial_ve_todo()));
create policy comercial_plan_anual_insert on public.comercial_plan_anual for insert to authenticated with check ((select public.comercial_es_admin()));
create policy comercial_plan_anual_update on public.comercial_plan_anual for update to authenticated using ((select public.comercial_es_admin())) with check ((select public.comercial_es_admin()));

-- Base del plan: los 12 meses que terminan en p_hasta contra los 12 anteriores. El cliente cuenta para el vendedor que hoy lo tiene.
create or replace function public.comercial_plan_base(p_hasta date) returns jsonb
language sql stable security definer set search_path to '' as $f$
  with a as materialized (
    select clave, public.comercial_contenido(nombre) as c,
      case when proveedor ilike 'SPARTAN%' then 'S' when proveedor ilike 'UNILEVER%' then 'U' when proveedor ilike 'KIMBERLY%' then 'K' else 'O' end as m,
      rubro ~* '^papel' as papel,
      (rubro ~* '^(desinfectantes|desengras|ceras|lavander|jabones para manos|cuidado de (ba|coc|ropa|pisos))'
        and coalesce(proveedor, '') !~* '^(hypred|leolor)') as reemplazable
    from public.comercial_articulos where clave not like '~%'      -- sin las cargas que vinieron solo por rubro
  ), v as (
    select coalesce(x.cliente_id::text, x.cliente_clave) as cli, x.cliente_id, x.cliente_clave, x.vendedor_id, x.fecha, x.neto,
      a.m, a.papel, a.reemplazable, x.cantidad * coalesce(a.c, 0) as k,
      case when x.fecha > (p_hasta - interval '1 year')::date then 1 else 2 end as w
    from public.comercial_ventas_articulo x join a on a.clave = x.articulo_clave
    where x.fecha <= p_hasta and x.fecha > (p_hasta - interval '2 years')::date and (select public.comercial_ve_todo())
  ), cl as (
    select v.cli, coalesce(max(c.nombre), regexp_replace(max(v.cliente_clave), '^~', '')) as nombre,
      case when max(v.cliente_id) is null then (array_agg(v.vendedor_id order by v.fecha desc))[1] else max(c.vendedor_id) end as vend,
      count(distinct date_trunc('month', v.fecha)) filter (where v.w = 1) as meses,
      coalesce(sum(v.neto) filter (where v.w = 1), 0) as n1,
      coalesce(sum(v.neto) filter (where v.w = 1 and v.papel), 0) as papel,
      coalesce(sum(v.k) filter (where v.w = 1 and v.m = 'O' and v.reemplazable), 0) as otras
    from v left join public.comercial_clientes c on c.id = v.cliente_id group by v.cli
  ), cm as (
    select cli, m, coalesce(sum(k) filter (where w = 1), 0) as k1, coalesce(sum(k) filter (where w = 2), 0) as k2,
      coalesce(sum(neto) filter (where w = 1), 0) as n1, coalesce(sum(neto) filter (where w = 2), 0) as n2
    from v where m <> 'O' group by cli, m
  ), med as (
    select cm.m, percentile_cont(0.5) within group (order by cm.k1) as med
    from cm join cl using (cli) where cm.k1 > 0 and cl.meses >= 6 group by cm.m
  ), pal as (
    -- dejaron: compraban la marca el año anterior y ahora no
    select cm.m, 'dejaron' as t, cm.cli, cm.k2 as k from cm join cl using (cli) where cm.m in ('S', 'U') and cm.k1 <= 0 and cm.k2 > 0
    union all  -- bajaron: compran al menos un sexto menos que el año anterior
    select cm.m, 'bajaron', cm.cli, cm.k2 - cm.k1 from cm where cm.m in ('S', 'U') and cm.k1 > 0 and cm.k2 > cm.k1 * 1.2
    union all  -- reemplazo: hoy nos compran esos productos en otra marca
    select 'U', 'reemplazo', cl.cli, cl.otras from cl where cl.otras > 0
    union all  -- papel: nos compran papel seguido y nada de Unilever
    select 'U', 'papel', cl.cli, med.med from cl join med on med.m = 'U' where cl.papel > 0 and cl.meses >= 6
      and not exists (select 1 from cm where cm.cli = cl.cli and cm.m = 'U' and (cm.k1 > 0 or cm.k2 > 0))
    union all  -- sumar: compran seguido y nunca llevaron Spartan en estos dos años
    select 'S', 'sumar', cl.cli, med.med from cl join med on med.m = 'S' where cl.meses >= 6 and cl.n1 > 0
      and not exists (select 1 from cm where cm.cli = cl.cli and cm.m = 'S' and (cm.k1 > 0 or cm.k2 > 0))
  )
  select jsonb_build_object(
    'hasta', p_hasta,
    'marcas', (select jsonb_agg(z) from (select m, round(sum(k1)) as vol, round(sum(k2)) as vol_ant, round(sum(n1)) as neto, round(sum(n2)) as neto_ant,
        count(*) filter (where k1 > 0 or n1 > 0) as clientes from cm group by m) z),
    'vendedores', (select jsonb_agg(z) from (select cm.m, cl.vend as vendedor_id, round(sum(k1)) as vol, round(sum(cm.n1)) as neto,
        count(*) filter (where cm.k1 > 0 or cm.n1 > 0) as clientes from cm join cl using (cli) group by 1, 2) z),
    'palancas', (select jsonb_agg(z) from (select pal.m, pal.t, cl.vend as vendedor_id, count(*) as clientes, round(sum(pal.k)::numeric, 1) as vol
        from pal join cl using (cli) where btrim(cl.nombre) <> '' group by 1, 2, 3) z),
    'clientes', (select jsonb_agg(z) from (select m, t, nombre, vend as vendedor_id, round(k::numeric) as vol from (
        select pal.*, cl.nombre, cl.vend, row_number() over (partition by pal.m, pal.t order by pal.k desc, cl.n1 desc) as r from pal join cl using (cli) where btrim(cl.nombre) <> '') q where r <= 25 order by m, t, k desc) z),
    'detalle', (select jsonb_agg(z) from (select to_char(x.fecha, 'YYYY-MM') as mes, count(distinct x.fecha) as dias, count(distinct x.fecha) filter (where x.articulo_clave like '~%') as dias_rubro
        from public.comercial_ventas_articulo x where x.fecha > (p_hasta - interval '1 year')::date and (select public.comercial_ve_todo()) group by 1 order by 1) z)
  )
  where public.comercial_ve_todo()
$f$;
revoke all on function public.comercial_plan_base(date) from public, anon;
grant execute on function public.comercial_plan_base(date) to authenticated;
revoke all on function public.comercial_contenido(text) from public, anon;
grant execute on function public.comercial_contenido(text) to authenticated;
