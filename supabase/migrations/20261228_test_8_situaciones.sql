-- El test de repartidor pasa de 6 a 8 situaciones: el puntaje máximo sube de 18 a 24.
alter table public.busquedas_candidatos drop constraint if exists busquedas_candidatos_test_puntaje_check;
alter table public.busquedas_candidatos add constraint busquedas_candidatos_test_puntaje_check check (test_puntaje between 0 and 24);

create or replace function public.registrar_test(
  p_nombre text,
  p_puntaje integer,
  p_tier text,
  p_detalle text,
  p_tipo text default null
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id bigint;
begin
  if p_puntaje is null or p_puntaje < 0 or p_puntaje > 24 then
    raise exception 'Puntaje inválido';
  end if;
  if p_tier not in ('Avanza a entrevista', 'Evaluar con cautela', 'No avanza') then
    raise exception 'Resultado inválido';
  end if;
  if p_tipo is not null and p_tipo !~ '^[a-z]{1,30}$' then
    raise exception 'Tipo de test inválido';
  end if;

  select c.id into v_id
  from public.candidatos c
  where lower(trim(c.nombre)) = lower(trim(p_nombre))
    and c.puntaje_test is null
    and coalesce(c.etapa, '') not in ('Contratado', 'Descartado')
  order by c.created_at desc
  limit 1;

  if v_id is null then
    return false;
  end if;

  update public.candidatos
  set puntaje_test = p_puntaje,
      tier_test = p_tier,
      detalle_test = left(p_detalle, 1000),
      test_tipo = coalesce(p_tipo, test_tipo),
      etapa = 'Test completado'
  where id = v_id;

  return true;
end;
$$;

create or replace function public.registrar_test_busqueda(
  p_codigo uuid,
  p_nombre text,
  p_puntaje integer,
  p_tier text,
  p_detalle text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_puntaje is null or p_puntaje < 0 or p_puntaje > 24 then
    raise exception 'Puntaje inválido';
  end if;
  if p_tier is null or p_tier not in ('Avanza a entrevista', 'Evaluar con cautela', 'No avanza') then
    raise exception 'Resultado inválido';
  end if;

  update public.busquedas_candidatos
  set test_puntaje = p_puntaje,
      test_resultado = p_tier,
      test_detalle = left('Respondió: ' || left(trim(coalesce(p_nombre, '')), 160) || ' | ' || coalesce(p_detalle, ''), 1000),
      test_fecha = now()
  where test_codigo = p_codigo
    and test_puntaje is null
    and etapa not in ('Contratado', 'Descartado');

  return found;
end;
$$;
