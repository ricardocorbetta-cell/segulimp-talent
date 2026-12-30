-- Mapa de prospección: dónde captar clientes (zona x segmento) y a quién visitar cada semana.
-- Lugares: OpenStreetMap (ODbL). Tamaño del mercado: establecimientos con empleo registrado, CEP XXI (Secretaría de Industria), 2022.
-- Los datos de clientes salen de las tablas comercial_; acá no va ninguno.

create table if not exists public.prospeccion_segmentos (
  id text primary key, nombre text not null, orden int not null, solo_medianos boolean not null default false, activo boolean not null default true, gancho text);
create table if not exists public.prospeccion_zonas (
  id text primary key, nombre text not null, lat double precision not null, lng double precision not null, radio_km numeric not null, orden int not null, alias text[] not null default '{}');
create table if not exists public.prospeccion_zona_vendedor (
  zona text not null references public.prospeccion_zonas(id) on delete cascade, vendedor_id bigint not null references public.comercial_vendedores(id) on delete cascade,
  lng_desde double precision, lng_hasta double precision, primary key (zona, vendedor_id));
create table if not exists public.prospeccion_mercado (
  zona text not null references public.prospeccion_zonas(id) on delete cascade, segmento text not null references public.prospeccion_segmentos(id) on delete cascade,
  chicos int not null default 0, medianos int not null default 0, primary key (zona, segmento));
create table if not exists public.prospeccion_clientes (   -- segmento elegido a mano: manda sobre lo que deduce el sistema
  cliente_id bigint primary key references public.comercial_clientes(id) on delete cascade, segmento text not null references public.prospeccion_segmentos(id),
  usuario uuid default auth.uid(), actualizado_en timestamptz not null default now());
create table if not exists public.prospeccion_lugares (
  id text primary key, nombre text not null, tipo text, segmento text not null references public.prospeccion_segmentos(id), zona text not null references public.prospeccion_zonas(id),
  lat double precision not null, lng double precision not null, telefono text, direccion text, web text, razon text,
  estatal boolean not null default false, cadena boolean not null default false,
  cliente_id bigint references public.comercial_clientes(id) on delete set null,       -- ya es cliente (o prospecto cargado)
  descarte text, descartado_por uuid, descartado_en timestamptz, visto_en timestamptz not null default now());
create index if not exists prospeccion_lugares_zona on public.prospeccion_lugares (zona, segmento);
create index if not exists prospeccion_lugares_cliente on public.prospeccion_lugares (cliente_id);
create table if not exists public.prospeccion_semana (
  semana date not null, vendedor_id bigint not null references public.comercial_vendedores(id) on delete cascade, orden int not null,
  lugar_id text references public.prospeccion_lugares(id) on delete cascade, cliente_id bigint references public.comercial_clientes(id) on delete cascade,
  motivo text, puntaje numeric, estado text not null default 'pendiente' check (estado in ('pendiente','tomado','descartado')), estado_en timestamptz,
  primary key (semana, vendedor_id, orden));
create unique index if not exists prospeccion_semana_lugar on public.prospeccion_semana (semana, lugar_id);
create unique index if not exists prospeccion_semana_cliente on public.prospeccion_semana (semana, cliente_id);

do $$ declare t text; begin
  foreach t in array array['prospeccion_segmentos','prospeccion_zonas','prospeccion_zona_vendedor','prospeccion_mercado','prospeccion_clientes','prospeccion_lugares','prospeccion_semana'] loop
    execute format('alter table public.%I enable row level security', t);          -- sin políticas: solo se entra por las funciones
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop; end $$;

insert into public.comercial_config (clave, valor) values ('prospeccion_nuevos_semana', '7'), ('prospeccion_recuperar_semana', '3') on conflict (clave) do nothing;

insert into public.prospeccion_segmentos (id, nombre, orden, solo_medianos) values
  ('petro', 'Petróleo, energía y obras', 1, true), ('industria', 'Industria y alimentos', 2, true), ('salud', 'Salud', 3, false), ('publico', 'Sector público', 4, false),
  ('hotel', 'Hotelería', 5, false), ('lavadero', 'Lavaderos y lavanderías', 6, false), ('gastro', 'Gastronomía', 7, false), ('super', 'Supermercados', 8, false),
  ('educacion', 'Educación', 9, false), ('transporte', 'Transporte y estaciones de servicio', 10, true), ('limpieza', 'Empresas de limpieza y distribuidores', 11, false),
  ('clubes', 'Clubes, gremios e instituciones', 12, false)
on conflict (id) do nothing;

insert into public.prospeccion_zonas (id, nombre, lat, lng, radio_km, orden, alias) values
  ('nqn','Neuquén capital',-38.952,-68.075,12,1,'{neuquen,neuquen capital}'), ('plo','Plottier',-38.95,-68.235,9,2,'{plottier}'), ('cip','Cipolletti',-38.934,-67.99,6,3,'{cipolletti}'),
  ('cen','Centenario',-38.83,-68.135,8,4,'{centenario}'), ('ane','Añelo',-38.353,-68.789,20,5,'{anelo}'), ('rin','Rincón de los Sauces',-37.39,-68.93,25,6,'{rincon de los sauces}'),
  ('cut','Cutral Co y Plaza Huincul',-38.935,-69.215,15,7,'{cutral co,plaza huincul}'), ('zap','Zapala',-38.90,-70.065,20,8,'{zapala}'), ('roc','General Roca',-39.033,-67.583,14,9,'{general roca,gral roca}'),
  ('sma','San Martín de los Andes',-40.157,-71.353,16,10,'{san martin de los andes}'), ('jun','Junín de los Andes',-39.95,-71.07,14,11,'{junin de los andes}'), ('vla','Villa La Angostura',-40.76,-71.65,18,12,'{villa la angostura}'),
  ('sen','Senillosa',-39.01,-68.43,10,13,'{senillosa,arroyito}'), ('cho','Villa El Chocón',-39.26,-68.78,12,14,'{villa el chocon}'), ('vis','Vista Alegre',-38.73,-68.17,7,15,'{vista alegre,vista alegre norte,vista alegre sur}'),
  ('cha','San Patricio del Chañar',-38.62,-68.30,12,16,'{san patricio del chanar,el chanar}'), ('sal','Cinco Saltos',-38.82,-68.06,6,17,'{cinco saltos}'), ('cor','Cordero y Campo Grande',-38.73,-68.09,7,18,'{contralmirante cordero,campo grande,sargento vidal,villa manzano}'),
  ('oro','Fernández Oro',-38.955,-67.925,5,19,'{fernandez oro}'), ('all','Allen',-38.977,-67.827,9,20,'{allen}'), ('hue','Cervantes a Huergo',-39.07,-67.27,10,21,'{cervantes,mainque,ingeniero huergo}'),
  ('reg','Villa Regina',-39.10,-67.08,14,22,'{villa regina}'), ('cat','Catriel y 25 de Mayo',-37.83,-67.76,20,23,'{catriel,colonia 25 de mayo,veinticinco de mayo}'), ('but','Buta Ranquil',-37.05,-69.87,20,24,'{buta ranquil}'),
  ('cmal','Chos Malal',-37.38,-70.27,20,25,'{chos malal}'), ('and','Andacollo y Huinganco',-37.18,-70.67,20,26,'{andacollo,huinganco}'), ('lon','Loncopué',-38.07,-70.61,15,27,'{loncopue}'), ('cav','Caviahue y Copahue',-37.87,-71.05,15,28,'{caviahue,copahue}'),
  ('laj','Las Lajas',-38.53,-70.37,12,29,'{las lajas,bajada del agrio}'), ('alu','Aluminé',-39.24,-70.92,18,30,'{}'), ('peh','Villa Pehuenia',-38.88,-71.17,18,31,'{villa pehuenia,villa pehuena,moquehue}'),
  ('pic','Picún Leufú',-39.52,-69.29,20,32,'{picun leufu,picun feufu}'), ('pda','Piedra del Águila',-40.05,-70.08,20,33,'{piedra del aguila}')
