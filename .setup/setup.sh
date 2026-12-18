#!/usr/bin/env bash
# =============================================================================
# setup.sh  —  roda os 5 passos do ambiente ai-box em sequência
# =============================================================================
#
# QUANDO USAR
#   Ao chegar numa máquina NOVA (WSL2 + Docker Desktop já instalados):
#
#       git clone <seu-repo> && cd <seu-repo>/.setup
#       ./setup.sh
#       source ~/.bashrc
#
#   Depois disso, o dia a dia é só:  cd ~/projects/meu-projeto && ai-box
#
# O QUE CADA PASSO FAZ
#   1  01-build-image.sh           constrói a imagem Docker "ai-box"
#                                  (ai-jail + ai-memory + Claude Code).
#   2  02-test-bwrap.sh            testa se o bubblewrap funciona dentro do
#                                  container (precisa imprimir BWRAP_OK).
#   3  03-ai-box-function.sh   INSTALA a função "ai-box" no ~/.bashrc
#                                  (este arquivo é "carregado", não executado).
#   4  04-dry-run.sh               mostra o comando de sandbox que seria usado,
#                                  sem iniciar o Claude (conferência final).
#   5  05-git-identity.sh          grava user.name/user.email do git no volume
#                                  ai-box-home (commits dentro do jail). Usa
#                                  git-identity.env ou o git config do host.
#                                  Se falhar, só avisa (não aborta o setup).
#
# USO
#   ./setup.sh            roda os passos 1, 2, 3, 4 e 5
#   ./setup.sh 3          roda só o passo 3 (reinstala o bloco do ~/.bashrc; depois
#                         de um git pull não precisa: a função se recarrega sozinha)
#   ./setup.sh 1 2        roda só os passos 1 e 2
#   ./setup.sh -h         mostra esta ajuda
#
# SEGURANÇA DE REEXECUÇÃO
#   Pode rodar quantas vezes quiser: o build reaproveita o cache do Docker, e o
#   passo 3 mantém UM único bloco no ~/.bashrc (faz backup em ~/.bashrc.bak-ai-box
#   na primeira alteração).
#
# O QUE O SCRIPT NÃO FAZ (de propósito)
#   - Não faz o login do Claude (acontece na primeira execução do ai-box).
#   - Não registra o MCP do ai-memory (use depois:  ai-box --mcp-setup).
# =============================================================================
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() { sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed '$d' | sed 's/^# \{0,1\}//'; }

# --- argumentos: lista de passos (padrão: todos) ------------------------------
steps=()
for a in "$@"; do
  case "$a" in
    -h|--help) usage; exit 0 ;;
    --local-yes) export AI_BOX_INSTALL_OLLAMA=1 ;;
    --local-no)  export AI_BOX_INSTALL_OLLAMA=0 ;;
    1|2|3|4|5) steps+=("$a") ;;
    *) echo "argumento inválido: $a (use 1, 2, 3, 4, 5, --local-yes, --local-no ou -h)" >&2; exit 2 ;;
  esac
