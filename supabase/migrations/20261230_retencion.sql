-- Experiencia Segulimp: dónde se caen los clientes, medido con las ventas cargadas. Solo para quien ve todo el equipo
create or replace function public.comercial_retencion() returns jsonb
language sql stable security definer set search_path to '' as $f$
  with ve as materialized (select public.comercial_ve_todo() as ok
  ), dia as materialized (  -- un renglón por cliente y día de compra
    select coalesce(cliente_id::text, cliente_clave) as cli, max(cliente_id) as cliente_id, fecha, sum(importe) as imp
    from public.comercial_ventas_cliente where (select ok from ve) group by 1, 3 having sum(importe) > 0
  ), h as (select max(fecha) as f, min(fecha) as d from dia
  ), g as materialized (
    select cli, cliente_id, fecha, imp, lead(fecha) over w as sig, row_number() over w as n from dia window w as (partition by cli order by fecha)
  ), c as materialized (
    select cli, max(cliente_id) as cliente_id, count(*) as compras, min(fecha) as pri, max(fecha) as ult, min(sig) filter (where n = 1) as seg,
      percentile_cont(0.5) within group (order by sig - fecha) as cada, coalesce(sum(imp) filter (where fecha > (select f from h) - 365), 0) as anio,
      bool_or(fecha > (select f from h) - 730 and fecha <= (select f from h) - 365) as antes
    from g group by 1
  ), nue as (select * from c where pri >= (select d from h) + 180 and pri < (select f from h) - 180   -- clientes nuevos con seis meses de historia
  ), atr as (select * from c where compras >= 5 and (select f from h) - ult > 2 * greatest(cada, 7) and (select f from h) - ult <= 180
  )
  select jsonb_build_object('hasta', (select f from h),
    'habia', (select count(*) from c where antes), 'siguen', (select count(*) from c where antes and anio > 0), 'entraron', (select count(*) from c where not antes and anio > 0),
    'cada', (select percentile_cont(0.5) within group (order by cada) from c where compras >= 5 and anio > 0),
    'vuelve', (select jsonb_agg(z order by dias) from (select dias, count(*) as casos, round(100.0 * count(*) filter (where sig - fecha <= dias + 180) / count(*)) as pct
        from g, (values (30), (60), (90), (180), (365)) l(dias) where fecha <= (select f from h) - dias - 180 and (sig is null or sig - fecha > dias) group by 1) z),
    'segunda', (select jsonb_agg(z order by dias) from (select dias, count(*) as casos, round(100.0 * count(*) filter (where seg - pri <= dias) / count(*)) as pct from nue, (values (30), (60), (90), (180)) l(dias) group by 1) z),
    'una', (select count(*) from nue where compras = 1), 'nuevos', (select count(*) from nue),
    'sin_comprar', (select jsonb_agg(z order by k) from (select width_bucket((select f from h) - ult, array[31, 61, 91, 181]) as k, count(*) as clientes, round(sum(anio)) as anio from c where anio > 0 group by 1) z),
    'habituales', (select count(*) from c where compras >= 5 and (select f from h) - ult <= 180), 'atrasados', (select count(*) from atr), 'atrasados_anio', (select round(sum(anio)) from atr),
    'lista', (select jsonb_agg(z) from (select a.cliente_id, coalesce(k.nombre, regexp_replace(a.cli, '^~', '')) as nombre, k.vendedor_id, round(a.cada::numeric) as cada, (select f from h) - a.ult as dias, round(a.anio) as anio
        from atr a left join public.comercial_clientes k on k.id = a.cliente_id order by a.anio desc limit 40) z)
  ) where (select ok from ve)
$f$;
revoke all on function public.comercial_retencion() from public, anon;
grant execute on function public.comercial_retencion() to authenticated;