on conflict (id) do nothing;

-- Tamaño del mercado por zona y segmento: establecimientos con empleo registrado, 2022 (chicos: hasta 9 personas; medianos: 10 o más)
insert into public.prospeccion_mercado (zona, segmento, chicos, medianos) values
  ('all','clubes',17,1), ('all','educacion',2,3), ('all','gastro',9,4), ('all','hotel',3,0), ('all','industria',19,10), ('all','limpieza',5,1), ('all','petro',29,6), ('all','salud',17,1), ('all','super',10,4), ('all','transporte',45,11), ('alu','clubes',4,0), ('alu','educacion',0,1), ('alu','gastro',4,0), ('alu','hotel',10,0), ('alu','industria',2,0), ('alu','lavadero',1,0), ('alu','limpieza',3,0), ('alu','petro',2,0), ('alu','salud',2,0), ('alu','super',14,0), ('alu','transporte',3,0), ('and','clubes',1,0), ('and','gastro',2,0), ('and','hotel',1,0), ('and','industria',1,0), ('and','limpieza',2,0), ('and','petro',1,1), ('and','salud',1,0), ('and','super',4,0), ('and','transporte',4,1), ('ane','clubes',3,0), ('ane','gastro',7,0), ('ane','hotel',8,2), ('ane','industria',12,14), ('ane','lavadero',0,1), ('ane','limpieza',5,0), ('ane','petro',28,23), ('ane','salud',1,2), ('ane','super',7,2), ('ane','transporte',17,4), ('but','hotel',1,0), ('but','industria',1,0), ('but','petro',2,2), ('but','salud',1,0), ('but','super',3,0), ('but','transporte',1,0), ('cat','clubes',19,3), ('cat','gastro',19,3), ('cat','hotel',5,1), ('cat','industria',24,8), ('cat','limpieza',5,0), ('cat','petro',55,40), ('cat','salud',15,0), ('cat','super',26,3), ('cat','transporte',63,9), ('cav','clubes',0,1), ('cav','gastro',1,0), ('cav','hotel',4,0), ('cav','super',1,0), ('cen','clubes',15,2), ('cen','educacion',6,2), ('cen','gastro',20,3), ('cen','hotel',2,0), ('cen','industria',37,9), ('cen','limpieza',8,2), ('cen','petro',51,27), ('cen','salud',24,2), ('cen','super',18,4), ('cen','transporte',60,14), ('cha','clubes',1,0), ('cha','educacion',1,0), ('cha','gastro',7,2), ('cha','industria',2,4), ('cha','limpieza',1,0), ('cha','petro',5,3), ('cha','super',6,0), ('cha','transporte',6,0), ('cho','clubes',0,1), ('cho','gastro',0,2), ('cho','hotel',1,0), ('cho','petro',3,2), ('cho','transporte',1,0), ('cip','clubes',117,17), ('cip','educacion',16,21), ('cip','gastro',91,22), ('cip','hotel',10,3), ('cip','industria',119,25), ('cip','lavadero',2,0), ('cip','limpieza',27,4), ('cip','petro',137,50), ('cip','salud',79,12), ('cip','super',50,12), ('cip','transporte',175,45), ('cmal','clubes',10,0), ('cmal','gastro',14,0), ('cmal','hotel',4,2), ('cmal','industria',5,0), ('cmal','limpieza',6,0), ('cmal','petro',11,4), ('cmal','salud',13,0), ('cmal','super',13,7), ('cmal','transporte',14,3), ('cor','transporte',1,0), ('cut','clubes',31,6), ('cut','educacion',11,0), ('cut','gastro',37,3), ('cut','hotel',6,2), ('cut','industria',24,4), ('cut','limpieza',7,1), ('cut','petro',55,39), ('cut','salud',36,1), ('cut','super',28,7), ('cut','transporte',92,13), ('hue','clubes',7,0), ('hue','gastro',8,1), ('hue','industria',4,3), ('hue','petro',7,0), ('hue','salud',5,0), ('hue','super',3,1), ('hue','transporte',13,1), ('jun','clubes',9,1), ('jun','educacion',4,3), ('jun','gastro',8,1), ('jun','hotel',9,0), ('jun','industria',11,2), ('jun','lavadero',1,0), ('jun','limpieza',2,0), ('jun','petro',14,2), ('jun','salud',7,0), ('jun','super',16,3), ('jun','transporte',11,3), ('laj','clubes',2,0), ('laj','gastro',3,0), ('laj','industria',4,0), ('laj','limpieza',1,0), ('laj','petro',4,0), ('laj','salud',3,0), ('laj','super',4,1), ('laj','transporte',3,1), ('lon','clubes',2,1), ('lon','gastro',1,0), ('lon','hotel',9,0), ('lon','industria',1,1), ('lon','salud',1,0), ('lon','super',3,2), ('lon','transporte',9,0), ('nqn','clubes',309,48), ('nqn','educacion',65,46), ('nqn','gastro',245,84), ('nqn','hotel',35,19), ('nqn','industria',324,105), ('nqn','lavadero',12,1), ('nqn','limpieza',90,26), ('nqn','petro',485,257), ('nqn','salud',272,66), ('nqn','super',135,38), ('nqn','transporte',492,142), ('oro','clubes',4,0), ('oro','educacion',0,1), ('oro','gastro',10,0), ('oro','hotel',1,0), ('oro','industria',7,4), ('oro','petro',8,3), ('oro','salud',3,0), ('oro','super',7,2), ('oro','transporte',8,1), ('pda','clubes',3,0), ('pda','gastro',3,1), ('pda','hotel',4,0), ('pda','industria',4,1), ('pda','limpieza',1,0), ('pda','petro',5,2), ('pda','salud',1,0), ('pda','super',3,0), ('pda','transporte',2,3), ('peh','clubes',0,1), ('peh','gastro',2,0), ('peh','hotel',2,0), ('peh','industria',1,0), ('peh','super',3,1), ('peh','transporte',1,0), ('pic','clubes',1,0), ('pic','gastro',1,0), ('pic','hotel',1,0), ('pic','industria',1,0), ('pic','petro',4,0), ('pic','super',4,0), ('pic','transporte',4,2), ('plo','clubes',33,4), ('plo','educacion',6,5), ('plo','gastro',26,2), ('plo','hotel',5,2), ('plo','industria',29,6), ('plo','lavadero',2,1), ('plo','limpieza',5,4), ('plo','petro',57,26), ('plo','salud',20,2), ('plo','super',27,4), ('plo','transporte',78,20), ('reg','clubes',30,4), ('reg','educacion',0,12), ('reg','gastro',28,1), ('reg','hotel',2,1), ('reg','industria',33,20), ('reg','limpieza',7,1), ('reg','petro',43,12), ('reg','salud',29,5), ('reg','super',26,5), ('reg','transporte',78,12), ('rin','clubes',11,4), ('rin','educacion',4,0), ('rin','gastro',11,3), ('rin','hotel',11,3), ('rin','industria',24,6), ('rin','lavadero',3,0), ('rin','limpieza',9,0), ('rin','petro',41,31), ('rin','salud',5,1), ('rin','super',11,5), ('rin','transporte',58,9), ('roc','clubes',95,20), ('roc','educacion',10,7), ('roc','gastro',81,11), ('roc','hotel',10,2), ('roc','industria',64,24), ('roc','lavadero',3,0), ('roc','limpieza',30,4), ('roc','petro',121,49), ('roc','salud',95,14), ('roc','super',33,14), ('roc','transporte',209,28), ('sal','clubes',19,2), ('sal','educacion',1,1), ('sal','gastro',18,1), ('sal','hotel',3,0), ('sal','industria',15,3), ('sal','limpieza',4,3), ('sal','petro',30,8), ('sal','salud',20,2), ('sal','super',12,6), ('sal','transporte',27,0), ('sen','clubes',3,0), ('sen','educacion',0,1), ('sen','hotel',1,0), ('sen','industria',5,1), ('sen','limpieza',1,0), ('sen','petro',6,2), ('sen','salud',1,0), ('sen','super',5,0), ('sen','transporte',8,1), ('sma','clubes',48,6), ('sma','educacion',6,5), ('sma','gastro',84,28), ('sma','hotel',106,10), ('sma','industria',26,10), ('sma','lavadero',5,0), ('sma','limpieza',10,1), ('sma','petro',63,8), ('sma','salud',28,9), ('sma','super',25,6), ('sma','transporte',49,13), ('vis','clubes',2,0), ('vis','educacion',1,0), ('vis','gastro',1,1), ('vis','industria',6,2), ('vis','limpieza',3,0), ('vis','petro',11,5), ('vis','salud',3,0), ('vis','super',2,0), ('vis','transporte',7,1), ('vla','clubes',17,1), ('vla','educacion',3,3), ('vla','gastro',47,7), ('vla','hotel',77,15), ('vla','industria',13,3), ('vla','lavadero',3,0), ('vla','limpieza',5,0), ('vla','petro',28,12), ('vla','salud',16,0), ('vla','super',13,3), ('vla','transporte',19,4), ('zap','clubes',29,3), ('zap','educacion',4,0), ('zap','gastro',19,0), ('zap','hotel',2,2), ('zap','industria',16,3), ('zap','lavadero',1,0), ('zap','limpieza',14,0), ('zap','petro',15,16), ('zap','salud',19,4), ('zap','super',21,7), ('zap','transporte',34,8)
