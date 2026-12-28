-- Vigencia de los perfiles y test situacional dentro de Búsquedas de Personal.
-- Un perfil vence VIGENCIA_MESES meses después de vigente_desde (constante en dashboard.html y busquedas.html).
-- No borra ni modifica datos existentes: solo agrega columnas y completa vigente_desde con la fecha de postulación.

-- ===== Dashboard de Selección =====
alter table public.candidatos add column if not exists vigente_desde timestamptz;
update public.candidatos set vigente_desde = created_at where vigente_desde is null;
alter table public.candidatos alter column vigente_desde set default now();
alter table public.candidatos alter column vigente_desde set not null;

-- El formulario es público: la fecha de ingreso la pone siempre la base
create or replace function public.candidatos_vigencia()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.vigente_desde := now();
  return new;
end;
$$;
drop trigger if exists candidatos_vigencia on public.candidatos;
create trigger candidatos_vigencia before insert on public.candidatos for each row execute function public.candidatos_vigencia();

-- ===== Búsquedas de Personal =====
alter table public.busquedas add column if not exists test_tipo text check (test_tipo ~ '^[a-z]{1,30}$');
update public.busquedas set test_tipo = 'repartidor' where titulo = 'Operario Repartidor' and test_tipo is null;

alter table public.busquedas_candidatos
  add column if not exists vigente_desde timestamptz not null default now(),
  add column if not exists test_codigo uuid not null default gen_random_uuid(), -- va en el link personal del test
  add column if not exists test_enviado_en timestamptz,
  add column if not exists test_puntaje integer check (test_puntaje between 0 and 18),
  add column if not exists test_resultado text,
  add column if not exists test_detalle text,
  add column if not exists test_fecha timestamptz;
create unique index if not exists busquedas_candidatos_test_codigo_idx on public.busquedas_candidatos (test_codigo);

-- El test es público: con el código personal guarda solo el resultado, una sola vez y nunca sobre candidatos cerrados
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
  if p_puntaje is null or p_puntaje < 0 or p_puntaje > 18 then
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
revoke all on function public.registrar_test_busqueda(uuid, text, integer, text, text) from public;
grant execute on function public.registrar_test_busqueda(uuid, text, integer, text, text) to anon, authenticated;
