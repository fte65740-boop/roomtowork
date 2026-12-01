create or replace function public.periodos_ocupados(p_sala uuid, p_inicio date, p_fim date)
returns table(inicio date, fim date) language sql stable security definer set search_path = ''
as $$
 select r.inicio, r.fim from public.reservas r
 where r.sala_id = p_sala and p_fim - p_inicio between 0 and 90
   and r.inicio <= p_fim and r.fim >= p_inicio
 union all
 select p.inicio, p.fim from public.pedidos_locacao p
 where p.sala_id = p_sala and p.situacao = 'aceita' and p.horario is null
   and p_fim - p_inicio between 0 and 90 and p.inicio <= p_fim and p.fim >= p_inicio;
$$;

create function public.horarios_ocupados(p_sala uuid, p_dia date)
returns table(horario time) language sql stable security definer set search_path = ''
as $$
 select distinct p.horario from public.pedidos_locacao p
 where p.sala_id = p_sala and p.situacao = 'aceita' and p.horario is not null
   and p.inicio = p_dia;
$$;
revoke all on function public.horarios_ocupados(uuid,date) from public, anon, authenticated;
grant execute on function public.horarios_ocupados(uuid,date) to anon, authenticated;

create function public.periodo_tem_horario_ocupado(p_sala uuid, p_inicio date, p_fim date)
returns boolean language sql stable security definer set search_path = ''
as $$
 select exists (select 1 from public.pedidos_locacao p
   where p.sala_id = p_sala and p.situacao = 'aceita' and p.horario is not null
     and p.inicio between p_inicio and p_fim and p_fim - p_inicio between 0 and 27);
$$;
revoke all on function public.periodo_tem_horario_ocupado(uuid,date,date) from public, anon, authenticated;
grant execute on function public.periodo_tem_horario_ocupado(uuid,date,date) to anon, authenticated;

create or replace function public.responder_solicitacao(p_id uuid, p_aceitar boolean)
returns text language plpgsql security definer set search_path = ''
as $$
declare pedido public.pedidos_locacao; resultado text;
begin
    if auth.uid() is null or p_aceitar is null then raise exception 'Entre na sua conta.' using errcode = '42501'; end if;
    select * into pedido from public.pedidos_locacao
    where id = p_id and anunciante_id = auth.uid();
    if not found or pedido.sala_id is null then raise exception 'Solicitação não encontrada ou espaço excluído.' using errcode = '42501'; end if;
    perform 1 from public.salas where id = pedido.sala_id for update;
    select * into pedido from public.pedidos_locacao
    where id = p_id and anunciante_id = auth.uid() and situacao = 'pendente' for update;
    if not found then raise exception 'Solicitação não encontrada ou já respondida.' using errcode = '42501'; end if;
    if p_aceitar and (
        exists (select 1 from public.reservas r where r.sala_id = pedido.sala_id and r.inicio <= pedido.fim and r.fim >= pedido.inicio)
        or exists (select 1 from public.pedidos_locacao p where p.sala_id = pedido.sala_id and p.situacao = 'aceita'
          and p.inicio <= pedido.fim and p.fim >= pedido.inicio
          and (pedido.horario is null or p.horario is null or p.horario = pedido.horario))
    ) then raise exception 'Esse período ou horário já está ocupado.' using errcode = '22023'; end if;
    update public.pedidos_locacao set situacao = case when p_aceitar then 'aceita' else 'recusada' end
    where id = p_id returning situacao into resultado;
    return resultado;
end;
$$;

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
    if exists (select 1 from public.pedidos_locacao p where p.sala_id = p_sala and p.situacao = 'aceita'
       and p.inicio <= p_fim and p.fim >= p_inicio
       and (p_horario is null or p.horario is null or p.horario = p_horario)) then
        raise exception 'Esse per?odo ou hor?rio j? est? ocupado.' using errcode='22023';
    end if;
    insert into public.pedidos_locacao(sala_id,titulo_sala,anunciante_id,solicitante_id,inicio,fim,horario)
    values (sala.id,sala.titulo,sala.responsavel_id,auth.uid(),p_inicio,p_fim,p_horario) returning id into pedido;
    return pedido;
end;
$$;

create or replace function public.criar_reserva(
    p_id uuid, p_sala uuid, p_inicio date, p_fim date,
    p_metodo public.metodo_simulado, p_preco_centavos integer
)
returns public.reservas
language plpgsql
security definer
set search_path = ''
as $$
declare
    usuario uuid := auth.uid();
    hoje date := (now() at time zone 'America/Sao_Paulo')::date;
    diaria integer;
    reserva public.reservas;
begin
    if usuario is null then
        raise exception 'Entre na sua conta para reservar.' using errcode = '42501';
    end if;
    if p_id is null or p_sala is null or p_inicio is null or p_fim is null
       or p_metodo is null or p_preco_centavos is null then
        raise exception 'Informe os dados da reserva.' using errcode = '22023';
    end if;

    perform pg_advisory_xact_lock(hashtextextended(p_id::text, 2));
    select * into reserva from public.reservas where id = p_id;
    if found then
        if reserva.usuario_id = usuario and reserva.sala_id = p_sala and reserva.inicio = p_inicio
           and reserva.fim = p_fim and reserva.metodo = p_metodo
           and reserva.preco_diaria_centavos = p_preco_centavos then
            return reserva;
        end if;
        raise exception 'Identificador de reserva já utilizado.' using errcode = '23505';
    end if;

    if not isfinite(p_inicio) or not isfinite(p_fim)
       or p_inicio < hoje or p_fim - p_inicio not between 0 and 27 then
        raise exception 'Selecione de 1 a 28 dias a partir de hoje.' using errcode = '22023';
    end if;

    select preco_centavos into diaria from public.salas where id = p_sala and ativa for update;
    if not found then
        raise exception 'Espaço não encontrado.' using errcode = 'P0002';
    end if;
    if p_preco_centavos <> diaria then
        raise exception 'A diária mudou. Atualize a página para conferir o preço.' using errcode = '22023';
    end if;
    if exists (select 1 from public.pedidos_locacao p where p.sala_id = p_sala and p.situacao = 'aceita'
       and p.inicio <= p_fim and p.fim >= p_inicio) then
        raise exception 'Esse per?odo j? est? ocupado.' using errcode = '23P01';
    end if;
    insert into public.reservas (id, sala_id, usuario_id, inicio, fim, preco_diaria_centavos, metodo)
    values (p_id, p_sala, usuario, p_inicio, p_fim, diaria, p_metodo) returning * into reserva;
    return reserva;
exception
    when exclusion_violation then
        raise exception 'O espaço já está reservado em parte do período escolhido.' using errcode = '23P01';
end;
$$;