on conflict (zona, segmento) do update set chicos = excluded.chicos, medianos = excluded.medianos;

-- ---------- Ayudas de texto ----------
create or replace function public.prospeccion_llano(p text) returns text language sql immutable set search_path to '' as $f$
  select btrim(regexp_replace(translate(lower(coalesce(p, '')), 'áéíóúüñàèìòùç', 'aeiouunaeiouc'), '[^a-z0-9&]+', ' ', 'g'))
$f$;
-- Nombre comparable: sin forma jurídica ni palabras sueltas
create or replace function public.prospeccion_clave(p text) returns text language sql immutable set search_path to '' as $f$
  select btrim(regexp_replace(regexp_replace(regexp_replace(' ' || regexp_replace(public.prospeccion_llano(p), '\m([a-z]) (?=[a-z]\M)', '\1', 'g') || ' ',
    '\m(sociedad anonima|sociedad de responsabilidad limitada|sociedad por acciones simplificada|en formacion|soc en formacion|sa|srl|sas|sacif\w*|saic\w*|ltda|limitada|sh|sociedad)\M', ' ', 'g'),
    '\m(de|del|la|el|los|las|y|e|lo)\M', ' ', 'g'), '\s+', ' ', 'g'))
$f$;
-- Zona de un cliente. ALUMINE es lo que trae el sistema cuando no cargaron la localidad: solo vale si el nombre también lo dice
create or replace function public.prospeccion_zona(p_localidad text, p_nombre text) returns text language sql stable security definer set search_path to '' as $f$
  select coalesce(
    (select z.id from public.prospeccion_zonas z where public.prospeccion_llano(p_localidad) = any(z.alias) limit 1),
    (select z.id from public.prospeccion_zonas z, unnest(z.alias || case when z.id = 'alu' then '{alumine}'::text[] else '{}' end) a
      where a <> 'allen' and a not like 'neuquen%' and (' ' || public.prospeccion_llano(p_nombre) || ' ') like '% ' || a || ' %' order by length(a) desc limit 1),
    (select 'nqn' where public.prospeccion_llano(p_nombre) ~ '(municipalidad|hospital provincial) (de )?neuquen'))
$f$;
create or replace function public.prospeccion_zona_punto(p_lat double precision, p_lng double precision) returns text language sql stable security definer set search_path to '' as $f$
  select id from (select id, radio_km, sqrt(power((lat - p_lat) * 111, 2) + power((lng - p_lng) * 86.5, 2)) as d from public.prospeccion_zonas) z where d <= radio_km + 3 order by d limit 1
$f$;
-- Segmento según cómo se llama. Devuelve null si el nombre no lo dice (personas, siglas)
create or replace function public.prospeccion_segmento_nombre(p text) returns text language sql immutable set search_path to '' as $f$
  with n as (select ' ' || public.prospeccion_llano(p) || ' ' as t)
  select case
    when t ~ '(lavander|lavadero|laverap|lavarap|tintorer|laundry)' and t !~ '(auto|car wash)' then 'lavadero'
    when t ~ '(hospital|clinica|sanatorio|policlinic|salud|medic[ao]|medicina|laboratorio|odonto|dental|cardiolog|radiolog|diagnostico|imagenes|geriatri|farmaci|drogueria|kinesio|traumato|hematolog|consultorio|oftalm|dialisis|maternidad|cancer|especialidades med|endocrin)' then 'salud'
    when t ~ '(municipalidad|ministerio|subsecretaria|secretaria|policia|legislatura|tribunal|gobierno|comision de fomento|concejo deliberante|consejo prov|vialidad|epas| ente prov|poder judicial|penitenci|bomberos|casino de (sold|subof|ofic)|ejercito|gendarmeria|instituto (municipal|prov|de seguridad social|seguridad social|nacional)|banco nacion|fiscalia|defensoria| dir(eccion)? (gral|general|prov|adm))' then 'publico'
    when t ~ '(colegio|escuela|jardin |universi|educaci|maternal|guarderia|instituto (tecnolog|de ensen|de formac|superior)| cpem | ipet | itc )' then 'educacion'
    when t ~ '(hotel|hoster|hospedaje|cabana|hostal|residencial|posada|lodge|termas|resort|suites|casino|alojamiento)' then 'hotel'
    when t ~ '(limpi|limp |clean|higiene|distribui|distribuc|papelera)' then 'limpieza'
    when t ~ '(gastro|resto|restaur|parrilla| bar |cafe |coffee|pizz|burger|hambur|panader|panific|pasteler| pan |masa madre|helad|catering|gourmet|sushi|comidas|rotiser|cervec|beer|brew|grill|sabores|delicias|confiter|vianda|sandwich|empanada|lomit| chef |bakery|bread|churr|rolls|bodegon|cantina|food)' then 'gastro'
    when t ~ '(supermer|autoservicio|minimercado|mini mercado|mercado|almacen|despensa|mayorista|cooperativa obrera|la anonima|ganadera|carnic|verduler|kiosco|proveeduria)' then 'super'
    when t ~ '(transport|expreso|logisti|combustible|estacion de serv| gnc|automotor|camion|remis| taxi|neumatic|cargo |repuestos| trans |axion)' then 'transporte'
    when t ~ '(petro|oil| o&g| gas |energ|perforac|hidrocarb|oleoduct|ingenier|construc|montaj|industriales|metalurg|inspeccion|electri|torneria|hormig|obras|housing|minera|aislac|consorcios)' then 'petro'
    when t ~ '(frigorif|bodega|vinedo|vinos|alimentos|alimenta|lacteo|avicol|granja|agro|empaque|jugos|embotell|aguas |fabrica| hielo|plastic)' then 'industria'
    when t ~ '(club|gimnas| fit|fitness|deport|sindicato|mutual|asociacion| asoc |iglesia|camping|padel|circulo|fundacion|consorcio| cooperativa| coop )' then 'clubes'
  end from n
