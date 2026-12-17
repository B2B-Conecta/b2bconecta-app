-- Valoraciones recibidas: Aliado/Importador solo ven etiqueta anónima.
-- Admin conserva identidad vía list_admin_order_ratings (sin cambios).
-- No reescribe comentarios históricos; el texto libre puede revelar identidad
-- y se modera con comment_hidden_* si hace falta.

create or replace function public.list_importador_received_ratings (
  p_limit integer default 30,
  p_offset integer default 0
)
returns table (
  id uuid,
  overall_stars integer,
  comment text,
  answers jsonb,
  submitted_at timestamptz,
  aliado_label text
)
language sql
stable
security definer
set search_path = public
as $$
  select
    r.id,
    r.overall_stars,
    case
      when r.comment_hidden_at is not null then ''::text
      else coalesce(r.comment, '')
    end as comment,
    r.answers,
    r.submitted_at,
    'Valoración anónima'::text as aliado_label
  from public.order_ratings r
  where r.ratee_role = 'importador'
    and r.rater_role = 'aliado'
    and r.importador_id = auth.uid ()
  order by r.submitted_at desc
  limit greatest(1, least(coalesce(p_limit, 30), 100))
  offset greatest(coalesce(p_offset, 0), 0);
$$;

comment on function public.list_importador_received_ratings (integer, integer) is
  'Valoraciones que recibió el importador. aliado_label es siempre anónimo '
  '(sin ciudad/nombre). Identidad del autor solo vía Admin.';

grant execute on function public.list_importador_received_ratings (integer, integer)
  to authenticated;

create or replace function public.list_aliado_received_ratings (
  p_limit integer default 30,
  p_offset integer default 0
)
returns table (
  id uuid,
  overall_stars integer,
  comment text,
  answers jsonb,
  submitted_at timestamptz,
  importer_label text
)
language sql
stable
security definer
set search_path = public
as $$
  select
    r.id,
    r.overall_stars,
    case
      when r.comment_hidden_at is not null then ''::text
      else coalesce(r.comment, '')
    end as comment,
    r.answers,
    r.submitted_at,
    'Valoración anónima'::text as importer_label
  from public.order_ratings r
  where r.ratee_role = 'aliado'
    and r.rater_role = 'importador'
    and r.aliado_id = auth.uid ()
  order by r.submitted_at desc
  limit greatest(1, least(coalesce(p_limit, 30), 100))
  offset greatest(coalesce(p_offset, 0), 0);
$$;

comment on function public.list_aliado_received_ratings (integer, integer) is
  'Valoraciones que recibió el aliado. importer_label es siempre anónimo '
  '(sin ciudad/nombre). Identidad del autor solo vía Admin.';

grant execute on function public.list_aliado_received_ratings (integer, integer)
  to authenticated;
