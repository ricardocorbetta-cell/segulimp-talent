-- Une el Dashboard de Selección con Búsquedas de Personal: cada búsqueda sabe de qué puesto del formulario toma postulantes.
-- No mueve ni borra candidatos: siguen en public.candidatos y se ven desde busquedas.html.
alter table public.busquedas add column if not exists puesto_id bigint references public.puestos(id) on delete set null;
update public.busquedas b set puesto_id = p.id
from public.puestos p
where b.titulo = 'Operario Repartidor' and p.nombre = 'Repartidor' and b.puesto_id is null;