$f$;
-- Segmento según la etiqueta de OpenStreetMap
create or replace function public.prospeccion_segmento_tipo(p_tipo text, p_nombre text) returns text language sql immutable set search_path to '' as $f$
  select case
    when p_tipo ~ '(laundry|dry_cleaning)' then 'lavadero'
    when p_tipo ~ '(amenity:(hospital|clinic|doctors|dentist|social_facility|nursing_home)|healthcare:)' then 'salud'
    when p_tipo ~ '(tourism:|leisure:resort|amenity:casino)' then 'hotel'
    when p_tipo ~ '(amenity:(restaurant|cafe|bar|pub|fast_food|ice_cream|food_court|events_venue|nightclub)|shop:(bakery|pastry)|craft:(brewery|caterer))' then 'gastro'
    when p_tipo ~ '(amenity:(school|kindergarten|university|college)|educational_institution)' then 'educacion'
    when p_tipo ~ 'craft:cleaning' or public.prospeccion_segmento_nombre(p_nombre) = 'limpieza' then 'limpieza'
    when p_tipo ~ 'shop:(supermarket|wholesale|mall|department_store)' then 'super'
    when p_tipo ~ '(amenity:(fuel|bus_station)|shop:car|logistics|industrial:(transport|vehicle_depot|warehouse))' then 'transporte'
    when p_tipo ~ '(amenity:(townhall|fire_station|prison|courthouse|police)|office:government|water_works|wastewater|water_utility)' then 'publico'
    when p_tipo ~ '(leisure:|club:|office:union)' then 'clubes'
    when p_tipo ~ '(oil|gas|refinery|electrical|energy|construction|machine|metal|welding|concrete)' then 'petro'
    when p_tipo ~ '(winery|food|agri|slaughter|beverages|cider|packing|factory|man_made:works)' then coalesce(nullif(public.prospeccion_segmento_nombre(p_nombre), 'clubes'), 'industria')
    when p_tipo ~ '(industrial|office:company)' then coalesce(public.prospeccion_segmento_nombre(p_nombre), 'petro')
  end
$f$;
-- Los que compran por un organismo central no se visitan de a uno
create or replace function public.prospeccion_es_estatal(p_tipo text, p_nombre text, p_razon text) returns boolean language sql immutable set search_path to '' as $f$
  select (public.prospeccion_llano(p_razon) ~ '(ministerio|gobierno|municipal|presidencia|consejo provincial|universidad nacional|poder judicial|policia)' and p_tipo !~ 'townhall')
    or (p_tipo ~ '(school|kindergarten|college|healthcare|clinic|doctors|hospital)' and public.prospeccion_llano(p_nombre) ~ '( n [0-9]| no [0-9]|^(escuela|jardin|cpem|esrn|epet|cet|cem|centro provincial|centro de salud|caps|puesto sanitario|posta sanitaria|sala de salud|hospital)( |$).*([0-9]|salud|caps|primaria|provincial|integrado|area|sanitari|rural|especial))' and public.prospeccion_llano(p_nombre) !~ '(privad|san |santa |instituto)')
    or p_tipo ~ '(fire_station|office:government|police|courthouse|water_works|wastewater)'
$f$;

-- ---------- Clientes con zona y segmento ----------
-- Zona y segmento que se deducen del nombre: se guardan y solo se recalculan los clientes nuevos o cambiados
create table if not exists public.prospeccion_deducido (cliente_id bigint primary key references public.comercial_clientes(id) on delete cascade, firma text not null, zona text, segmento text, clave text);
alter table public.prospeccion_deducido enable row level security;
revoke all on public.prospeccion_deducido from anon, authenticated;
create or replace function public.prospeccion_deducir() returns int language plpgsql security definer set search_path to '' as $f$
declare n int;
begin
  insert into public.prospeccion_deducido (cliente_id, firma, zona, segmento, clave)
  select c.id, f.firma, public.prospeccion_zona(c.localidad, c.nombre), coalesce(public.prospeccion_segmento_nombre(c.rubro), public.prospeccion_segmento_nombre(c.nombre)), public.prospeccion_clave(c.nombre)
  from public.comercial_clientes c cross join lateral (select md5(concat_ws('|', c.nombre, c.localidad, c.rubro)) as firma) f
  where not exists (select 1 from public.prospeccion_deducido d where d.cliente_id = c.id and d.firma = f.firma)
  on conflict (cliente_id) do update set firma = excluded.firma, zona = excluded.zona, segmento = excluded.segmento, clave = excluded.clave, cruzado = false;
  get diagnostics n = row_count;
  return n;
end $f$;
revoke all on function public.prospeccion_deducir() from public, anon, authenticated;

create or replace function public.prospeccion_base() returns table (cliente_id bigint, nombre text, zona text, segmento text, origen text, vendedor_id bigint, ultima date, neto_anio numeric, dias int, total numeric, primera date)
language sql stable security definer set search_path to '' as $f$
  with v as materialized (
    select x.cliente_id, max(x.fecha) filter (where x.importe > 0) as ultima, min(x.fecha) as primera, sum(x.importe) as total,
      sum(x.importe) filter (where x.fecha > h.f - 365) as neto_anio, count(distinct x.fecha) filter (where x.fecha > h.f - 365 and x.importe > 0) as dias
    from public.comercial_ventas_cliente x, (select max(fecha) as f from public.comercial_ventas_cliente) h where x.cliente_id is not null group by 1
  ), mix as materialized (   -- si el nombre no dice nada, lo que compra sí
    select q.cliente_id, sum(neto) filter (where rubro ilike 'LAVANDERIA INDUSTRIAL%') / nullif(sum(neto), 0) as lav
    from (select a.cliente_id, r.rubro, sum(a.neto) as neto from public.comercial_ventas_articulo a join public.comercial_articulos r on r.clave = a.articulo_clave
      where a.cliente_id is not null and a.fecha > (select max(fecha) - 365 from public.comercial_ventas_articulo) group by 1, 2 having sum(a.neto) > 0) q group by 1
  ), lug as materialized (select l.cliente_id, min(l.segmento) as segmento from public.prospeccion_lugares l where l.cliente_id is not null group by 1)
  select c.id, c.nombre, d.zona,
    coalesce(m.segmento, d.segmento, lug.segmento, case when mix.lav >= .4 then 'lavadero' end),
    case when m.segmento is not null then 'elegido' when d.segmento is not null then 'nombre' when lug.segmento is not null then 'mapa' when mix.lav >= .4 then 'compras' end,
    c.vendedor_id, coalesce(v.ultima, c.ultima_venta), coalesce(v.neto_anio, 0), coalesce(v.dias, 0)::int, coalesce(v.total, 0), v.primera
  from public.comercial_clientes c left join public.prospeccion_deducido d on d.cliente_id = c.id left join v on v.cliente_id = c.id left join public.prospeccion_clientes m on m.cliente_id = c.id
    left join lug on lug.cliente_id = c.id left join mix on mix.cliente_id = c.id
$f$;
revoke all on function public.prospeccion_base() from public, anon, authenticated;

-- Lugares para captar: los que no son clientes y los que están cargados en el sistema pero no compran hace un año. Uno solo por cliente
create or replace function public.prospeccion_libres() returns setof public.prospeccion_lugares language sql stable security definer set search_path to '' as $f$
  select l.* from public.prospeccion_lugares l where l.cliente_id is null and l.descarte is null and not l.estatal and not l.cadena
  union all
  select (x.l).* from (select distinct on (l.cliente_id) l from public.prospeccion_lugares l join public.comercial_clientes c on c.id = l.cliente_id
    where l.descarte is null and not l.estatal and not l.cadena and not coalesce(c.es_prospecto, false)
      and not exists (select 1 from public.comercial_ventas_cliente v where v.cliente_id = c.id and v.importe > 0 and v.fecha > (select max(fecha) - 365 from public.comercial_ventas_cliente))
    order by l.cliente_id, (l.telefono is null), l.id) x
