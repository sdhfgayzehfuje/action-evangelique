-- =====================================================================
--  ÉTAPE 5 : GESTION DES NOMS (masquer des suggestions, fusionner des doublons)
--  À coller dans Supabase > SQL Editor, puis « Run ». Peut être relancé sans risque.
-- =====================================================================

-- Noms masqués des suggestions (« Déjà utilisés »)
create table if not exists noms_masques (
  nom_norm   text primary key,            -- le nom en minuscules, pour le reconnaître quelle que soit l'écriture
  nom        text not null,
  masque_par text,
  masque_le  timestamptz not null default now()
);
alter table noms_masques enable row level security;

drop policy if exists "lecture membres" on noms_masques;
create policy "lecture membres" on noms_masques for select using (est_membre());
drop policy if exists "masquer" on noms_masques;
create policy "masquer" on noms_masques for insert with check (mon_role() in ('admin', 'dirigeant'));
drop policy if exists "reafficher" on noms_masques;
create policy "reafficher" on noms_masques for delete using (mon_role() in ('admin', 'dirigeant'));

grant select, insert, delete on noms_masques to authenticated;

-- Fusionner deux écritures d'un même nom dans tous les CR (réservé à l'admin)
-- Exemple : select fusionner_nom('gilles', 'Gilles Cabrel');
create or replace function public.fusionner_nom(ancien text, nouveau text) returns integer
language plpgsql security definer set search_path = public as $$
declare n integer := 0; c integer;
begin
  if mon_role() <> 'admin' then raise exception 'Réservé à l''administratrice'; end if;
  if coalesce(trim(nouveau), '') = '' then raise exception 'Le nouveau nom est vide'; end if;
  update presents  set nom = nouveau         where nom = ancien;         get diagnostics c = row_count; n := n + c;
  update actions   set responsable = nouveau where responsable = ancien; get diagnostics c = row_count; n := n + c;
  update personnes set suivi_par = nouveau   where suivi_par = ancien;   get diagnostics c = row_count; n := n + c;
  -- si la même personne apparaît maintenant deux fois dans un même CR, on garde une seule ligne
  delete from presents a using presents b where a.action_id = b.action_id and a.nom = b.nom and a.id > b.id;
  return n;
end $$;

revoke all on function public.fusionner_nom(text, text) from public, anon;
grant execute on function public.fusionner_nom(text, text) to authenticated;

-- ---------------------------------------------------------------------
-- TYPE « AUTRE » : on peut préciser le type d'action quand on choisit « Autre »
-- ---------------------------------------------------------------------
alter table actions add column if not exists type_autre text;

drop view if exists stats_actions;
create view stats_actions with (security_invoker = false) as
select a.id, a.date_action, a.pole_id, a.campagne_id, a.type_id, a.type_autre, a.ville,
       (select count(*) from presents pr where pr.action_id = a.id)                     as nb_freres,
       (select count(*) from invitations i where i.action_id = a.id)                    as nb_invites,
       (select count(*) from invitations i where i.action_id = a.id and i.converti)     as nb_conversions,
       (select count(*) from invitations i where i.action_id = a.id and i.club_lecture) as nb_clubs_lecture,
       (select count(*) from invitations i where i.action_id = a.id and i.restauration) as nb_restaurations
from actions a;
grant select on stats_actions to anon, authenticated;