done
[ ${#steps[@]} -gt 0 ] || steps=(1 2 3 4 5)

has_step() { local s; for s in "${steps[@]}"; do [ "$s" = "$1" ] && return 0; done; return 1; }

say()  { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
fail() { printf '\n\033[1;31mERRO: %s\033[0m\n' "$*" >&2; exit 1; }

# --- pré-requisitos ------------------------------------------------------------
say "Verificando pré-requisitos"
command -v docker  >/dev/null 2>&1 || fail "docker não encontrado. Instale o Docker Desktop e ative a integração com esta distro WSL (Settings > Resources > WSL integration)."
docker info >/dev/null 2>&1        || fail "o Docker não responde. Abra o Docker Desktop, espere ele iniciar e tente de novo."
command -v openssl >/dev/null 2>&1 || fail "openssl não encontrado (a função ai-box usa para gerar o token). Instale com: sudo apt install -y openssl"
# Os passos 2 e 4 usam 'docker run -it', que exige um terminal de verdade.
if has_step 2 || has_step 4; then
  [ -t 0 ] && [ -t 1 ] || fail "os passos 2 e 4 precisam de um terminal interativo (TTY). Rode direto no terminal, não por pipe/script."
fi
echo "docker, daemon e openssl OK"

# --- migração claude-box → ai-box (automática, roda uma vez) -------------------
#   O projeto se chamava claude-box. Se o volume novo (ai-box-home) ainda não
#   existe e o antigo (claude-home) existe, copia tudo: login do Claude, sessões,
#   MCP, aprovações do ai-jail e identidade do git. O volume antigo NÃO é apagado
#   (fica de backup; apague com: docker volume rm claude-home). O token do
#   ai-memory é copiado para o nome novo: o servidor já nasceu com ele.
if ! docker volume inspect ai-box-home >/dev/null 2>&1 && docker volume inspect claude-home >/dev/null 2>&1; then
  say "Migrando o volume claude-home → ai-box-home (o antigo fica de backup)"
  mig_img=""
  for i in ai-box claude-box; do docker image inspect "$i" >/dev/null 2>&1 && { mig_img=$i; break; }; done
  [ -n "$mig_img" ] || fail "migração: nenhuma imagem ai-box/claude-box para fazer a cópia. Rode ./setup.sh 1 e depois ./setup.sh de novo."
  docker volume create ai-box-home >/dev/null
  docker run --rm --user 0:0 -v claude-home:/from:ro -v ai-box-home:/to "$mig_img" sh -c 'cp -a /from/. /to/' \
    || { docker volume rm ai-box-home >/dev/null 2>&1; fail "migração: a cópia do volume falhou (ai-box-home removido; nada mudou no claude-home)."; }
  echo "volume copiado"
fi
if [ ! -f "$HOME/.ai-box-token" ] && [ -f "$HOME/.claude-box-token" ]; then
  cp -p "$HOME/.claude-box-token" "$HOME/.ai-box-token" && echo "token copiado: ~/.claude-box-token → ~/.ai-box-token"
fi

# --- migração das ferramentas (automática, roda uma vez) -----------------------
#   A imagem base ficou mínima: Go, PostgreSQL e Python (venv/pip/uv) agora vêm
#   das flags (tools no .ai-box.toml). Para os projetos que JÁ existiam nada
#   mudar, cada um recebe tools = ["go", "postgres", "python"] (o que a imagem
#   antiga tinha). Projetos novos, depois desta migração, começam só com a base.
#   Quais são os projetos existentes:
#     1) os que já foram abertos no jail: canonical_path das aprovações do
#        ai-jail no volume ai-box-home;
#     2) os que têm .ai-memory.toml em ~/projects (até 4 níveis; AI_BOX_PROJECTS_ROOT).
#   Projeto que já tem "tools" no .ai-box.toml não é tocado. A marca de "feito"
#   fica em ~/.config/ai-box/tools-migrated (apague-a para rodar de novo).
TMARK="${XDG_CONFIG_HOME:-$HOME/.config}/ai-box/tools-migrated"
if [ ! -f "$TMARK" ]; then
  say "Ferramentas: projetos existentes recebem o padrão antigo (go, postgres, python)"
  mig_img=""
  for i in ai-box claude-box; do docker image inspect "$i" >/dev/null 2>&1 && { mig_img=$i; break; }; done
  {
    if [ -n "$mig_img" ] && docker volume inspect ai-box-home >/dev/null 2>&1; then
      docker run --rm --user 1000:1000 -v ai-box-home:/home/dev:ro "$mig_img" \
        sh -c 'cat /home/dev/.config/ai-jail/projects/*.toml 2>/dev/null' \
        | sed -n 's/^canonical_path = "\(.*\)"$/\1/p'
    fi
    find "${AI_BOX_PROJECTS_ROOT:-$HOME/projects}" -maxdepth 4 -name .ai-memory.toml \
      -not -path '*/node_modules/*' 2>/dev/null | xargs -r -n1 dirname
  } | sort -u > "${TMPDIR:-/tmp}/ai-box-mig.$$"
  n=0
  while IFS= read -r d; do
    [ -d "$d" ] || continue
    f="$d/.ai-box.toml"
    if grep -qs '^[[:space:]]*tools[[:space:]]*=' "$f"; then echo "  já tem tools: $d"; continue; fi
    { [ -s "$f" ] && echo
      echo "# ferramentas (padrão dos projetos anteriores ao ai-box com tools; acrescente com: ai-box --go ...; --no-tools zera)"
      echo 'tools = ["go", "postgres", "python"]'
    } >> "$f" && { echo "  $d"; n=$((n+1)); }
  done < "${TMPDIR:-/tmp}/ai-box-mig.$$"
  rm -f "${TMPDIR:-/tmp}/ai-box-mig.$$"
  mkdir -p "$(dirname "$TMARK")" && date > "$TMARK"
  echo "$n projeto(s) atualizado(s). Lembre de versionar o .ai-box.toml de cada um."
fi

# --- passo 1 -------------------------------------------------------------------
if has_step 1; then
  say "Passo 1/4 — construindo a imagem ai-box (a 1ª vez demora; baixa ai-jail, ai-memory e Claude)"
  bash "$DIR/01-build-image.sh"
fi

# --- passo 2 -------------------------------------------------------------------
if has_step 2; then
  say "Passo 2/4 — testando o bubblewrap dentro do container (esperado: BWRAP_OK)"
  out=$(bash "$DIR/02-test-bwrap.sh" 2>&1 | tee /dev/stderr) || true
  grep -q BWRAP_OK <<<"$out" || fail "o teste do bwrap não imprimiu BWRAP_OK. Veja a saída acima (o ai-jail não vai funcionar nesta máquina sem isso)."
fi

# --- passo 3 -------------------------------------------------------------------
if has_step 3; then
  say "Passo 3/4 — instalando a função ai-box no ~/.bashrc"
  SRC="$DIR/03-ai-box-function.sh"
  [ -f "$SRC" ] || fail "arquivo não encontrado: $SRC"
  BASHRC="$HOME/.bashrc"
  BEGIN="# >>> ai-box >>>"
  END="# <<< ai-box <<<"
  touch "$BASHRC"

  # Backup único (só na primeira vez).
  [ -f "$BASHRC.bak-ai-box" ] || cp "$BASHRC" "$BASHRC.bak-ai-box"

  # Remove (1) um bloco anterior deste script, (2) o bloco do nome antigo
  # (claude-box, antes da renomeação) e (3) a linha antiga manual
  # "source ~/claude-box/03-claude-box-function.sh", para não carregar duas vezes.
  tmp=$(mktemp)
  awk -v b="$BEGIN" -v e="$END" -v ob="# >>> claude-box >>>" -v oe="# <<< claude-box <<<" '
    $0==b || $0==ob {skip=1; next}
    $0==e || $0==oe {skip=0; next}
    !skip {print}
  ' "$BASHRC" | grep -v -e 'ai-box/03-ai-box-function.sh' -e 'claude-box/03-claude-box-function.sh' > "$tmp" || true
  cat "$tmp" > "$BASHRC"; rm -f "$tmp"

  # Acrescenta o bloco novo. O "[ -f ... ] &&" evita erro no terminal se o repo
  # for movido/apagado.
  {
    echo "$BEGIN"
    echo "[ -f \"$SRC\" ] && source \"$SRC\""
    echo "$END"
  } >> "$BASHRC"

  # Confere que o arquivo carrega e define as funções.
  bash -c "source '$SRC' && type ai-box >/dev/null && type _ai_box_init >/dev/null" \
    || fail "o 03-ai-box-function.sh não carregou corretamente."
  echo "instalado: $BASHRC carrega $SRC"
fi

# --- passo 4 -------------------------------------------------------------------
if has_step 4; then
  say "Passo 4/4 — dry-run do ai-jail (só mostra o comando, não inicia o Claude)"
  ( cd "$DIR" && bash "$DIR/04-dry-run.sh" )
fi

# --- passo 5 (não fatal) -------------------------------------------------------
if has_step 5; then
  say "Passo 5/5 — identidade do git no volume ai-box-home"
  bash "$DIR/05-git-identity.sh" || printf '\033[1;33mAVISO: passo 5 falhou; crie .setup/git-identity.env (veja o .example) e rode ./setup.sh 5\033[0m\n' >&2
fi

# --- fim -----------------------------------------------------------------------
say "Pronto"
cat <<'MSG'
Próximos passos:
  1. Recarregue o shell:           source ~/.bashrc
  2. Em cada projeto novo:         cd ~/projects/meu-projeto
                                   ai-box init          # isola a memória do projeto
                                   ai-box               # 1ª vez: faça o login do Claude
  3. Uma vez por máquina:          ai-box --mcp-setup   # registra o MCP do ai-memory
  Reajustar permissões do jail:    ai-box --config
MSG