$f$;
revoke all on function public.prospeccion_libres() from public, anon, authenticated;

-- ---------- Tablero: zona x segmento ----------
-- faltan = clientes para llegar, en cada zona, a la cobertura de referencia de ese segmento (la mejor entre las zonas con 20 o más establecimientos)
create or replace function public.prospeccion_celdas() returns table (zona text, segmento text, clientes int, neto numeric, mercado int, lugares int, con_telefono int, referencia numeric, faltan int, valor numeric)
language sql stable security definer set search_path to '' as $f$
  with b as materialized (select * from public.prospeccion_base() where segmento is not null and neto_anio > 0),
  v as (select segmento, case when count(*) >= 5 then percentile_cont(.5) within group (order by neto_anio) else least(percentile_cont(.5) within group (order by neto_anio), (select percentile_cont(.5) within group (order by neto_anio) from b)) end as mediana from b group by 1),   -- con menos de 5 clientes, la muestra no alcanza: se usa el valor general si es menor
  c as (select b.zona, b.segmento, count(*)::int as clientes, sum(b.neto_anio) as neto, count(*) filter (where not coalesce(l.estatal, false))::int as privados
    from b left join lateral (select true as estatal where public.prospeccion_es_estatal('', b.nombre, b.nombre) or b.segmento = 'publico') l on true where b.zona is not null group by 1, 2),
  m as (select k.zona, k.segmento, case when s.solo_medianos then k.medianos else k.chicos + k.medianos end as n from public.prospeccion_mercado k join public.prospeccion_segmentos s on s.id = k.segmento),
  l as (select zona, segmento, count(*)::int as n, count(telefono)::int as tel from public.prospeccion_libres() group by 1, 2),
  r as (select m.segmento, max(least(1, coalesce(c.privados, 0)::numeric / m.n)) as ref from m left join c using (zona, segmento) where m.n >= 20 group by 1)
  select z.id, s.id, coalesce(c.clientes, 0), coalesce(c.neto, 0), coalesce(m.n, 0), coalesce(l.n, 0), coalesce(l.tel, 0), round(r.ref, 4),
    greatest(0, round(coalesce(m.n, 0) * coalesce(r.ref, 0)) - coalesce(c.privados, 0))::int, round(v.mediana)
  from public.prospeccion_zonas z cross join public.prospeccion_segmentos s
    left join c on c.zona = z.id and c.segmento = s.id left join m on m.zona = z.id and m.segmento = s.id left join l on l.zona = z.id and l.segmento = s.id left join r on r.segmento = s.id left join v on v.segmento = s.id
  where s.activo
$f$;
revoke all on function public.prospeccion_celdas() from public, anon, authenticated;

insert into public.prospeccion_zona_vendedor (zona, vendedor_id, lng_desde, lng_hasta)
select x.zona, x.v, x.d, x.h from (values
  ('nqn',1,null::double precision,-68.078::double precision), ('plo',1,null,null), ('sen',1,null,null), ('cho',1,null,null), ('cut',1,null,null), ('zap',1,null,null), ('pda',1,null,null), ('pic',1,null,null), ('peh',1,null,null),
  ('cen',2,null,null), ('sal',2,null,null), ('ane',2,null,null), ('rin',2,null,null), ('cha',2,null,null), ('vis',2,null,null), ('cor',2,null,null),
  ('nqn',3,-68.078,null), ('cip',3,null,null), ('oro',3,null,null), ('all',3,null,null), ('roc',3,null,null), ('reg',3,null,null), ('hue',3,null,null),
  ('nqn',4,null,null), ('nqn',5,null,null)) as x(zona, v, d, h) join public.comercial_vendedores w on w.id = x.v
on conflict do nothing;

-- ---------- Lugares: carga y cruce con los clientes ----------
-- Solo se comparan los lugares nuevos con todos los clientes y los clientes nuevos con todos los lugares
alter table public.prospeccion_lugares add column if not exists clave text, add column if not exists clave_razon text, add column if not exists cruzado boolean not null default false;
alter table public.prospeccion_deducido add column if not exists cruzado boolean not null default false;
create or replace function public.prospeccion_cruzar() returns int language plpgsql security definer set search_path to '' as $f$
declare n int;
begin
  perform public.prospeccion_deducir();
  with l as materialized (select id, zona, cruzado, clave as kn, clave_razon as kr from public.prospeccion_lugares where cliente_id is null),
  c as materialized (select d.cliente_id, d.clave, d.zona, d.cruzado from public.prospeccion_deducido d where length(d.clave) >= 5),
  x as (
    select l.id, c.cliente_id, 1 as o from l join c on c.clave = l.kr where not (l.cruzado and c.cruzado)
    union all select l.id, c.cliente_id, 2 from l join c on c.clave = l.kn and (c.zona is null or c.zona = l.zona) where not (l.cruzado and c.cruzado)
    union all select l.id, c.cliente_id, 3 from l join c on c.zona = l.zona and length(l.kn) >= 10 and l.kn like '% %' and position(' ' || l.kn || ' ' in ' ' || c.clave || ' ') > 0 where not (l.cruzado and c.cruzado)
    union all select l.id, c.cliente_id, 4 from l join c on c.zona = l.zona and length(c.clave) >= 10 and c.clave like '% %' and position(' ' || c.clave || ' ' in ' ' || l.kn || ' ') > 0 where not (l.cruzado and c.cruzado)
  ), b as (select distinct on (id) id, cliente_id from x order by id, o, cliente_id)
  update public.prospeccion_lugares p set cliente_id = b.cliente_id from b where p.id = b.id;
  get diagnostics n = row_count;
  update public.prospeccion_lugares set cruzado = true where not cruzado;
  update public.prospeccion_deducido set cruzado = true where not cruzado;
  return n;
end $f$;
revoke all on function public.prospeccion_cruzar() from public, anon, authenticated;

-- p_filas: [[id, nombre, "clave:valor+clave:valor", lat, lng, teléfono, dirección, web, razón social], …]
create or replace function public.prospeccion_cargar(p_filas jsonb) returns jsonb language plpgsql security definer set search_path to '' as $f$
declare n int;
begin
  insert into public.prospeccion_lugares as p (id, nombre, tipo, segmento, zona, lat, lng, telefono, direccion, web, razon, estatal, cadena, clave, clave_razon)
  select distinct on (r.id) r.id, r.nombre, r.tipo, r.seg, r.zona, r.lat, r.lng, r.tel, r.dir, r.web, r.razon, public.prospeccion_es_estatal(r.tipo, r.nombre, r.razon) or r.seg = 'publico' and r.tipo !~ 'townhall',
    public.prospeccion_llano(r.nombre || ' ' || coalesce(r.razon, '')) ~ '(la anonima|carrefour|changomas|walmart|jumbo|disco|mcdonald|burger king|mostaza|ypf|shell|axion|puma|farmacity|starbucks|subway|grido|banco )', public.prospeccion_clave(r.nombre), public.prospeccion_clave(r.razon)
  from (select left(f->>0, 40) as id, left(f->>1, 160) as nombre, left(f->>2, 200) as tipo, (f->>3)::float8 as lat, (f->>4)::float8 as lng, nullif(left(f->>5, 60), '') as tel, nullif(left(f->>6, 160), '') as dir,
      nullif(left(f->>7, 200), '') as web, nullif(left(f->>8, 160), '') as razon, public.prospeccion_segmento_tipo(f->>2, f->>1) as seg, public.prospeccion_zona_punto((f->>3)::float8, (f->>4)::float8) as zona
    from jsonb_array_elements(p_filas) f where length(btrim(coalesce(f->>1, ''))) >= 3) r
  where r.seg is not null and r.zona is not null
  on conflict (id) do update set nombre = excluded.nombre, tipo = excluded.tipo, segmento = excluded.segmento, zona = excluded.zona, lat = excluded.lat, lng = excluded.lng, telefono = coalesce(excluded.telefono, p.telefono),
    direccion = coalesce(excluded.direccion, p.direccion), web = coalesce(excluded.web, p.web), razon = excluded.razon, estatal = excluded.estatal, cadena = excluded.cadena, visto_en = now(),
    clave = excluded.clave, clave_razon = excluded.clave_razon, cruzado = p.cruzado and p.clave is not distinct from excluded.clave and p.clave_razon is not distinct from excluded.clave_razon;
  get diagnostics n = row_count;
  return jsonb_build_object('lugares', n);
