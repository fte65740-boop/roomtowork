import { exigirUsuario, linksConta } from '../lib/auth.js';
import { periodoTexto } from '../lib/datas.js';
import { mensagemConfiguracao, supabase } from '../lib/supabase.js';
import { elemento, inicioMenu, moeda, porId, rotulosMetodo } from '../lib/ui.js';
import { listarReservas } from '../services/reservas.js';
import { linkSala } from '../services/salas.js';

const mensagem = porId('mensagem');

function exibirReserva(reserva) {
  const item = elemento('li', 'painel');
  const titulo = elemento('h3');
  const link = elemento('a', '', reserva.salas.titulo);
  link.href = linkSala(reserva.salas.id);
  titulo.append(link);
  item.append(
    titulo,
    elemento('p', '', periodoTexto(reserva.inicio, reserva.fim)),
    elemento('p', '', `${moeda(reserva.total_centavos)} · ${rotulosMetodo[reserva.metodo]} simulado`),
    elemento('p', 'codigo-reserva', `Código: ${reserva.id}`),
  );
  return item;
}

inicioMenu();
linksConta();
if (!supabase) {
  mensagem.textContent = mensagemConfiguracao;
} else {
  try {
    const usuario = await exigirUsuario();
    if (usuario) {
      const reservas = await listarReservas();
      porId('reservas').append(...reservas.map(exibirReserva));
      const { data: pedidos, error } = await supabase.from('pedidos_locacao')
        .select('id, titulo_sala, inicio, fim, horario, situacao, contato_autorizado').eq('solicitante_id', usuario.id).order('criado_em', { ascending: false });
      if (error) throw error;
      for (const pedido of pedidos) {
        const item = elemento('li', 'painel');
        const situacao = elemento('p', '', `Situação: ${{ pendente: 'Aguardando resposta', aceita: 'Aceita', recusada: 'Recusada', cancelada: 'Cancelada' }[pedido.situacao]}`);
        const acoes = elemento('div', 'acoes-pedido');
        item.append(elemento('h3', '', pedido.titulo_sala),
          elemento('p', '', periodoTexto(pedido.inicio, pedido.fim)),
          ...(pedido.horario ? [elemento('p', '', `Horário: ${pedido.horario.slice(0, 5)}`)] : []),
          situacao);
        if (['pendente', 'aceita'].includes(pedido.situacao)) {
          item.append(elemento('p', '', pedido.contato_autorizado
            ? 'Conversa no WhatsApp autorizada'
            : 'Aguardando autorização para conversar no WhatsApp'));
        }
        const aviso = elemento('p', '', '');
        aviso.setAttribute('role', 'status');
        if (pedido.contato_autorizado && ['pendente', 'aceita'].includes(pedido.situacao)) {
          const contato = elemento('button', 'acao-pedido', 'Conversar no WhatsApp');
          contato.type = 'button';
          contato.addEventListener('click', async () => {
            contato.disabled = true;
            try {
              const { data: telefone, error: erro } = await supabase.rpc('contato_solicitacao', { p_id: pedido.id });
              if (erro) throw erro;
              if (!telefone) {
                aviso.textContent = 'O anunciante ainda não informou um telefone.';
                return;
              }
              const periodo = pedido.horario
                ? `no dia ${periodoTexto(pedido.inicio, pedido.fim)} às ${pedido.horario.slice(0, 5)}`
                : `de ${periodoTexto(pedido.inicio, pedido.fim)}`;
              const texto = `Olá! Gostaria de conversar sobre minha solicitação para ${pedido.titulo_sala} ${periodo}.`;
              location.assign(`https://wa.me/55${telefone}?text=${encodeURIComponent(texto)}`);
            } catch {
              aviso.textContent = 'Não foi possível abrir o contato. Tente novamente.';
            } finally {
              contato.disabled = false;
            }
          });
          acoes.append(contato);
        }
        if (pedido.situacao === 'pendente' || pedido.situacao === 'aceita') {
          const cancelar = elemento('button', 'acao-pedido secundaria', 'Cancelar solicitação');
          cancelar.type = 'button';
          cancelar.addEventListener('click', async () => {
            if (!window.confirm(`Cancelar a solicitação de ${pedido.titulo_sala}?`)) return;
            cancelar.disabled = true;
            try {
              const { error: erro } = await supabase.rpc('cancelar_solicitacao', { p_id: pedido.id });
              if (erro) throw erro;
              situacao.textContent = 'Situação: Cancelada';
              acoes.remove();
              aviso.textContent = 'Solicitação cancelada.';
            } catch {
              aviso.textContent = 'Não foi possível cancelar. Atualize a página e tente novamente.';
              cancelar.disabled = false;
            }
          });
          acoes.append(cancelar);
        }
        item.append(acoes, aviso);
        porId('reservas').append(item);
      }
      mensagem.textContent = 'Você ainda não tem locações ou pedidos.';
      mensagem.hidden = reservas.length > 0 || pedidos.length > 0;
    }
  } catch {
    mensagem.textContent = 'Não foi possível carregar suas reservas. Atualize a página para tentar novamente.';
  }
}
