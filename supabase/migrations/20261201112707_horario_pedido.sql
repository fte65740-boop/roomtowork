alter table public.pedidos_locacao add column horario time;
revoke execute on function public.solicitar_locacao(uuid,date,date) from authenticated;
alter table public.pedidos_locacao add constraint horario_pedido_valido
check (horario is null or (horario between time '10:00' and time '20:00' and extract(second from horario) = 0));

create function public.solicitar_locacao(p_sala uuid, p_inicio date, p_fim date, p_horario time)
returns uuid language plpgsql security definer set search_path = ''
as $$
declare sala public.salas; pedido uuid;
    hoje date := (now() at time zone 'America/Sao_Paulo')::date;
begin
    if auth.uid() is null then raise exception 'Entre na sua conta.' using errcode='42501'; end if;
    if p_inicio is null or p_fim is null or p_horario is null
       or not isfinite(p_inicio) or not isfinite(p_fim)
       or p_inicio <> p_fim or p_inicio < hoje or p_inicio > (hoje + interval '3 months')::date
       or p_horario not between time '10:00' and time '20:00' or extract(second from p_horario) <> 0 then
        raise exception 'Selecione um dia nos próximos três meses e um horário entre 10h e 20h.' using errcode='22023';
    end if;
    select * into sala from public.salas where id = p_sala and ativa for share;
    if not found or sala.responsavel_id is null then raise exception 'Espaço indisponível.' using errcode='P0002'; end if;
    if sala.responsavel_id = auth.uid() then raise exception 'Você é responsável por este espaço.' using errcode='22023'; end if;
    if exists (select 1 from public.reservas r where r.sala_id = p_sala and p_inicio between r.inicio and r.fim) then
        raise exception 'Esta data está ocupada.' using errcode='22023';
    end if;
    insert into public.pedidos_locacao(sala_id,titulo_sala,anunciante_id,solicitante_id,inicio,fim,horario)
    values (sala.id,sala.titulo,sala.responsavel_id,auth.uid(),p_inicio,p_fim,p_horario) returning id into pedido;
    return pedido;
end;
$$;
revoke all on function public.solicitar_locacao(uuid,date,date,time) from public, anon, authenticated;
grant execute on function public.solicitar_locacao(uuid,date,date,time) to authenticated;

drop function public.pedidos_recebidos();
create function public.pedidos_recebidos()
returns table(id uuid, titulo_sala text, inicio date, fim date, criado_em timestamptz, nome_solicitante text, telefone text, horario time)
language sql stable security definer set search_path = ''
as $$
 select p.id,p.titulo_sala,p.inicio,p.fim,p.criado_em,u.nome,u.telefone,p.horario
 from public.pedidos_locacao p join public.perfis u on u.id=p.solicitante_id
 where p.anunciante_id=(select auth.uid()) order by p.criado_em desc;
$$;
revoke all on function public.pedidos_recebidos() from public, anon, authenticated;
grant execute on function public.pedidos_recebidos() to authenticated;