end $f$;
revoke all on function public.prospeccion_cargar(jsonb) from public, anon, authenticated;

create or replace function public.prospeccion_importar(p_filas jsonb, p_fin boolean default false) returns jsonb language plpgsql security definer set search_path to '' as $f$
declare r jsonb;
begin
  if not coalesce(public.comercial_es_admin(), false) then raise exception 'Solo un administrador puede actualizar los lugares.'; end if;
  if jsonb_array_length(p_filas) > 3000 then raise exception 'Demasiados lugares en un solo envío.'; end if;
  r := public.prospeccion_cargar(p_filas);
  if p_fin then
    r := r || jsonb_build_object('ya_clientes', public.prospeccion_cruzar());
    insert into public.comercial_config (clave, valor) values ('prospeccion_actualizado', public.comercial_hoy()::text) on conflict (clave) do update set valor = excluded.valor;
  end if;
  return r;
end $f$;

-- ---------- Lista semanal ----------
-- Cada lunes, el primero que entra la genera para todos. Lugares nuevos: valor esperado = lo que gasta por año un cliente de ese segmento x cuántos vuelven a comprar,
-- más peso si tiene teléfono y si la zona está lejos de su cobertura posible. Como mucho 2 del mismo segmento; no se repite un lugar en 8 semanas.
create or replace function public.prospeccion_generar(p_semana date) returns int language plpgsql security definer set search_path to '' as $f$
declare v_nuevos int; v_rec int; v_total int := 0; i int; r record; v_id text; v_mot text; v_pts numeric; v_ord int; v_tope int;
begin
  perform pg_advisory_xact_lock(hashtext('prospeccion_semana'));
  if exists (select 1 from public.prospeccion_semana where semana = p_semana) or not exists (select 1 from public.prospeccion_lugares) then return 0; end if;
  select coalesce(max(valor) filter (where clave = 'prospeccion_nuevos_semana'), '7')::int, coalesce(max(valor) filter (where clave = 'prospeccion_recuperar_semana'), '3')::int into v_nuevos, v_rec from public.comercial_config;
  perform public.prospeccion_cruzar();
  drop table if exists pg_temp.psel; drop table if exists pg_temp.pcli;
  create temp table psel on commit drop as
    with rec as (select segmento, (count(*) filter (where dias >= 2) + 2)::numeric / (count(*) + 4) as vuelve, count(*) as n from public.prospeccion_base() where segmento is not null and neto_anio > 0 group by 1)
    select l.id, l.zona, l.segmento, l.lng, l.nombre, md5(l.id || p_semana::text) as des, case when k.id is not null and not public.comercial_en_pileta(k) then k.vendedor_id end as de,
      coalesce(c.valor, 0) * coalesce(rec.vuelve, .5) * case when l.telefono is not null then 1.3 else 1 end * case when k.id is not null then 1.2 else 1 end * (1 + least(c.faltan, 20) / 20.0)
        * case when l.tipo ~ '(hospital|hotel|supermarket|laundry|university|industrial:|works|wholesale|mall)' then 1.25 when l.tipo ~ '(guest_house|chalet|dentist|doctors)' then .6 else 1 end as pts,
      case when c.faltan > 0 then format('%s en %s: %s de los %s registrados nos %s. Hay lugar para sumar %s.', s.nombre, z.nombre, case when c.clientes = 0 then 'ninguno' else c.clientes::text end, c.mercado, case when c.clientes > 1 then 'compran' else 'compra' end, c.faltan)
        else format('%s en %s: %s.', s.nombre, z.nombre, case c.clientes when 0 then 'todavía no tenemos clientes' when 1 then 'hoy tenemos 1 cliente' else 'hoy tenemos ' || c.clientes || ' clientes' end) end
        || case when k.id is not null then ' Ya está cargado en el sistema como ' || btrim(k.nombre, ' ,') || coalesce(', última compra ' || to_char(k.ultima_venta, 'MM/YYYY'), ', sin compras') || '.' else '' end as motivo
    from public.prospeccion_libres() l join public.prospeccion_celdas() c on c.zona = l.zona and c.segmento = l.segmento join public.prospeccion_zonas z on z.id = l.zona join public.prospeccion_segmentos s on s.id = l.segmento
      left join rec on rec.segmento = l.segmento left join public.comercial_clientes k on k.id = l.cliente_id
    where not exists (select 1 from public.prospeccion_semana p where p.lugar_id = l.id and p.semana > p_semana - 56);
  create index on pg_temp.psel (pts desc, des); analyze pg_temp.psel;
  for i in 1..v_nuevos loop      -- por vueltas, para que los que comparten zona se repartan parejo
    for r in select id from public.comercial_vendedores where activo and es_vendedor order by (id + i) % 7, id loop
      select p.id, p.motivo, p.pts into v_id, v_mot, v_pts from pg_temp.psel p join public.prospeccion_zona_vendedor zv on zv.zona = p.zona and zv.vendedor_id = r.id
        where (p.de is null or p.de = r.id or not exists (select 1 from public.comercial_vendedores w where w.id = p.de and w.activo and w.es_vendedor)) and (zv.lng_desde is null or p.lng >= zv.lng_desde) and (zv.lng_hasta is null or p.lng < zv.lng_hasta)
          and (select count(*) from public.prospeccion_semana q join public.prospeccion_lugares l on l.id = q.lugar_id where q.semana = p_semana and q.vendedor_id = r.id and l.segmento = p.segmento) < 2
          and not exists (select 1 from public.prospeccion_semana q join public.prospeccion_lugares l on l.id = q.lugar_id where q.semana = p_semana and q.vendedor_id = r.id and lower(l.nombre) = lower(p.nombre))
        order by p.pts desc, p.des limit 1;
      if v_id is not null then
        insert into public.prospeccion_semana (semana, vendedor_id, orden, lugar_id, motivo, puntaje) values (p_semana, r.id, i, v_id, v_mot, round(v_pts));
        delete from pg_temp.psel where id = v_id; v_total := v_total + 1;
      end if;
    end loop;
  end loop;
  -- Clientes para recuperar: compraban y hace más de 6 meses (y menos de 3 años) que no
  create temp table pcli on commit drop as
    select b.cliente_id, b.zona, coalesce(case when exists (select 1 from public.comercial_vendedores w where w.id = b.vendedor_id and w.activo and w.es_vendedor) then b.vendedor_id end,
        (select zv.vendedor_id from public.prospeccion_zona_vendedor zv where zv.zona = b.zona order by md5(b.cliente_id::text || zv.vendedor_id) limit 1)) as vendedor_id,
      b.total / greatest(1, (b.ultima - b.primera) / 365.0) as pts, format('Dejó de comprar en %s. Compró por $%s en total.', to_char(b.ultima, 'MM/YYYY'), replace(to_char(round(b.total), 'FM999,999,999,990'), ',', '.')) as motivo
    from public.prospeccion_base() b where b.ultima < p_semana - 180 and b.ultima > p_semana - 1095 and b.total > 0
      and not exists (select 1 from public.prospeccion_semana q join public.prospeccion_lugares l on l.id = q.lugar_id where q.semana = p_semana and l.cliente_id = b.cliente_id)
      and not exists (select 1 from public.prospeccion_semana p where p.cliente_id = b.cliente_id and (p.semana > p_semana - 56 or p.estado = 'descartado'));
  insert into public.prospeccion_semana (semana, vendedor_id, orden, cliente_id, motivo, puntaje)
    select p_semana, vendedor_id, v_nuevos + o, cliente_id, motivo, round(pts) from (select *, row_number() over (partition by vendedor_id order by pts desc, cliente_id) as o from pg_temp.pcli where vendedor_id is not null) x where o <= v_rec;
  get diagnostics v_tope = row_count;
  return v_total + v_tope;
