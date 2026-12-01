alter table public.pedidos_locacao add column situacao text not null default 'pendente'
    check (situacao in ('pendente', 'aceita', 'recusada'));

revoke execute on function public.telefone_anuncio(uuid) from public, anon, authenticated;

drop function public.pedidos_recebidos();
create function public.pedidos_recebidos()
returns table(id uuid, titulo_sala text, inicio date, fim date, criado_em timestamptz, nome_solicitante text, telefone text, horario time, situacao text)
language sql stable security definer set search_path = ''
as $$
    select p.id, p.titulo_sala, p.inicio, p.fim, p.criado_em, u.nome, u.telefone, p.horario, p.situacao
    from public.pedidos_locacao p join public.perfis u on u.id = p.solicitante_id
    where p.anunciante_id = (select auth.uid()) order by p.criado_em desc;
$$;
revoke all on function public.pedidos_recebidos() from public, anon, authenticated;
grant execute on function public.pedidos_recebidos() to authenticated;

create function public.responder_solicitacao(p_id uuid, p_aceitar boolean)
returns text language plpgsql security definer set search_path = ''
as $$
declare resultado text;
begin
    if auth.uid() is null or p_aceitar is null then
        raise exception 'Entre na sua conta.' using errcode = '42501';
    end if;
    update public.pedidos_locacao
    set situacao = case when p_aceitar then 'aceita' else 'recusada' end
    where id = p_id and anunciante_id = auth.uid() and situacao = 'pendente'
    returning situacao into resultado;
    if not found then
        raise exception 'Solicitação não encontrada ou já respondida.' using errcode = '42501';
    end if;
    return resultado;
end;
$$;

create function public.contato_solicitacao(p_id uuid)
returns text language sql stable security definer set search_path = ''
as $$
    select u.telefone
    from public.pedidos_locacao p join public.perfis u on u.id = p.anunciante_id
    where p.id = p_id and p.solicitante_id = (select auth.uid()) and p.situacao = 'aceita';
$$;
revoke all on function public.responder_solicitacao(uuid,boolean), public.contato_solicitacao(uuid) from public, anon, authenticated;
grant execute on function public.responder_solicitacao(uuid,boolean), public.contato_solicitacao(uuid) to authenticated;
