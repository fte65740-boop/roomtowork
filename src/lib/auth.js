import { clienteSupabase, supabase } from './supabase.js';

const destinos = new Set(['/anunciar/', '/checkout/', '/reservas/', '/perfil/', '/pedidos/', '/sala/']);
const chaveDestino = 'room2work-destino-auth';

function destinoInterno(valor) {
  if (!valor) return '/';
  try {
    const destino = new URL(valor, location.origin);
    if (destino.origin === location.origin && destinos.has(destino.pathname)) {
      return destino.pathname + destino.search;
    }
  } catch {
    // Endereço inválido volta para o catálogo.
  }
  return '/';
}

export function linkLogin(destino = location.pathname + location.search) {
  return `/login/?${new URLSearchParams({ next: destinoInterno(destino) })}`;
}

export function destinoLogin() {
  const destino = new URLSearchParams(location.search).get('next');
  if (destino) sessionStorage.setItem(chaveDestino, destinoInterno(destino));
  return destinoInterno(destino ?? sessionStorage.getItem(chaveDestino));
}

export function concluirLogin() {
  const destino = destinoLogin();
  sessionStorage.removeItem(chaveDestino);
  location.replace(destino);
}

export async function usuarioAtual() {
  const client = clienteSupabase();
  const { data, error } = await client.auth.getSession();
  if (error) throw error;
  return data.session?.user ?? null;
}

export async function exigirUsuario() {
  const usuario = await usuarioAtual();
  if (!usuario) location.replace(linkLogin());
  return usuario;
}

export function linksConta() {
  const nav = document.getElementById('navLinks');
  const menu = document.getElementById('contaMenu');
  if (menu) {
    const botao = document.getElementById('abrirConta');
    const popup = document.getElementById('menuConta');
    const perfil = document.getElementById('contaPerfil');
    const imagem = document.getElementById('avatarConta');
    const padrao = document.getElementById('avatarPadrao');
    const abrir = ativo => { popup.hidden = !ativo; botao.setAttribute('aria-expanded', String(ativo)); };
    botao.addEventListener('click', () => abrir(popup.hidden));
    document.addEventListener('click', evento => { if (!menu.contains(evento.target)) abrir(false); });
    document.addEventListener('keydown', evento => {
      if (evento.key === 'Escape' && !popup.hidden) { abrir(false); botao.focus(); }
    });
    if (supabase) supabase.auth.onAuthStateChange((_evento, sessao) => {
      perfil.textContent = sessao ? 'Meu perfil' : 'Entrar na conta';
      perfil.href = sessao ? '/perfil/' : linkLogin('/perfil/');
      imagem.hidden = true;
      padrao.hidden = false;
      if (sessao) setTimeout(async () => {
        const { data } = await supabase.from('perfis').select('foto_perfil').eq('id', sessao.user.id).maybeSingle();
        if (data?.foto_perfil) {
          imagem.src = supabase.storage.from('fotos-perfil').getPublicUrl(data.foto_perfil).data.publicUrl;
          imagem.hidden = false;
          padrao.hidden = true;
        }
      }, 0);
    });
    return;
  }
  const login = nav?.querySelector('a[href="/login/"]');
  if (!supabase || !login) return;

  supabase.auth.onAuthStateChange((_evento, sessao) => {
    login.textContent = sessao ? 'Meu perfil' : 'Entrar';
    login.href = sessao ? '/perfil/' : linkLogin();
  });
}