end $f$;
revoke all on function public.prospeccion_generar(date) from public, anon, authenticated;

-- ---------- Lo que ve la pantalla ----------
create or replace function public.prospeccion_datos() returns jsonb language plpgsql security definer set search_path to '' as $f$
declare v_todo boolean := coalesce(public.comercial_ve_todo(), false); v_yo bigint := public.comercial_mi_vendedor(); v_sem date := date_trunc('week', public.comercial_hoy())::date; r jsonb;
begin
  if not coalesce(public.comercial_tiene_acceso(), false) then raise exception 'Tu usuario no tiene acceso a esta pantalla.'; end if;
  perform public.prospeccion_deducir();
  perform public.prospeccion_generar(v_sem);
  select jsonb_build_object('ve_todo', v_todo, 'admin', coalesce(public.comercial_es_admin(), false), 'vendedor', v_yo, 'semana', v_sem,
    'actualizado', (select valor from public.comercial_config where clave = 'prospeccion_actualizado'), 'ventas_hasta', (select max(fecha) from public.comercial_ventas_cliente),
    'segmentos', (select jsonb_agg(jsonb_build_object('id', id, 'nombre', nombre, 'medianos', solo_medianos, 'gancho', gancho) order by orden) from public.prospeccion_segmentos where activo),
    'zonas', (select jsonb_agg(jsonb_build_object('id', z.id, 'nombre', z.nombre, 'lat', z.lat, 'lng', z.lng, 'mia', exists (select 1 from public.prospeccion_zona_vendedor x where x.zona = z.id and x.vendedor_id = v_yo),
        'vendedores', (select coalesce(jsonb_agg(w.nombre order by w.id), '[]') from public.prospeccion_zona_vendedor x join public.comercial_vendedores w on w.id = x.vendedor_id where x.zona = z.id)) order by z.orden) from public.prospeccion_zonas z),
    'celdas', (select jsonb_agg(jsonb_build_array(zona, segmento, clientes, case when v_todo then round(neto) end, mercado, lugares, con_telefono, faltan, case when v_todo then valor end)) from public.prospeccion_celdas() where clientes + mercado + lugares > 0),
    'rubros', (select coalesce(jsonb_object_agg(segmento, rs), '{}') from (   -- lo que más compran los clientes de cada segmento (cantidad de clientes que llevan el rubro)
        select segmento, jsonb_agg(rubro order by n desc) as rs from (select b.segmento, initcap(a.rubro) as rubro, count(distinct x.cliente_id) as n, row_number() over (partition by b.segmento order by count(distinct x.cliente_id) desc, a.rubro) as o
          from public.comercial_ventas_articulo x join public.comercial_articulos a on a.clave = x.articulo_clave join public.prospeccion_base() b on b.cliente_id = x.cliente_id
          where b.segmento is not null and x.neto > 0 and a.rubro is not null and x.fecha > (select max(fecha) - 365 from public.comercial_ventas_articulo) group by 1, 2, a.rubro) t where o <= 3 group by 1) u),
    'sin_segmento', case when v_todo then (select jsonb_build_object('n', count(*), 'neto', round(sum(neto_anio)), 'de', (select count(*) from public.prospeccion_base() where neto_anio > 0), 'neto_de', (select round(sum(neto_anio)) from public.prospeccion_base()))
        from public.prospeccion_base() where neto_anio > 0 and segmento is null) end,
    'vendedores', case when v_todo then (select jsonb_agg(jsonb_build_object('id', id, 'nombre', nombre) order by nombre) from public.comercial_vendedores where activo and es_vendedor) end,
    'resultado', (select coalesce(jsonb_agg(t), '[]') from (select w.id, w.nombre, count(*) as propuestos, count(*) filter (where p.estado = 'tomado') as tomados, count(*) filter (where p.estado = 'descartado') as descartados,
          count(*) filter (where p.estado = 'tomado' and exists (select 1 from public.comercial_ventas_cliente v where v.cliente_id = coalesce(p.cliente_id, l.cliente_id) and v.fecha >= p.estado_en::date and v.importe > 0)) as compraron
        from public.prospeccion_semana p join public.comercial_vendedores w on w.id = p.vendedor_id left join public.prospeccion_lugares l on l.id = p.lugar_id
        where p.semana > v_sem - 91 and (v_todo or w.id = v_yo) group by 1, 2 order by 2) t)) into r;
  return r;
end $f$;

create or replace function public.prospeccion_semana_ver(p_vendedor bigint default null) returns jsonb language plpgsql stable security definer set search_path to '' as $f$
declare v bigint := case when coalesce(public.comercial_ve_todo(), false) then coalesce(p_vendedor, public.comercial_mi_vendedor()) else public.comercial_mi_vendedor() end;
begin
  if not coalesce(public.comercial_tiene_acceso(), false) then raise exception 'Tu usuario no tiene acceso a esta pantalla.'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('semana', p.semana, 'orden', p.orden, 'vendedor', p.vendedor_id, 'lugar', p.lugar_id, 'cliente', p.cliente_id, 'nombre', coalesce(l.nombre, c.nombre), 'segmento', coalesce(l.segmento, b.segmento),
      'zona', coalesce(l.zona, b.zona), 'direccion', l.direccion, 'telefono', coalesce(l.telefono, c.telefono), 'web', l.web, 'razon', l.razon, 'lat', l.lat, 'lng', l.lng, 'motivo', p.motivo, 'estado', p.estado, 'cargado', p.motivo like '%Ya está cargado en el sistema%') order by p.orden), '[]')
    from public.prospeccion_semana p left join public.prospeccion_lugares l on l.id = p.lugar_id left join public.comercial_clientes c on c.id = p.cliente_id
      left join lateral (select coalesce(m.segmento, d.segmento) as segmento, d.zona from public.prospeccion_deducido d left join public.prospeccion_clientes m on m.cliente_id = d.cliente_id where d.cliente_id = c.id) b on true
    where p.semana = date_trunc('week', public.comercial_hoy())::date and p.vendedor_id = v);
end $f$;

create or replace function public.prospeccion_zona_ver(p_zona text, p_segmento text default null) returns jsonb language plpgsql stable security definer set search_path to '' as $f$
begin
  if not coalesce(public.comercial_tiene_acceso(), false) then raise exception 'Tu usuario no tiene acceso a esta pantalla.'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'nombre', nombre, 'segmento', segmento, 'lat', lat, 'lng', lng, 'telefono', telefono, 'direccion', direccion, 'web', web, 'razon', razon, 'cargado', cliente_id is not null) order by (telefono is null), nombre), '[]')
    from public.prospeccion_libres() where zona = p_zona and (p_segmento is null or segmento = p_segmento));
