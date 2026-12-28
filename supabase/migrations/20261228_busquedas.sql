-- Búsquedas de Personal: ficha de puesto, criterios con pesos, ranking y seguimiento de cada candidato.
-- Solo agrega tablas nuevas; no modifica candidatos ni puestos.
-- Ver: es_equipo() = administrador, rrhh o consulta. Modificar: puede_editar_talento() = administrador o rrhh.
-- Los datos de fichas y candidatos se cargan en la base, nunca en este repositorio (es público).

create table if not exists public.busquedas (
  id bigint generated always as identity primary key,
  titulo text not null check (length(trim(titulo)) between 1 and 160),
  etapa text not null default 'Ficha de puesto' check (etapa in
    ('Ficha de puesto','Recepción de CV','Evaluación','Entrevistas','Prueba práctica','Verificaciones','Cerrada')),
  responsable text,
  ficha jsonb not null default '{}' check (jsonb_typeof(ficha) = 'object'),
  criterios jsonb not null default '[]' check (jsonb_typeof(criterios) = 'array'),
  excluyentes jsonb not null default '[]' check (jsonb_typeof(excluyentes) = 'array'),
  verificaciones jsonb not null default '[]' check (jsonb_typeof(verificaciones) = 'array'),
  documentos jsonb not null default '[]' check (jsonb_typeof(documentos) = 'array'),
  recomendacion text,
  creada_en timestamptz not null default now(),
  actualizada_en timestamptz not null default now()
);

create table if not exists public.busquedas_candidatos (
  id bigint generated always as identity primary key,
  busqueda_id bigint not null references public.busquedas(id) on delete cascade,
  candidato_id bigint references public.candidatos(id) on delete set null, -- si vino del Dashboard de Selección
  nombre text not null check (length(trim(nombre)) between 1 and 160),
  telefono text,
  localidad text,
  estudios text,
  licencia text,
  cursos text,
  experiencia text,
  ultimo_empleo text,
  herramientas text,
  disponibilidad text,
  excluyentes text not null default 'A verificar' check (excluyentes in ('Cumple','A verificar','No cumple')),
  excluyentes_detalle text,
  puntajes jsonb not null default '{}' check (jsonb_typeof(puntajes) = 'object'),        -- { id del criterio: 1 a 5 }
  fundamentos jsonb not null default '{}' check (jsonb_typeof(fundamentos) = 'object'),  -- { id del criterio: texto }
  alerta text not null default 'Medio' check (alerta in ('Bajo','Medio','Alto')),
  alerta_detalle text,
  validar text,
  etapa text not null default 'En evaluación' check (etapa in
    ('En evaluación','Entrevista','Prueba práctica','Verificaciones','Contratado','Descartado')),
  entrevista_fecha date,
  entrevista_notas text,
  prueba_notas text,
  verificado jsonb not null default '[]' check (jsonb_typeof(verificado) = 'array'),
  motivo_descarte text,
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  unique (busqueda_id, candidato_id)
);
create index if not exists busquedas_candidatos_busqueda_idx on public.busquedas_candidatos (busqueda_id);

create or replace function public.busquedas_tocar()
returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_table_name = 'busquedas' then new.actualizada_en := now(); else new.actualizado_en := now(); end if;
  return new;
end;
$$;
drop trigger if exists busquedas_tocar on public.busquedas;
create trigger busquedas_tocar before update on public.busquedas for each row execute function public.busquedas_tocar();
drop trigger if exists busquedas_candidatos_tocar on public.busquedas_candidatos;
create trigger busquedas_candidatos_tocar before update on public.busquedas_candidatos for each row execute function public.busquedas_tocar();

alter table public.busquedas enable row level security;
alter table public.busquedas_candidatos enable row level security;
revoke all on public.busquedas, public.busquedas_candidatos from anon;
grant select, insert, update, delete on public.busquedas, public.busquedas_candidatos to authenticated;

drop policy if exists "Equipo ve busquedas" on public.busquedas;
create policy "Equipo ve busquedas" on public.busquedas
  for select to authenticated using ((select public.es_equipo()));
drop policy if exists "Equipo gestiona busquedas" on public.busquedas;
create policy "Equipo gestiona busquedas" on public.busquedas
  for all to authenticated using ((select public.puede_editar_talento())) with check ((select public.puede_editar_talento()));
drop policy if exists "Equipo ve candidatos de busquedas" on public.busquedas_candidatos;
create policy "Equipo ve candidatos de busquedas" on public.busquedas_candidatos
  for select to authenticated using ((select public.es_equipo()));
drop policy if exists "Equipo gestiona candidatos de busquedas" on public.busquedas_candidatos;
create policy "Equipo gestiona candidatos de busquedas" on public.busquedas_candidatos
  for all to authenticated using ((select public.puede_editar_talento())) with check ((select public.puede_editar_talento()));
