import { exigirUsuario, linksConta } from '../lib/auth.js';
import { periodoTexto } from '../lib/datas.js';
import { mensagemConfiguracao, supabase } from '../lib/supabase.js';
import { elemento, inicioMenu, porId } from '../lib/ui.js';

inicioMenu();
linksConta();
const mensagem = porId('mensagem');
if (!supabase) mensagem.textContent = mensagemConfiguracao;
else {
  try {
    if (await exigirUsuario()) {
      const { data, error } = await supabase.rpc('pedidos_recebidos');
      if (error) throw error;
      for (const pedido of data) {
        const item = elemento('li', 'painel');
        const solicitante = elemento('div', 'solicitante');
        const avatar = elemento('div', 'solicitante-avatar');
        if (pedido.foto_perfil) {
          const foto = elemento('img');
          foto.alt = `Foto de ${pedido.nome_solicitante}`;
          foto.src = supabase.storage.from('fotos-perfil').getPublicUrl(pedido.foto_perfil).data.publicUrl;
          foto.addEventListener('error', () => { avatar.textContent = '👤'; });
          avatar.append(foto);
        } else {
          avatar.textContent = '👤';
          avatar.setAttribute('aria-hidden', 'true');
        }
        solicitante.append(avatar, elemento('span', '', pedido.nome_solicitante));
        item.append(elemento('h3', '', pedido.titulo_sala),
          elemento('p', '', periodoTexto(pedido.inicio, pedido.fim)),
          ...(pedido.horario ? [elemento('p', '', `Horário: ${pedido.horario.slice(0, 5)}`)] : []),
          solicitante);
        const situacao = elemento('p', '', `Situação: ${{ pendente: 'Aguardando resposta', aceita: 'Aceita', recusada: 'Recusada', cancelada: 'Cancelada' }[pedido.situacao]}`);
        const contatoStatus = elemento('p', '', pedido.contato_autorizado ? 'Conversa no WhatsApp autorizada' : 'Conversa no WhatsApp não autorizada');
        item.append(situacao, contatoStatus);
        const acoes = elemento('div', 'acoes-pedido');
        if (!pedido.contato_autorizado && ['pendente', 'aceita'].includes(pedido.situacao)) {
          const autorizar = elemento('button', 'acao-pedido secundaria', 'Aceitar conversa no WhatsApp');
          autorizar.type = 'button';
          autorizar.addEventListener('click', async () => {
            autorizar.disabled = true;
            try {
              const { error } = await supabase.rpc('autorizar_contato', { p_id: pedido.id });
              if (error) throw error;
              contatoStatus.textContent = 'Conversa no WhatsApp autorizada';
              autorizar.remove();
            } catch {
              mensagem.textContent = 'Não foi possível autorizar a conversa. Atualize a página e tente novamente.';
              autorizar.disabled = false;
            }
          });
          acoes.append(autorizar);
        }
        if (pedido.situacao === 'pendente') {
          const aceitar = elemento('button', 'acao-pedido', 'Aceitar locação');
          const recusar = elemento('button', 'acao-pedido secundaria', 'Recusar locação');
          for (const [botao, resposta] of [[aceitar, true], [recusar, false]]) {
            botao.type = 'button';
            botao.addEventListener('click', async () => {
              aceitar.disabled = recusar.disabled = true;
              try {
                const { data: resultado, error } = await supabase.rpc('responder_solicitacao', { p_id: pedido.id, p_aceitar: resposta });
                if (error) throw error;
                situacao.textContent = `Situação: ${resultado === 'aceita' ? 'Aceita' : 'Recusada'}`;
                aceitar.remove();
                recusar.remove();
                if (resultado === 'recusada') {
                  acoes.replaceChildren();
                  contatoStatus.textContent = 'Conversa encerrada';
                }
              } catch (erro) {
                mensagem.textContent = erro.code === '22023' ? erro.message : 'Não foi possível responder à solicitação. Atualize a página e tente novamente.';
                aceitar.disabled = recusar.disabled = false;
              }
            });
          }
          acoes.append(aceitar, recusar);
        }
        item.append(acoes);
        porId('pedidos').append(item);
      }
      mensagem.textContent = data.length ? '' : 'Você ainda não recebeu pedidos.';
    }
  } catch {
    mensagem.textContent = 'Não foi possível carregar seus pedidos. Tente novamente.';
  }
}