end $f$;

-- Tomar: el lugar pasa a ser prospecto del vendedor (o el cliente dormido, suyo) y sigue en Seguimiento Comercial
create or replace function public.prospeccion_tomar(p_lugar text default null, p_cliente bigint default null) returns jsonb language plpgsql security definer set search_path to '' as $f$
declare l public.prospeccion_lugares; c public.comercial_clientes; r jsonb; v_yo bigint := public.comercial_mi_vendedor(); v_sem date := date_trunc('week', public.comercial_hoy())::date;
begin
  if not coalesce(public.comercial_tiene_acceso(), false) or (coalesce(public.comercial_ve_todo(), false) and not coalesce(public.comercial_es_admin(), false)) then raise exception 'Tu usuario no puede tomar prospectos.'; end if;
  if p_lugar is not null then
    select * into l from public.prospeccion_lugares where id = p_lugar for update;
    if l.id is null then raise exception 'No encontré ese lugar.'; end if;
    if l.cliente_id is not null then     -- ya estaba cargado en el sistema: no se crea otro
      if not exists (select 1 from public.prospeccion_libres() x where x.cliente_id = l.cliente_id) then raise exception 'Ya lo tomó alguien del equipo.'; end if;
      select * into c from public.comercial_clientes where id = l.cliente_id;
      if v_yo is not null and c.vendedor_id is distinct from v_yo and not public.comercial_en_pileta(c) then raise exception 'Ese cliente está en la cartera de otro vendedor.'; end if;
      if v_yo is not null and public.comercial_en_pileta(c) then perform public.comercial_pileta_tomar(c.id); end if;
      update public.prospeccion_semana set estado = 'tomado', estado_en = now() where lugar_id = p_lugar and semana = v_sem;
      return jsonb_build_object('cliente_id', c.id, 'ya_cargado', true);
    end if;
    r := public.comercial_prospecto_crear(l.nombre, (select upper(translate(nombre, 'áéíóúÁÉÍÓÚ', 'aeiouAEIOU')) from public.prospeccion_zonas where id = l.zona), null, l.telefono, (select nombre from public.prospeccion_segmentos where id = l.segmento),
      concat_ws(' · ', 'Mapa de prospección', l.direccion, l.razon, l.web));
    update public.prospeccion_lugares set cliente_id = (r->>'cliente_id')::bigint where id = p_lugar;
    insert into public.prospeccion_clientes (cliente_id, segmento) values ((r->>'cliente_id')::bigint, l.segmento) on conflict (cliente_id) do nothing;
    update public.prospeccion_semana set estado = 'tomado', estado_en = now() where lugar_id = p_lugar and semana = v_sem;
    return r;
  end if;
  select * into c from public.comercial_clientes where id = p_cliente;
  if c.id is null then raise exception 'No encontré ese cliente.'; end if;
  if not exists (select 1 from public.prospeccion_semana where semana = v_sem and cliente_id = p_cliente and (vendedor_id = v_yo or public.comercial_es_admin())) then raise exception 'Ese cliente no está en tu lista de esta semana.'; end if;
  if v_yo is not null and public.comercial_en_pileta(c) then perform public.comercial_pileta_tomar(p_cliente); end if;
  update public.prospeccion_semana set estado = 'tomado', estado_en = now() where cliente_id = p_cliente and semana = v_sem;
  return jsonb_build_object('cliente_id', p_cliente);
end $f$;

create or replace function public.prospeccion_descartar(p_motivo text, p_lugar text default null, p_cliente bigint default null) returns void language plpgsql security definer set search_path to '' as $f$
declare v_yo bigint := public.comercial_mi_vendedor(); v_adm boolean := coalesce(public.comercial_es_admin(), false); v_sem date := date_trunc('week', public.comercial_hoy())::date;
begin
  if num_nonnulls(p_lugar, p_cliente) <> 1 then raise exception 'Falta indicar cuál.'; end if;
  if not coalesce(public.comercial_tiene_acceso(), false) or (v_yo is null and not v_adm) then raise exception 'Tu usuario no puede descartar prospectos.'; end if;
  if length(btrim(coalesce(p_motivo, ''))) < 3 then raise exception 'Falta el motivo.'; end if;
  if not exists (select 1 from public.prospeccion_semana where semana = v_sem and (lugar_id = p_lugar or cliente_id = p_cliente) and (v_adm or vendedor_id = v_yo)) and not (v_adm and p_lugar is not null) then raise exception 'No está en tu lista de esta semana.'; end if;
  update public.prospeccion_lugares set descarte = left(btrim(p_motivo), 120), descartado_por = auth.uid(), descartado_en = now() where id = p_lugar;
  update public.prospeccion_semana set estado = 'descartado', estado_en = now() where semana = v_sem and (lugar_id = p_lugar or cliente_id = p_cliente);
end $f$;
create or replace function public.prospeccion_deshacer(p_lugar text default null, p_cliente bigint default null) returns void language plpgsql security definer set search_path to '' as $f$
declare v_yo bigint := public.comercial_mi_vendedor(); v_sem date := date_trunc('week', public.comercial_hoy())::date;
begin
  if num_nonnulls(p_lugar, p_cliente) <> 1 then raise exception 'Falta indicar cuál.'; end if;
  if not coalesce(public.comercial_tiene_acceso(), false) or not exists (select 1 from public.prospeccion_semana where semana = v_sem and estado = 'descartado' and (lugar_id = p_lugar or cliente_id = p_cliente) and (vendedor_id = v_yo or coalesce(public.comercial_es_admin(), false))) then raise exception 'No hay nada para deshacer.'; end if;
  update public.prospeccion_lugares set descarte = null, descartado_por = null, descartado_en = null where id = p_lugar;
  update public.prospeccion_semana set estado = 'pendiente', estado_en = null where semana = v_sem and (lugar_id = p_lugar or cliente_id = p_cliente);
end $f$;

-- Clientes que compran y el sistema no sabe de qué segmento son
create or replace function public.prospeccion_sin_segmento() returns jsonb language plpgsql stable security definer set search_path to '' as $f$
begin
  if not coalesce(public.comercial_ve_todo(), false) then raise exception 'Solo administración.'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', cliente_id, 'nombre', nombre, 'zona', zona, 'neto', round(neto_anio)) order by neto_anio desc), '[]') from (select * from public.prospeccion_base() where segmento is null and neto_anio > 0 order by neto_anio desc limit 60) x);
end $f$;
create or replace function public.prospeccion_clasificar(p_cliente bigint, p_segmento text) returns void language plpgsql security definer set search_path to '' as $f$
begin
  if not coalesce(public.comercial_es_admin(), false) then raise exception 'Solo un administrador puede cambiar el segmento.'; end if;
  insert into public.prospeccion_clientes (cliente_id, segmento) values (p_cliente, p_segmento) on conflict (cliente_id) do update set segmento = excluded.segmento, usuario = auth.uid(), actualizado_en = now();
end $f$;

do $$ declare f text; begin
  foreach f in array array['prospeccion_datos()','prospeccion_semana_ver(bigint)','prospeccion_zona_ver(text,text)','prospeccion_tomar(text,bigint)','prospeccion_descartar(text,text,bigint)','prospeccion_deshacer(text,bigint)','prospeccion_sin_segmento()','prospeccion_clasificar(bigint,text)','prospeccion_importar(jsonb,boolean)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon'; execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
  foreach f in array array['prospeccion_llano(text)','prospeccion_clave(text)','prospeccion_zona(text,text)','prospeccion_zona_punto(double precision,double precision)','prospeccion_segmento_nombre(text)','prospeccion_segmento_tipo(text,text)','prospeccion_es_estatal(text,text,text)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
  end loop;
end $$;
