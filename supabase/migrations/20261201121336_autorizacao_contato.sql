alter table public.pedidos_locacao add column contato_autorizado boolean not null default false;
update public.pedidos_locacao set contato_autorizado = true where situacao = 'aceita';

create function public.autorizar_contato(p_id uuid)
returns boolean language plpgsql security definer set search_path = ''
as $$
begin
    if auth.uid() is null then raise exception 'Entre na sua conta.' using errcode = '42501'; end if;
    update public.pedidos_locacao set contato_autorizado = true
    where id = p_id and anunciante_id = auth.uid() and situacao in ('pendente', 'aceita');
    if not found then raise exception 'Solicitação não encontrada ou encerrada.' using errcode = '42501'; end if;
    return true;
end;
$$;
revoke all on function public.autorizar_contato(uuid) from public, anon, authenticated;
grant execute on function public.autorizar_contato(uuid) to authenticated;

create or replace function public.contato_solicitacao(p_id uuid)
returns text language sql stable security definer set search_path = ''
as $$
    select u.telefone
    from public.pedidos_locacao p join public.perfis u on u.id = p.anunciante_id
    where p.id = p_id and p.solicitante_id = (select auth.uid())
      and p.contato_autorizado and p.situacao in ('pendente', 'aceita');
$$;

drop function public.pedidos_recebidos();
create function public.pedidos_recebidos()
returns table(id uuid, titulo_sala text, inicio date, fim date, criado_em timestamptz, nome_solicitante text, telefone text, horario time, situacao text, foto_perfil text, contato_autorizado boolean)
language sql stable security definer set search_path = ''
as $$
    select p.id, p.titulo_sala, p.inicio, p.fim, p.criado_em, u.nome, u.telefone, p.horario, p.situacao, u.foto_perfil, p.contato_autorizado
    from public.pedidos_locacao p join public.perfis u on u.id = p.solicitante_id
    where p.anunciante_id = (select auth.uid()) order by p.criado_em desc;
$$;
revoke all on function public.pedidos_recebidos() from public, anon, authenticated;
grant execute on function public.pedidos_recebidos() to authenticated;
