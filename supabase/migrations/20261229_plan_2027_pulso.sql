-- Plan 2027 con pulso comercial: la base suma precios de hoy, el resto de la venta, el ritmo de las últimas cuatro semanas y las gestiones hechas.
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
      coalesce(sum(v.k) filter (where v.w = 1 and v.m = 'O' and v.reemplazable), 0) as otras,
      coalesce(sum(v.neto) filter (where v.w = 1 and v.m = 'O' and v.reemplazable and v.k > 0), 0) as otras_neto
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
  ), tope as (
    select max(fecha) as f from public.comercial_ventas_articulo where (select public.comercial_ve_todo())
  ), rec as materialized (  -- ventas de los últimos 90 días cargados: precios de hoy y ritmo de las últimas cuatro semanas
    select x.fecha, x.articulo_clave, x.cantidad, x.neto, coalesce(c.vendedor_id, x.vendedor_id) as vend, coalesce(a.m, 'R') as m, x.cantidad * coalesce(a.c, 0) as k
    from public.comercial_ventas_articulo x left join a on a.clave = x.articulo_clave left join public.comercial_clientes c on c.id = x.cliente_id
    where x.fecha > (select f from tope) - 90 and (select public.comercial_ve_todo())
  ), pre as (  -- cuánto cuesta hoy lo mismo que se vendió en la base, artículo por artículo
    select b.m, sum(b.cant * n.precio) / nullif(sum(b.neto), 0) as idx
    from (select a.m, x.articulo_clave, sum(x.cantidad) as cant, sum(x.neto) as neto from public.comercial_ventas_articulo x join a on a.clave = x.articulo_clave
        where x.fecha <= p_hasta and x.fecha > (p_hasta - interval '1 year')::date and (select public.comercial_ve_todo()) group by 1, 2 having sum(x.cantidad) > 0 and sum(x.neto) > 0) b
    join (select articulo_clave, sum(neto) / sum(cantidad) as precio from rec where cantidad > 0 and neto > 0 group by 1) n using (articulo_clave) group by b.m
  ), dias as (  -- días de las últimas cuatro semanas con detalle por artículo (los que vinieron por rubro no sirven para medir marcas)
    select fecha from rec where fecha > (select f from tope) - 28 group by fecha having sum(neto) filter (where m <> 'R') > sum(neto) * 0.5
  )
  select jsonb_build_object(
    'hasta', p_hasta,
    'marcas', (select jsonb_agg(z) from (select m, round(sum(k1)) as vol, round(sum(k2)) as vol_ant, round(sum(n1)) as neto, round(sum(n2)) as neto_ant,
        count(*) filter (where k1 > 0 or n1 > 0) as clientes from cm group by m) z),
    'vendedores', (select jsonb_agg(z) from (select cm.m, cl.vend as vendedor_id, round(sum(k1)) as vol, round(sum(cm.n1)) as neto,
        count(*) filter (where cm.k1 > 0 or cm.n1 > 0) as clientes from cm join cl using (cli) group by 1, 2) z),
    'palancas', (select jsonb_agg(z) from (select pal.m, pal.t, cl.vend as vendedor_id, count(*) as clientes, round(sum(pal.k)::numeric, 1) as vol,
        round(sum(case when pal.t = 'reemplazo' then cl.otras_neto else 0 end)) as neto_otras
        from pal join cl using (cli) where btrim(cl.nombre) <> '' group by 1, 2, 3) z),
    'clientes', (select jsonb_agg(z) from (select m, t, nombre, vend as vendedor_id, round(k::numeric) as vol from (
        select pal.*, cl.nombre, cl.vend, row_number() over (partition by pal.m, pal.t, cl.vend order by pal.k desc, cl.n1 desc) as r from pal join cl using (cli) where btrim(cl.nombre) <> '') q where r <= 15 order by m, t, k desc) z),
    'precios', (select jsonb_object_agg(m, round(idx::numeric, 4)) from pre),
    'resto', (select jsonb_agg(z) from (select coalesce(c.vendedor_id, x.vendedor_id) as vendedor_id, round(sum(x.neto)) as neto
        from public.comercial_ventas_articulo x left join a on a.clave = x.articulo_clave left join public.comercial_clientes c on c.id = x.cliente_id
        where coalesce(a.m, 'O') = 'O' and x.fecha <= p_hasta and x.fecha > (p_hasta - interval '1 year')::date and (select public.comercial_ve_todo()) group by 1) z),
    'ultimas', (select jsonb_build_object('desde', min(fecha), 'hasta', max(fecha), 'dias', count(*),
        'filas', (select jsonb_agg(z) from (select case when m = 'R' then 'O' else m end as m, vend as vendedor_id, round(sum(k)) as vol, round(sum(neto)) as neto from rec where fecha in (select fecha from dias) group by 1, 2) z)) from dias),
    'gestion', (select jsonb_agg(z) from (select vendedor_id, count(*) as semanas, sum(visitas_real + llamadas_real + whatsapp_real + presupuestos_real + otras_real) as hechas
        from public.comercial_actividades where semana < date_trunc('week', current_date)::date and semana >= date_trunc('week', current_date)::date - 28 and (select public.comercial_ve_todo()) group by 1) z),
    'detalle', (select jsonb_agg(z) from (select to_char(x.fecha, 'YYYY-MM') as mes, count(distinct x.fecha) as dias, count(distinct x.fecha) filter (where x.articulo_clave like '~%') as dias_rubro
        from public.comercial_ventas_articulo x where x.fecha > (p_hasta - interval '1 year')::date and (select public.comercial_ve_todo()) group by 1 order by 1) z)
  )
  where public.comercial_ve_todo()
$f$;
