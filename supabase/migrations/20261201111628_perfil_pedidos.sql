alter table public.perfis add column foto_perfil text;
grant update (foto_perfil) on public.perfis to authenticated;
alter table public.perfis add constraint foto_perfil_propria
check (foto_perfil is null or foto_perfil ~ ('^' || id::text || '/[a-f0-9-]{36}[.](jpg|png|webp)$'));

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fotos-perfil', 'fotos-perfil', true, 5242880, array['image/jpeg','image/png','image/webp']);
create policy "Enviar foto de perfil" on storage.objects for insert to authenticated
with check (bucket_id = 'fotos-perfil' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "Ver próprias fotos de perfil" on storage.objects for select to authenticated
using (bucket_id = 'fotos-perfil' and owner_id = (select auth.uid())::text);
create policy "Remover próprias fotos de perfil" on storage.objects for delete to authenticated
using (bucket_id = 'fotos-perfil' and owner_id = (select auth.uid())::text);

create table public.pedidos_locacao (
 id uuid primary key default gen_random_uuid(),
 sala_id uuid references public.salas(id) on delete set null,
 titulo_sala text not null,
 anunciante_id uuid not null references public.perfis(id) on delete cascade,
 solicitante_id uuid not null references public.perfis(id) on delete cascade,
 inicio date not null, fim date not null,
 criado_em timestamptz not null default now(),
 check (fim - inicio between 0 and 27)
);
create index pedidos_anunciante_idx on public.pedidos_locacao (anunciante_id, criado_em desc);
alter table public.pedidos_locacao enable row level security;
revoke all on public.pedidos_locacao from public, anon, authenticated;
grant select on public.pedidos_locacao to authenticated;
create policy "Ver próprios pedidos" on public.pedidos_locacao for select to authenticated
using ((select auth.uid()) in (anunciante_id, solicitante_id));

create function public.solicitar_locacao(p_sala uuid, p_inicio date, p_fim date)
returns uuid language plpgsql security definer set search_path = ''
as $$
declare sala public.salas; pedido uuid;
begin
 if auth.uid() is null then raise exception 'Entre na sua conta.' using errcode='42501'; end if;
 if p_inicio is null or p_fim is null or not isfinite(p_inicio) or not isfinite(p_fim)
    or p_inicio < (now() at time zone 'America/Sao_Paulo')::date or p_fim - p_inicio not between 0 and 27 then
   raise exception 'Período inválido.' using errcode='22023';
 end if;
 select * into sala from public.salas where id=p_sala and ativa for share;
 if not found or sala.responsavel_id is null then raise exception 'Espaço indisponível.' using errcode='P0002'; end if;
 if sala.responsavel_id=auth.uid() then raise exception 'Você é responsável por este espaço.' using errcode='22023'; end if;
 insert into public.pedidos_locacao(sala_id,titulo_sala,anunciante_id,solicitante_id,inicio,fim)
 values (sala.id,sala.titulo,sala.responsavel_id,auth.uid(),p_inicio,p_fim) returning id into pedido;
 return pedido;
end;
$$;
create function public.pedidos_recebidos()
returns table(id uuid, titulo_sala text, inicio date, fim date, criado_em timestamptz, nome_solicitante text, telefone text)
language sql stable security definer set search_path = ''
as $$
 select p.id,p.titulo_sala,p.inicio,p.fim,p.criado_em,u.nome,u.telefone
 from public.pedidos_locacao p join public.perfis u on u.id=p.solicitante_id
 where p.anunciante_id=(select auth.uid()) order by p.criado_em desc;
$$;
revoke all on function public.solicitar_locacao(uuid,date,date), public.pedidos_recebidos() from public, anon, authenticated;
grant execute on function public.solicitar_locacao(uuid,date,date), public.pedidos_recebidos() to authenticated;
