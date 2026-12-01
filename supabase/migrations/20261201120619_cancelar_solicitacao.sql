alter table public.pedidos_locacao drop constraint pedidos_locacao_situacao_check;
alter table public.pedidos_locacao add constraint pedidos_locacao_situacao_check
check (situacao in ('pendente', 'aceita', 'recusada', 'cancelada'));

create function public.cancelar_solicitacao(p_id uuid)
returns text language plpgsql security definer set search_path = ''
as $$
declare pedido public.pedidos_locacao;
begin
    if auth.uid() is null then raise exception 'Entre na sua conta.' using errcode = '42501'; end if;
    select * into pedido from public.pedidos_locacao where id = p_id and solicitante_id = auth.uid();
    if not found then raise exception 'Solicitação não encontrada.' using errcode = '42501'; end if;
    if pedido.sala_id is not null then
        perform 1 from public.salas where id = pedido.sala_id for update;
    end if;
    update public.pedidos_locacao set situacao = 'cancelada'
    where id = p_id and solicitante_id = auth.uid() and situacao in ('pendente', 'aceita');
    if not found then raise exception 'Solicitação não encontrada ou já encerrada.' using errcode = '42501'; end if;
    return 'cancelada';
end;
$$;
revoke all on function public.cancelar_solicitacao(uuid) from public, anon, authenticated;
grant execute on function public.cancelar_solicitacao(uuid) to authenticated;

drop function public.pedidos_recebidos();
create function public.pedidos_recebidos()
returns table(id uuid, titulo_sala text, inicio date, fim date, criado_em timestamptz, nome_solicitante text, telefone text, horario time, situacao text, foto_perfil text)
language sql stable security definer set search_path = ''
as $$
    select p.id, p.titulo_sala, p.inicio, p.fim, p.criado_em, u.nome, u.telefone, p.horario, p.situacao, u.foto_perfil
    from public.pedidos_locacao p join public.perfis u on u.id = p.solicitante_id
    where p.anunciante_id = (select auth.uid()) order by p.criado_em desc;
$$;
revoke all on function public.pedidos_recebidos() from public, anon, authenticated;
grant execute on function public.pedidos_recebidos() to authenticated;
