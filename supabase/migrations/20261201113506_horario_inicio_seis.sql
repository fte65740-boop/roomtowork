alter table public.pedidos_locacao drop constraint horario_pedido_valido;
alter table public.pedidos_locacao add constraint horario_pedido_valido
check (horario is null or (horario between time '06:00' and time '20:00' and extract(second from horario) = 0));

create or replace function public.solicitar_locacao(p_sala uuid, p_inicio date, p_fim date, p_horario time)
returns uuid language plpgsql security definer set search_path = ''
as $$
declare sala public.salas; pedido uuid;
    hoje date := (now() at time zone 'America/Sao_Paulo')::date;
begin
    if auth.uid() is null then raise exception 'Entre na sua conta.' using errcode='42501'; end if;
    if p_inicio is null or p_fim is null or not isfinite(p_inicio) or not isfinite(p_fim)
       or p_inicio < hoje or p_fim > (hoje + interval '3 months')::date
       or p_fim - p_inicio not between 0 and 27
       or (p_horario is null and p_inicio = p_fim)
       or (p_horario is not null and (p_inicio <> p_fim
           or p_horario not between time '06:00' and time '20:00'
           or extract(second from p_horario) <> 0)) then
        raise exception 'Selecione um dia e horário ou um período de até 28 dias dentro dos próximos três meses.' using errcode='22023';
    end if;
    select * into sala from public.salas where id = p_sala and ativa for share;
    if not found or sala.responsavel_id is null then raise exception 'Espaço indisponível.' using errcode='P0002'; end if;
    if sala.responsavel_id = auth.uid() then raise exception 'Você é responsável por este espaço.' using errcode='22023'; end if;
    if exists (select 1 from public.reservas r
               where r.sala_id = p_sala and r.inicio <= p_fim and r.fim >= p_inicio) then
        raise exception 'Há datas ocupadas no período escolhido.' using errcode='22023';
    end if;
    insert into public.pedidos_locacao(sala_id,titulo_sala,anunciante_id,solicitante_id,inicio,fim,horario)
    values (sala.id,sala.titulo,sala.responsavel_id,auth.uid(),p_inicio,p_fim,p_horario) returning id into pedido;
    return pedido;
end;
$$;
