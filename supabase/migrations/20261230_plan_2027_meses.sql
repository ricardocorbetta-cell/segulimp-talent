-- Plan 2027 mes a mes: lo vendido cada mes del año anterior y del año del plan, por vendedor y por marca, con clientes que compraron y altas.
-- La plata va también a precios de fin del año anterior, para que la inflación no haga parecer que se llega. El cliente cuenta para el vendedor que hoy lo tiene.
create or replace function public.comercial_plan_meses(p_anio int) returns jsonb
language sql stable security definer set search_path to '' as $f$
  with ve as materialized (select public.comercial_ve_todo() as ok
  ), a as materialized (
    select clave, public.comercial_contenido(nombre) as c, clave like '~%' as rubro,
      case when proveedor ilike 'SPARTAN%' then 'S' when proveedor ilike 'UNILEVER%' then 'U' when proveedor ilike 'KIMBERLY%' then 'K' else 'O' end as m
    from public.comercial_articulos
  ), vc as materialized (  -- venta por cliente: está completa aunque falte el detalle por artículo
    select x.fecha, coalesce(x.cliente_id::text, x.cliente_clave) as cli, coalesce(c.vendedor_id, x.vendedor_id) as vend, x.importe
    from public.comercial_ventas_cliente x left join public.comercial_clientes c on c.id = x.cliente_id where (select ok from ve)
  ), va as materialized (
    select x.fecha, x.articulo_clave, x.cantidad, x.neto, coalesce(c.vendedor_id, x.vendedor_id) as vend, coalesce(x.cliente_id::text, x.cliente_clave) as cli,
      a.m, a.rubro, x.cantidad * coalesce(a.c, 0) as k
    from public.comercial_ventas_articulo x join a on a.clave = x.articulo_clave left join public.comercial_clientes c on c.id = x.cliente_id
    where x.fecha >= make_date(p_anio - 1, 1, 1) and x.fecha < make_date(p_anio + 1, 1, 1) and (select ok from ve)
  ), mes as (
    select date_trunc('month', fecha)::date as mes, vend, round(sum(importe)) as neto, count(distinct cli) filter (where importe > 0) as clientes
    from vc where fecha >= make_date(p_anio - 1, 1, 1) and fecha < make_date(p_anio + 1, 1, 1) group by 1, 2
  ), alta as (  -- alta: primera compra, o vuelve después de más de un año
    select date_trunc('month', fecha)::date as mes, vend, count(*) as altas from (
      select cli, vend, fecha, lag(fecha) over (partition by cli order by fecha) as antes from (select cli, max(vend) as vend, fecha from vc where importe > 0 group by cli, fecha) q) w
    where fecha >= make_date(p_anio - 1, 1, 1) and fecha < make_date(p_anio + 1, 1, 1) and (antes is null or fecha - antes > 365) group by 1, 2
  ), det as (  -- días con detalle por artículo de verdad (los que vinieron por rubro no sirven para medir marcas)
    select fecha from va group by fecha having sum(neto) filter (where not rubro) > sum(neto) * 0.5
  ), marca as (
    select date_trunc('month', fecha)::date as mes, m, vend, round(sum(k)) as vol, round(sum(neto)) as neto from va where m <> 'O' and fecha in (select fecha from det) group by 1, 2, 3
  ), fin as (select least(max(fecha), make_date(p_anio - 1, 12, 31)) as f from va
  ), precio as (
    select articulo_clave, sum(neto) / sum(cantidad) as p from va where not rubro and cantidad > 0 and neto > 0 and fecha <= (select f from fin) and fecha > (select f from fin) - 90 group by 1
  ), idx as (  -- cuánto costaría lo vendido ese mes a precios de fin del año anterior
    select date_trunc('month', fecha)::date as mes, m, sum(cant * p) as hoy, sum(neto) as neto
    from (select fecha, m, articulo_clave, sum(cantidad) as cant, sum(neto) as neto from va where not rubro group by 1, 2, 3 having sum(cantidad) > 0 and sum(neto) > 0) q join precio using (articulo_clave) group by 1, 2
  )
  select jsonb_build_object('anio', p_anio,
    'meses', (select jsonb_agg(z) from (select to_char(mes.mes, 'YYYY-MM') as mes, mes.vend as vendedor_id, neto, clientes, coalesce(altas, 0) as altas from mes left join alta on alta.mes = mes.mes and alta.vend is not distinct from mes.vend) z),
    'marcas', (select jsonb_agg(z) from (select to_char(mes, 'YYYY-MM') as mes, m, vend as vendedor_id, vol, neto from marca) z),
    'dias', (select jsonb_agg(z) from (select to_char(q.fecha, 'YYYY-MM') as mes, count(*) as dias, count(det.fecha) as detalle, max(q.fecha) as hasta
        from (select distinct fecha from vc where fecha >= make_date(p_anio - 1, 1, 1) and fecha < make_date(p_anio + 1, 1, 1)) q left join det using (fecha) group by 1 order by 1) z),
    'precios', (select jsonb_agg(z) from (select to_char(mes, 'YYYY-MM') as mes, m, round((hoy / neto)::numeric, 4) as idx from idx
        union all select to_char(mes, 'YYYY-MM'), 'T', round((sum(hoy) / sum(neto))::numeric, 4) from idx group by 1) z),
    'cartera', (select jsonb_agg(z) from (select vend as vendedor_id, count(distinct cli) as clientes from vc
        where importe > 0 and fecha > (select max(fecha) from vc) - 365 group by 1) z),
    'gestion', (select jsonb_agg(z) from (select to_char(semana, 'YYYY-MM') as mes, vendedor_id, sum(presupuestos_real) as presupuestos, sum(visitas_real) as visitas
        from public.comercial_actividades where semana >= make_date(p_anio - 1, 1, 1) and semana < make_date(p_anio + 1, 1, 1) and (select ok from ve) group by 1, 2) z),
    'reciente', (select jsonb_agg(z) from (select vendedor_id, sum(presupuestos_real) as presupuestos from public.comercial_actividades
        where semana < date_trunc('week', current_date)::date and semana >= date_trunc('week', current_date)::date - 28 and (select ok from ve) group by 1) z),
    'grandes', (select jsonb_agg(vol order by vol desc) from (select round(sum(k)) as vol from va where m = 'U' and fecha < make_date(p_anio, 1, 1) group by cli order by 1 desc limit 8) z)
  ) where (select ok from ve)
$f$;
revoke all on function public.comercial_plan_meses(int) from public, anon;
grant execute on function public.comercial_plan_meses(int) to authenticated;
