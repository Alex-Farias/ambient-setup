# =============================================================================
# 03-ai-box-function.sh  —  PASSO 3: a função "ai-box"  (v3)
# =============================================================================
#
# O QUE É
#   Funções de shell (bash). Este arquivo é carregado pelo ~/.bashrc (bloco
#   gravado pelo passo 3 do setup.sh, com o caminho deste arquivo no repo).
#   Para atualizar, basta mudar o arquivo (git pull): o ai-box percebe e se
#   recarrega sozinho na próxima chamada (ver AUTO-RECARGA).
#
#   Uso no dia a dia, em qualquer pasta de projeto:
#
#       cd ~/projects/meu-projeto
#       ai-box
#
#   → container → ai-jail (bubblewrap + Landlock + seccomp) → ai-memory run
#     → claude --yolo.  Memória e jail juntos, sempre.
#
# COMANDOS DE MANUTENÇÃO (novos na v3)
#
#   ai-box init [WORKSPACE]
#       Prepara a pasta atual para a caixa: cria o .ai-memory.toml (memória
#       isolada por projeto). Seguro de rodar de novo. Ver _ai_box_init no fim.
#
#   ai-box --config
#       REAJUSTAR as permissões do jail para o projeto atual. Apaga a aprovação
#       salva do ai-jail para esta pasta e inicia normalmente: o ai-jail mostra
#       de novo a tela "Configure claude for this project" para você escolher
#       o acesso. Use quando quiser mudar o preset, remover o GitHub, etc.
#       Qualquer argumento depois de --config segue para o Claude.
#         Exemplo:  ai-box --config --model opus
#
#       NÃO mexe no .ai-box.toml (sites liberados e máscaras do projeto): ele
#       só faz a confirmação dessas listas ser pedida de novo.
#
#   ai-box --show-config
#       Só MOSTRA a aprovação salva do projeto atual (arquivo .toml). Não
#       inicia nada.
#
#   ai-box --mcp-setup
#       Registra o servidor MCP do ai-memory no Claude, FORA do jail. É
#       necessário porque, dentro do jail, o ~/.claude.json é um arquivo
#       montado e o ai-memory não consegue trocá-lo (erro "Device or resource
#       busy" do seu último log). Rode uma vez; vale para todos os projetos.
#
#   ai-box --login
#       Faz LOGIN / RENOVA o login do Claude FORA do jail. Use quando aparecer
#       "Please run /login" ou "OAuth access token has expired". Abre o Claude
#       num container descartável SEM seu projeto montado e roda
#       "claude auth login": copie o link, abra no navegador do Windows e cole
#       o código no terminal. O login fica no volume ai-box-home e vale para
#       todos os projetos.
#
#   ai-box --ps
#       Lista os containers do ai-box abertos e a pasta de cada um. Cada
#       projeto abre num container de nome fixo; se já houver um aberto, o
#       ai-box pergunta se entra nele, para ele ou cancela.
#
#   ai-box --rename DESTINO [--dry-run]
#       Move/renomeia a pasta do projeto levando o histórico do Claude Code
#       (conversas e memory/) do volume. Destino: "novo" (pasta-irmã), um
#       caminho, ou "PASTA/" (para dentro). Se o destino existir com arquivos,
#       pergunta se junta. Ver _ai_box_rename.
#
#   ai-box --status
#       Mostra se o Claude está logado (claude auth status), sem abrir o jail.
#
#   ai-box --tools   /   ai-box --go --postgres ...   /   ai-box --no-tools
#       Ferramentas do projeto. --tools lista o catálogo; as flags (--node,
#       --pg...) SOMAM ao tools do .ai-box.toml; --no-tools zera (com outras
#       flags, troca tudo por elas). Ver "FERRAMENTAS DO PROJETO".
#
#   ai-box --import PASTA   /   ai-box --import-once PASTA
#       Pasta de apoio SOMENTE LEITURA. --import grava no imports do
#       .ai-box.toml; --import-once vale só nesta sessão. "PASTA:/apelido"
#       monta em outro caminho. Ver "PASTAS DE APOIO".
#
#   ai-box --mask ARQUIVO   /   ai-box --mask-once ARQUIVO
#       Arquivo/glob que o agente vê vazio (relativo ao projeto). --mask grava
#       no mask do .ai-box.toml; --mask-once vale só nesta sessão. Ex.:
#       ai-box --mask-once '.env.*'   (aspas para o shell não expandir o glob)
#
#   AI_BOX_JAIL_FLAGS="..." ai-box
#       Acrescenta flags do ai-jail só nesta execução, sem editar o arquivo.
#         Exemplo:  AI_BOX_JAIL_FLAGS="--allow-host exemplo.com" ai-box
#       Flags novas podem gerar uma nova pergunta de aprovação no ai-jail.
#
# PROJETOS SIMULTÂNEOS (comando para guardar)
#   Uso previsto hoje: um projeto por vez. Se precisar de dois, em dois
#   terminais, reduzindo o teto de cada container (o servidor é um só):
#
#       cd ~/projects/projeto-A && AI_BOX_MEM=1500m AI_BOX_CPUS=3 ai-box
#       cd ~/projects/projeto-B && AI_BOX_MEM=1500m AI_BOX_CPUS=3 ai-box
#
#   Conta de RAM (8 GB no PC; WSL limitado a 5 GB): servidor 1 GB + 2 x 1,5 GB
#   = 4 GB. Com o padrão de 3g cada, dois projetos estouram o limite do WSL.
#
# MEMÓRIA ISOLADA POR PROJETO (.ai-memory.toml)
#   cd ~/projects/websocketTest && ai-box init      (função no fim do arquivo)
#   Usa a hierarquia de pastas: workspace = pasta-mãe, project = pasta do projeto.
#   Para outro workspace: ai-box init cliente-a
#
# PRÉ-REQUISITOS
#   Imagem "ai-box" (passo 1, com a correção dos hooks), teste do bwrap OK
#   (passo 2) e login do Claude feito uma vez (volume ai-box-home).
#
# SOBRE A FORMA DESTE ARQUIVO
#   Em shell, comentário NÃO pode ficar entre linhas terminadas em "\". Por isso
#   as flags ficam em LISTAS (arrays) com um comentário em cada flag. O efeito
#   é idêntico a escrever o comando numa linha só.
#
# =============================================================================


# -----------------------------------------------------------------------------
# _ai_box_token  —  devolve o token do servidor de memória (cria se faltar)
# -----------------------------------------------------------------------------
#   [ -f ARQUIVO ] || openssl rand -hex 24 > ARQUIVO
#     [ -f ... ]  testa "o arquivo existe?".   ||  executa o lado direito só
#     se o esquerdo for falso. openssl rand -hex 24 → 48 caracteres hex
#     aleatórios (ex.: 9f2c41b07a...).  Resultado: o token nasce na primeira
#     execução e é reaproveitado depois.
#   cat ARQUIVO  imprime o token (quem chama captura com $(...)).
#   TROCAR O TOKEN: apagar só o arquivo NÃO basta, o servidor já nasceu com o
#   antigo. Faça: docker rm -f ai-memory-server && rm ~/.ai-box-token
#   (os dados ficam no volume ai-memory-data, nada se perde).
_ai_box_token() {
  [ -f ~/.ai-box-token ] || openssl rand -hex 24 > ~/.ai-box-token
  cat ~/.ai-box-token
}


# -----------------------------------------------------------------------------
# _ai_box_server_up  —  garante o container do servidor criado e ligado
# -----------------------------------------------------------------------------
_ai_box_server_up() {
  local TOKEN; TOKEN=$(_ai_box_token)

  local -a server_flags=(
    # -d  roda em segundo plano e devolve o terminal.
    -d

    # --name ai-memory-server
    #     Nome fixo: é por ele que os containers de projeto entram na rede do
    #     servidor e que você o controla (docker stop/start/logs).
    --name ai-memory-server

    # --restart unless-stopped
    #     Religa sozinho quando o Docker Desktop abre, a menos que você o tenha
    #     parado de propósito.
    --restart unless-stopped

    # --memory 1g   teto de 1 GB de RAM (protege seus 8 GB).
    --memory 1g

    # (sem -p) Por padrão NENHUMA porta do servidor é publicada no seu PC. Os
    #     containers de projeto falam com ele pela rede compartilhada
    #     (--network container:...), então não precisam de porta no host. Isso
    #     evita expor o servidor e evita conflito com outro serviço que já use a
    #     49374 (um servidor de memória de outro projeto deixou este container
    #     sem rede). Para abrir a interface web, veja AI_BOX_WEB_PORT abaixo.

    # -v ai-memory-data:/data
    #     Volume nomeado com banco, wiki e modelos. Sobrevive a recriar o container.
    -v ai-memory-data:/data

    # -e AI_MEMORY_AUTH_TOKEN="$TOKEN"
    #     Token exigido pelo servidor (no Docker ele escuta em 0.0.0.0 e, fora do
    #     loopback, se recusa a subir sem token; o log mostrou "auth=true").
    -e AI_MEMORY_AUTH_TOKEN="$TOKEN"
  )

  # AI_BOX_WEB_PORT (opcional): publica a interface web SÓ no loopback do PC
  #   (127.0.0.1, nunca na rede). Exemplo, ao CRIAR o servidor:
  #       docker rm -f ai-memory-server; AI_BOX_WEB_PORT=49375 ai-box --mcp-setup
  #   e abra http://127.0.0.1:49375/web . Escolha uma porta livre.
  [ -n "${AI_BOX_WEB_PORT:-}" ] && server_flags+=( -p "127.0.0.1:${AI_BOX_WEB_PORT}:49374" )

  # docker inspect NOME >/dev/null 2>&1 || docker run ...
  #   inspect sai com sucesso se o container existe; >/dev/null 2>&1 esconde a
  #   saída; || cria o servidor SÓ se ele não existir.
  docker inspect ai-memory-server >/dev/null 2>&1 || docker run "${server_flags[@]}" akitaonrails/ai-memory:latest

  # docker start: garante o servidor ligado; repetir é seguro.
  docker start ai-memory-server >/dev/null
}


# -----------------------------------------------------------------------------
# _ai_box_policy_reset  —  apaga a aprovação salva do ai-jail desta pasta
# -----------------------------------------------------------------------------
#   Onde fica a aprovação: no volume ai-box-home, em
#     /home/dev/.config/ai-jail/projects/<nome-da-pasta>-<hash>.toml
#   (o seu log mostrou, por exemplo, websocketTest-43a36e7a792fe8522246.toml).
#   Sem esse arquivo o ai-jail considera o projeto novo e refaz a tela de
#   configuração.
#
#   Quais arquivos são "deste projeto" (_AI_BOX_POLICY_PICK, roda no container):
#     1) só NOME-<20 hex>.toml. Antes era NOME-*.toml, e o --config no projeto
#        "app" apagava também a aprovação de "app-web" (app-web-<hash>.toml).
#     2) entre esses, se algum cita o caminho exato do projeto ("$PWD" entre
#        aspas, como o ai-jail grava), fica só ele. Assim duas pastas com o MESMO
#        nome em caminhos diferentes não se apagam. Se nenhum cita o caminho,
#        valem todos os do passo 1 (só serão perguntados de novo; nada se perde).
#   A lista do .ai-box.toml (allow_sites, mask) NÃO fica aqui: o --config não a
#   toca. Ele só zera a confirmação das listas, que é pedida de novo.
_AI_BOX_POLICY_PICK='
  dir=/home/dev/.config/ai-jail/projects; name=$1; path=$2
  h="[0-9a-f]"; hex="$h$h$h$h$h$h$h$h$h$h$h$h$h$h$h$h$h$h$h$h"
  all=""; exact=""
  for f in "$dir"/"$name"-$hex.toml; do
    [ -e "$f" ] || continue
    all="$all$f
"
    grep -qF "\"$path\"" "$f" 2>/dev/null && exact="$exact$f
"
  done
  if [ -n "$exact" ]; then printf "%s" "$exact"; else printf "%s" "$all"; fi
'

_ai_box_policy_reset() {
  local name; name=$(basename "$PWD")
  echo "ai-box: resetando as permissões do ai-jail para '$PWD' (a tela de configuração vai aparecer de novo)."
  docker run --rm --user 1000:1000 -v ai-box-home:/home/dev ai-box sh -c '
    pick=$1; shift
    files=$(sh -c "$pick" _ "$@")
    if [ -z "$files" ]; then
      echo "(nenhuma aprovação salva para este projeto; a configuração será pedida de qualquer forma)"
    else
      printf "%s\n" "$files" | while IFS= read -r f; do rm -f "$f" && echo "removido: $f"; done
    fi
  ' _ "$_AI_BOX_POLICY_PICK" "$name" "$PWD"
  rm -f "$(_ai_box_lists_stamp)"
}


# -----------------------------------------------------------------------------
# _ai_box_policy_show  —  mostra a aprovação salva e as listas do .ai-box.toml
# -----------------------------------------------------------------------------
_ai_box_policy_show() {
  docker run --rm --user 1000:1000 -v ai-box-home:/home/dev ai-box sh -c '
    pick=$1; shift
    files=$(sh -c "$pick" _ "$@")
    [ -n "$files" ] || { echo "(nenhuma aprovação salva do ai-jail para este projeto)"; exit 0; }
    printf "%s\n" "$files" | while IFS= read -r f; do echo "# $f"; cat "$f"; echo; done
  ' _ "$_AI_BOX_POLICY_PICK" "$(basename "$PWD")" "$PWD"
  echo "# .ai-box.toml (listas do projeto)"
  if [ -f .ai-box.toml ]; then
    local tl; tl=$(_ai_box_tools_current) || return $?
    if grep -qs '^[[:space:]]*tools[[:space:]]*=' .ai-box.toml; then
      if [ -n "$tl" ]; then echo "ferramentas: ${tl//$'\n'/, }"; else echo "ferramentas: nenhuma (só a base)"; fi
    else
      echo "ferramentas: não declaradas (só a base)"
    fi
    _ai_box_lists_text || return $?
    if [ -f "$(_ai_box_lists_stamp)" ] && [ "$(_ai_box_lists_text)" = "$(cat "$(_ai_box_lists_stamp)")" ]; then
      echo "(confirmadas)"
    else
      echo "(ainda não confirmadas: o próximo ai-box vai perguntar)"
    fi
  else
    echo "(sem .ai-box.toml)"
  fi
}


# -----------------------------------------------------------------------------
# LISTAS DO PROJETO (.ai-box.toml): sites liberados e máscaras
# -----------------------------------------------------------------------------
#   Arquivo na raiz do projeto, versionado no git. O --config nunca o toca.
#   (O imports, pastas de apoio, está em "PASTAS DE APOIO", mais abaixo.)
#
#       allow_sites = [
#         "docs.python.org",        # vira --allow-host docs.python.org
#         "exemplo.com:8443",       # porta específica
#       ]
#       mask = [".env", ".env.*"]  # vira --mask .env --mask .env.*
#
#   - O site libera também os subdomínios (regra do --allow-host do ai-jail), nas
#     portas 443 e 80, ou só na porta indicada. Somam-se à lista padrão do
#     ai-jail (registries, github...). Curinga "*." é desnecessário.
#   - mask: o arquivo/glob aparece vazio para o agente (relativo ao projeto).
#     Pela linha de comando: ai-box --mask .env.local (grava no mask) ou
#     ai-box --mask-once .env.local (só nesta sessão; não pede confirmação,
#     porque máscara só tira acesso). Valem também nas pastas de apoio.
#   - Valores entre aspas; "#" começa comentário (não use # dentro dos valores).
#
#   CONFIRMAÇÃO: o agente pode editar o .ai-box.toml (o projeto é gravável no
#   jail). Para ele não se dar acesso sozinho, a cada mudança das listas o ai-box
#   mostra o que vai valer e pede "s" FORA do jail, antes de abrir. A versão
#   confirmada fica em ~/.config/ai-box/lists/<hash do caminho> (no WSL, fora do
#   alcance do agente). Clone novo ou --config: pergunta de novo.

# _ai_box_list CHAVE  —  imprime os valores de CHAVE = [ ... ] do .ai-box.toml
#   awk: tira comentários, acha "CHAVE =", junta as linhas até o "]" e devolve
#   cada valor entre aspas (duplas ou simples), um por linha.
_ai_box_list() {
  awk -v k="$1" '
    { sub(/#.*/, "") }
    !inl && !done && $0 ~ "^[ \t]*" k "[ \t]*=" { inl = 1; sub(/^[^=]*=/, "") }
    inl { buf = buf " " $0; if ($0 ~ /\]/) { inl = 0; done = 1 } }
    END { gsub(/'\''/, "\"", buf); n = split(buf, p, "\""); for (i = 2; i <= n; i += 2) if (p[i] != "") print p[i] }
  ' .ai-box.toml
}

# _ai_box_mask_valid VALOR  —  máscara aceita: não vazia, sem espaços, aspas ou
#   "#" (quebrariam o .ai-box.toml) e sem começar com "-" (viraria flag).
_ai_box_mask_valid() {
  [[ -n "$1" && "$1" != -* && "$1" != *[[:space:]\"\'#]* ]]
}

# _ai_box_masks_add VALOR...  —  ai-box --mask: valida e acrescenta ao mask do
#   .ai-box.toml (sem repetir).
_ai_box_masks_add() {
  local -a cur=()
  local v c dup
  mapfile -t cur < <([ -f .ai-box.toml ] && _ai_box_list mask)
  for v in "$@"; do
    _ai_box_mask_valid "$v" || { echo "ai-box: --mask: valor inválido: '$v' (sem espaços, aspas ou #, e sem começar com -); nada foi gravado nem aberto." >&2; return 1; }
    dup=0; for c in ${cur[@]+"${cur[@]}"}; do [ "$c" = "$v" ] && dup=1; done
    [ "$dup" = 1 ] || cur+=("$v")
  done
  _ai_box_toml_write_list mask ${cur[@]+"${cur[@]}"}
  echo "ai-box: máscaras deste projeto: ${cur[*]} (gravado no .ai-box.toml)"
}

# _ai_box_lists_text  —  listas validadas, em texto estável (uma linha por item).
#   Sai com erro se algum valor for inválido (nada é aplicado).
_ai_box_lists_text() {
  local v bad=0 tools out=""
  tools=$(_ai_box_tools_current) || return 1
  while IFS= read -r v; do
    if [[ "$v" =~ ^[A-Za-z0-9][A-Za-z0-9.-]*(:[0-9]{1,5})?$ ]]; then out+="allow_sites $v"$'\n'
    else echo "ai-box: .ai-box.toml: site inválido em allow_sites: '$v' (use host ou host:porta)" >&2; bad=1; fi
  done < <(_ai_box_list allow_sites)
  # sites que as ferramentas precisam (# hosts: do catálogo)
  if [ -n "$tools" ]; then
    while IFS= read -r v; do out+="allow_sites $v"$'\n'; done < <(_ai_box_tools_hosts $tools)
  fi
  while IFS= read -r v; do
    if _ai_box_mask_valid "$v"; then out+="mask $v"$'\n'
    else echo "ai-box: .ai-box.toml: valor inválido em mask: '$v' (sem espaços e sem começar com -)" >&2; bad=1; fi
  done < <(_ai_box_list mask)
  # pastas de apoio: já resolvidas (caminho absoluto real). Pasta que não existe
  # só gera aviso e fica de fora (quando aparecer, a lista muda e pergunta de novo).
  local rc
  while IFS= read -r v; do
    rc=0; v=$(_ai_box_import_resolve "$v") || rc=$?
    case "$rc" in 0) out+="imports $v"$'\n' ;; 2) ;; *) bad=1 ;; esac
  done < <(_ai_box_list imports)
  [ "$bad" = 0 ] || return 1
  out=$(printf '%s' "$out" | awk '!seen[$0]++')
  _ai_box_imports_dup_dest "$out" || return 1
  [ -z "$out" ] || printf '%s\n' "$out"
}

# _ai_box_lists_stamp  —  caminho da versão confirmada das listas deste projeto
_ai_box_lists_stamp() {
  local h; h=$(printf '%s' "$PWD" | sha256sum | cut -c1-32)
  echo "${XDG_CONFIG_HOME:-$HOME/.config}/ai-box/lists/$h"
}

# -----------------------------------------------------------------------------
# FERRAMENTAS DO PROJETO (tools no .ai-box.toml, flags --go --postgres ...)
# -----------------------------------------------------------------------------
#   ai-box --go --postgres   acrescenta go e postgres ao tools do .ai-box.toml e abre
#   ai-box                   lê o tools do .ai-box.toml e abre com o ambiente pronto
#   ai-box --no-tools        grava tools = [] (só a base)
#   ai-box --no-tools --node troca tudo: zera e grava só node
#   ai-box --tools           lista o catálogo (não abre nada)
#
#   Catálogo: .setup/tools/NN-nome.sh (um arquivo por ferramenta; o NN fixa a
#   ordem das camadas). Cabeçalho de cada um:
#     # desc:      descrição            # aliases: outros nomes de flag
#     # needs:     dependências         # conflicts: não combina com
#     # hosts:     sites extras liberados no jail (além da lista padrão do
#     #            ai-jail); entram na CONFIRMAÇÃO das listas, como o allow_sites
#     # check:     comando que prova que instalou (usado pelo 09-test-tools.sh)
#   Nova ferramenta = novo arquivo. O _prelude.sh vai antes de cada script.
#
#   Imagem: ai-box-tools:<nomes> = base ai-box + uma camada por ferramenta, na
#   ordem do catálogo (combinações com o mesmo começo reaproveitam o cache).
#   Construída na primeira vez e de novo só quando a base ou um script muda
#   (rótulo ai-box.sig). Forçar: AI_BOX_REBUILD_TOOLS=1 ai-box.

_ai_box_tools_dir() { echo "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/tools"; }

# _ai_box_tool_meta ARQUIVO CAMPO  —  valor de "# CAMPO:" no cabeçalho
_ai_box_tool_meta() { sed -n "s/^# $2:[[:space:]]*//p" "$1" | head -1; }

# _ai_box_tool_file NOME  —  arquivo da ferramenta (pelo nome ou alias); erro se não existe
_ai_box_tool_file() {
  local f n a
  for f in "$(_ai_box_tools_dir)"/[0-9]*-*.sh; do
    [ -e "$f" ] || continue
    n=$(basename "$f" .sh); n=${n#*-}
    if [ "$1" = "$n" ]; then echo "$f"; return 0; fi
    for a in $(_ai_box_tool_meta "$f" aliases); do
      [ "$1" = "$a" ] && { echo "$f"; return 0; }
    done
  done
  return 1
}

# _ai_box_tools_expand NOME...  —  nomes canônicos com as dependências, sem
#   repetir, na ordem do catálogo (um por linha). Erro se algum não existe ou
#   se dois não combinam.
_ai_box_tools_expand() {
  local -a queue=("$@") files=()
  local t f d seen=" " sorted c
  while [ ${#queue[@]} -gt 0 ]; do
    t=${queue[0]}; queue=("${queue[@]:1}")
    f=$(_ai_box_tool_file "$t") || { echo "ai-box: ferramenta desconhecida: '$t' (veja: ai-box --tools)" >&2; return 1; }
    case "$seen" in *" $f "*) continue ;; esac
    seen="$seen$f "; files+=("$f")
    for d in $(_ai_box_tool_meta "$f" needs); do queue+=("$d"); done
  done
  [ ${#files[@]} -gt 0 ] || return 0
  sorted=$(printf '%s\n' "${files[@]}" | sort)
  while IFS= read -r f; do
    for c in $(_ai_box_tool_meta "$f" conflicts); do
      if printf '%s\n' "$sorted" | grep -q "/[0-9]*-$c\.sh$"; then
        t=$(basename "$f" .sh); echo "ai-box: '${t#*-}' e '$c' não podem ser usados juntos." >&2; return 1
      fi
    done
  done <<<"$sorted"
  while IFS= read -r f; do t=$(basename "$f" .sh); echo "${t#*-}"; done <<<"$sorted"
}

# _ai_box_tools_hosts NOME...  —  sites extras das ferramentas (um por linha)
_ai_box_tools_hosts() {
  local t h
  for t in "$@"; do
    for h in $(_ai_box_tool_meta "$(_ai_box_tool_file "$t")" hosts); do echo "$h"; done
  done
}

# _ai_box_tools_write NOME...  —  grava tools = [...] no .ai-box.toml
_ai_box_tools_write() { _ai_box_toml_write_list tools "$@"; }

# _ai_box_tools_add ZERA NOME...  —  flags de ferramenta: soma NOME... ao tools
#   do .ai-box.toml (ZERA=1, vindo do --no-tools, parte de uma lista vazia),
#   expande dependências e grava. Imprime a lista final.
_ai_box_tools_add() {
  local reset=$1; shift
  local -a cur=()
  local tlist t
  [ "$reset" = 1 ] || mapfile -t cur < <([ -f .ai-box.toml ] && _ai_box_list tools)
  tlist=$(_ai_box_tools_expand ${cur[@]+"${cur[@]}"} "$@") || return 1
  _ai_box_tools_write $tlist
  if [ -n "$tlist" ]; then t=${tlist//$'\n'/, }; else t="nenhuma, só a base"; fi
  echo "ai-box: ferramentas deste projeto: $t (gravado no .ai-box.toml)"
}

# _ai_box_toml_write_list CHAVE VALOR...  —  grava CHAVE = [...] no .ai-box.toml
#   (troca o que havia; o resto do arquivo fica como está)
_ai_box_toml_write_list() {
  local key=$1; shift
  local line="$key = [" t sep="" tmp
  for t in "$@"; do line="$line$sep\"$t\""; sep=", "; done
  line="$line]"
  if [ -f .ai-box.toml ]; then
    tmp=$(mktemp)
    awk -v k="$key" '
      !skip && $0 ~ "^[ \t]*" k "[ \t]*=" { skip = 1 }
      skip { if ($0 ~ /\]/) skip = 0; next }
      { print }
    ' .ai-box.toml > "$tmp" && cat "$tmp" > .ai-box.toml; rm -f "$tmp"
  fi
  printf '%s\n' "$line" >> .ai-box.toml
}

# _ai_box_tools_catalog  —  ai-box --tools
_ai_box_tools_catalog() {
  local f n
  echo "Ferramentas (use como flag: ai-box --go --postgres; outros nomes entre parênteses):"
  for f in "$(_ai_box_tools_dir)"/[0-9]*-*.sh; do
    n=$(basename "$f" .sh); n=${n#*-}
    printf '  --%-10s %s' "$n" "$(_ai_box_tool_meta "$f" desc)"
    [ -n "$(_ai_box_tool_meta "$f" aliases)" ] && printf ' (%s)' "$(_ai_box_tool_meta "$f" aliases)"
    echo
  done
  echo "  --no-tools   só a base (git, curl, make, python3...)"
}

# _ai_box_tools_dockerfile SIG NOME...  —  Dockerfile da imagem de ferramentas.
#   Cada script vai em base64 numa linha RUN (sem depender do BuildKit).
_ai_box_tools_dockerfile() {
  local sig=$1; shift
  local dir t b64; dir=$(_ai_box_tools_dir)
  echo "FROM ai-box"
  echo "USER root"
  for t in "$@"; do
    b64=$(cat "$dir/_prelude.sh" "$(_ai_box_tool_file "$t")" | base64 -w0)
    echo "RUN echo $b64 | base64 -d | bash"
  done
  echo "USER dev"
  echo "LABEL ai-box.sig=\"$sig\" ai-box.tools=\"$*\""
}

# _ai_box_image NOME...  —  imprime a imagem a usar (constrói se precisar).
#   Sem ferramentas: a base "ai-box".
_ai_box_image() {
  [ $# -gt 0 ] || { echo ai-box; return 0; }
  local base sig tag img cur dir t
  base=$(docker image inspect -f '{{.Id}}' ai-box 2>/dev/null) \
    || { echo "ai-box: a imagem ai-box não existe (rode ./setup.sh 1)." >&2; return 1; }
  dir=$(_ai_box_tools_dir)
  sig=$( { echo "$base"; cat "$dir/_prelude.sh"; for t in "$@"; do cat "$(_ai_box_tool_file "$t")"; done; } | sha256sum | cut -c1-32)
  tag=$(IFS=-; echo "$*")
  [ ${#tag} -le 100 ] || tag=$(printf '%s' "$*" | sha256sum | cut -c1-16)
  img="ai-box-tools:$tag"
  cur=$(docker image inspect -f '{{index .Config.Labels "ai-box.sig"}}' "$img" 2>/dev/null || true)
  if [ "$cur" != "$sig" ] || [ -n "${AI_BOX_REBUILD_TOOLS:-}" ]; then
    echo "ai-box: preparando o ambiente ($*): só na primeira vez ou quando algo muda." >&2
    _ai_box_tools_dockerfile "$sig" "$@" | docker build -t "$img" - >&2 \
      || { echo "ai-box: falhou a instalação das ferramentas ($*). Nada foi aberto." >&2; return 1; }
  fi
  echo "$img"
}

# _ai_box_tools_current  —  ferramentas do .ai-box.toml, expandidas (uma por linha)
_ai_box_tools_current() {
  [ -f .ai-box.toml ] || return 0
  local -a t=()
  mapfile -t t < <(_ai_box_list tools)
  [ ${#t[@]} -gt 0 ] || return 0
  _ai_box_tools_expand "${t[@]}"
}


# _ai_box_lists_flags  —  preenche os arrays lists_jail (flags do ai-jail) e
#   lists_run (flags do docker run) do chamador, pedindo confirmação se as listas
#   mudaram desde a última vez. Usa também imports_once do chamador (pastas do
#   --import-once), que é confirmada a cada vez e nunca é gravada, e masks_once
#   (--mask-once), que só avisa: máscara tira acesso, não precisa de "s".
_ai_box_lists_flags() {
  lists_jail=(); lists_run=()
  local text="" stamp old ans kind v once="" rc
  if [ -f .ai-box.toml ]; then
    text=$(_ai_box_lists_text) || { echo "ai-box: corrija o .ai-box.toml; nada foi aberto." >&2; return 1; }
    stamp=$(_ai_box_lists_stamp)
    old=""; [ -f "$stamp" ] && old=$(cat "$stamp")
    if [ "$text" != "$old" ]; then
      echo "ai-box: as listas do .ai-box.toml mudaram (ou ainda não foram confirmadas neste projeto)."
      echo "  vão valer:"
      if [ -n "$text" ]; then printf '%s\n' "$text" | sed 's/^/    /'; else echo "    (nada)"; fi
      if [ -n "$old" ]; then
        echo "  antes:"; printf '%s\n' "$old" | sed 's/^/    /'
      fi
      if [ ! -t 0 ]; then echo "ai-box: sem terminal para confirmar; nada foi aberto." >&2; return 1; fi
      read -r -p "  Aplicar? [s/N] " ans
      case "$ans" in s|S|sim|y|Y) ;; *) echo "ai-box: cancelado; nada foi aberto."; return 1 ;; esac
      mkdir -p "$(dirname "$stamp")" && printf '%s' "$text" > "$stamp"
    fi
  fi

  # --import-once: confirma toda vez (não há versão salva para comparar).
  if [ ${#imports_once[@]} -gt 0 ]; then
    for v in "${imports_once[@]}"; do
      rc=0; v=$(_ai_box_import_resolve "$v") || rc=$?
      case "$rc" in 0) once+="imports $v"$'\n' ;; 2) ;; *) echo "ai-box: nada foi aberto." >&2; return 1 ;; esac
    done
    once=$(printf '%s' "$once" | awk -v t="$text" 'BEGIN { n = split(t, l, "\n"); for (i = 1; i <= n; i++) have[l[i]] = 1 } !have[$0] && !seen[$0]++')
    if [ -n "$once" ]; then
      _ai_box_imports_dup_dest "$text"$'\n'"$once" || { echo "ai-box: nada foi aberto." >&2; return 1; }
      echo "ai-box: pastas de apoio só nesta sessão (não grava no .ai-box.toml):"
      printf '%s\n' "$once" | sed 's/^/    /'
      if [ ! -t 0 ]; then echo "ai-box: sem terminal para confirmar; nada foi aberto." >&2; return 1; fi
      read -r -p "  Aplicar? [s/N] " ans
      case "$ans" in s|S|sim|y|Y) ;; *) echo "ai-box: cancelado; nada foi aberto."; return 1 ;; esac
      text+=$'\n'"$once"
    fi
  fi

  # --mask-once: só nesta sessão; entra no texto para valer também nas pastas
  # de apoio. Sem confirmação (esconder arquivo não dá acesso a nada).
  if [ ${#masks_once[@]} -gt 0 ]; then
    for v in "${masks_once[@]}"; do
      _ai_box_mask_valid "$v" || { echo "ai-box: --mask-once: valor inválido: '$v' (sem espaços, aspas ou #, e sem começar com -); nada foi aberto." >&2; return 1; }
      text+=$'\n'"mask $v"
    done
    echo "ai-box: máscaras só nesta sessão (não grava no .ai-box.toml): ${masks_once[*]}" >&2
  fi

  # máscaras do projeto, repetidas em cada pasta de apoio (relativas a ela)
  local -a masks=() dests=()
  local src dest m
  while read -r kind v; do
    case "$kind" in
      allow_sites) lists_jail+=( --allow-host "$v" ) ;;
      mask)        lists_jail+=( --mask "$v" ); masks+=("$v") ;;
      imports)
        src=${v%%:*}; dest=${v#*:}; [ "$v" = "$src" ] && dest=$src
        # Docker: host SRC -> DEST, só leitura. ai-jail: DEST já existe no
        # container, então mapeia no mesmo caminho, só leitura (--map).
        lists_run+=( -v "$src:$dest:ro" )
        lists_jail+=( --map "$dest" )
        dests+=("$dest") ;;
    esac
  done <<<"$text"
  for dest in ${dests[@]+"${dests[@]}"}; do
    for m in ${masks[@]+"${masks[@]}"}; do lists_jail+=( --mask "$dest/$m" ); done
  done
  [ ${#dests[@]} -eq 0 ] || echo "ai-box: pastas de apoio (só leitura): ${dests[*]}" >&2
}


# -----------------------------------------------------------------------------
# PASTAS DE APOIO (imports no .ai-box.toml, flags --import / --import-once)
# -----------------------------------------------------------------------------
#       imports = [
#         "../docs-api",                     # aparece no mesmo caminho do host
#         "~/specs/pagamentos:/apoio/specs", # aparece como /apoio/specs
#       ]
#
#   ai-box --import ../docs-api        acrescenta ao imports do .ai-box.toml e abre
#   ai-box --import-once ../docs-api   só nesta sessão (não grava)
#
#   - Somente leitura nas duas camadas: -v ...:ro no Docker e --map no ai-jail.
#   - As máscaras do projeto (mask) valem também em cada pasta de apoio, com o
#     mesmo caminho relativo: ".env" esconde <pasta>/.env.
#   - Caminho relativo: a partir da pasta do projeto; "~": o home do WSL.
#   - Recusa: "/", o home inteiro, pastas do Windows (/mnt/...), o projeto ou
#     pastas que o contenham ou estejam dentro dele. O apelido (depois de ":")
#     tem de ser absoluto e não pode cair em pastas do sistema da caixa.
#   - Pasta que não existe: só aviso; abre sem ela.
#   - Entram na mesma confirmação "Aplicar? [s/N]" das outras listas.

# _ai_box_import_resolve VALOR  —  imprime "ORIGEM" ou "ORIGEM:DESTINO" com a
#   origem real (realpath) do host. Saída 0 = ok; 1 = inválido (erro já
#   impresso); 2 = pasta não existe (aviso já impresso).
_ai_box_import_resolve() {
  local spec=$1 src dest="" real proj home p
  if [[ "$spec" == *:* ]]; then src=${spec%%:*}; dest=${spec#*:}; else src=$spec; fi
  if [ -z "$src" ] || [[ "$spec" == *\"* || "$spec" == -* ]]; then
    echo "ai-box: imports: valor inválido: '$spec'" >&2; return 1
  fi
  case "$src" in
    "~")   src=$HOME ;;
    "~/"*) src="$HOME/${src#\~/}" ;;
    /*)    ;;
    *)     src="$PWD/$src" ;;
  esac
  if [[ "$src" == /mnt/* ]]; then
    echo "ai-box: imports: '$spec' é pasta do Windows (/mnt/...); use pastas do Linux do WSL." >&2; return 1
  fi
  if [ ! -e "$src" ]; then
    echo "ai-box: aviso: pasta de apoio '$spec' não existe; seguindo sem ela." >&2; return 2
  fi
  [ -d "$src" ] || { echo "ai-box: imports: '$spec' não é uma pasta." >&2; return 1; }
  real=$(realpath -e -- "$src") || return 1
  proj=$(realpath -e -- "$PWD"); home=$(realpath -m -- "$HOME")
  if [[ "$real" == /mnt/* ]]; then
    echo "ai-box: imports: '$spec' aponta para pasta do Windows ($real); use pastas do Linux do WSL." >&2; return 1
  fi
  if [ "$real" = / ] || [ "$real" = "$home" ]; then
    echo "ai-box: imports: '$spec' é a raiz ou o home inteiro; escolha uma pasta específica." >&2; return 1
  fi
  if [[ "$proj/" == "$real"/* ]]; then
    echo "ai-box: imports: '$spec' é o projeto ou contém o projeto." >&2; return 1
  fi
  if [[ "$real/" == "$proj"/* ]]; then
    echo "ai-box: imports: '$spec' está dentro do projeto (já visível)." >&2; return 1
  fi
  [ -n "$dest" ] || dest=$real
  if [[ "$dest" != /* || "$dest" == *:* || "$dest" =~ (^|/)\.\.?(/|$) || "$dest" == *//* ]]; then
    echo "ai-box: imports: apelido inválido em '$spec' (use caminho absoluto, ex.: /apoio/docs)." >&2; return 1
  fi
  dest=${dest%/}
  [ -n "$dest" ] || { echo "ai-box: imports: apelido '/' não é permitido." >&2; return 1; }
  for p in /bin /boot /dev /etc /home/dev /lib /lib32 /lib64 /libx32 /opt /proc /root /run /sbin /sys /tmp /usr /var; do
    if [[ "$dest/" == "$p"/* ]]; then
      echo "ai-box: imports: '$dest' cai em pasta do sistema da caixa ($p); use um apelido, ex.: /apoio/nome." >&2; return 1
    fi
  done
  if [[ "$proj/" == "$dest"/* || "$dest/" == "$proj"/* ]]; then
    echo "ai-box: imports: '$dest' se sobrepõe ao projeto." >&2; return 1
  fi
  if [ "$dest" = "$real" ]; then echo "$real"; else echo "$real:$dest"; fi
}

# _ai_box_imports_dup_dest TEXTO  —  erro se duas pastas de apoio caem no mesmo
#   destino ou uma dentro da outra.
_ai_box_imports_dup_dest() {
  printf '%s\n' "$1" | awk '
    $1 == "imports" { v = substr($0, 9); i = index(v, ":"); d[++n] = (i ? substr(v, i + 1) : v) }
    END {
      for (a = 1; a <= n; a++) for (b = 1; b <= n; b++)
        if (a != b && (d[a] == d[b] || index(d[b] "/", d[a] "/") == 1)) {
          printf "ai-box: imports: destinos se sobrepõem: %s e %s\n", d[a], d[b] > "/dev/stderr"; exit 1
        }
    }'
}

# _ai_box_imports_add VALOR...  —  ai-box --import: valida e acrescenta ao imports
#   do .ai-box.toml (grava como você escreveu; relativo continua relativo).
_ai_box_imports_add() {
  local -a cur=()
  local v c dup rc tmp=""
  mapfile -t cur < <([ -f .ai-box.toml ] && _ai_box_list imports)
  for v in "$@"; do
    rc=0; _ai_box_import_resolve "$v" >/dev/null 2>"${tmp:=$(mktemp)}" || rc=$?
    if [ "$rc" = 2 ]; then echo "ai-box: --import: a pasta '$v' não existe." >&2
    elif [ "$rc" != 0 ]; then cat "$tmp" >&2; fi
    [ "$rc" = 0 ] || { rm -f "$tmp"; echo "ai-box: nada foi gravado nem aberto." >&2; return 1; }
    dup=0; for c in ${cur[@]+"${cur[@]}"}; do [ "$c" = "$v" ] && dup=1; done
    [ "$dup" = 1 ] || cur+=("$v")
  done
  rm -f "$tmp"
  _ai_box_toml_write_list imports ${cur[@]+"${cur[@]}"}
  echo "ai-box: pastas de apoio deste projeto: ${cur[*]} (gravado no .ai-box.toml)"
}


# -----------------------------------------------------------------------------
# _ai_box_mcp_setup  —  registra o MCP do ai-memory no Claude, FORA do jail
# -----------------------------------------------------------------------------
#   Por que fora do jail: dentro dele o ~/.claude.json é montado como arquivo
#   (agent-state) e o ai-memory o atualiza criando um arquivo temporário e
#   renomeando; renomear sobre um arquivo montado dá "Device or resource busy".
#   Aqui o HOME é o volume normal, sem montagem de arquivo, e a escrita funciona.
#
#   --network container:ai-memory-server   mesma rede do servidor (127.0.0.1:49374).
#   -e AI_MEMORY_AUTH_TOKEN                token do servidor para o install-mcp.
#   -v ai-box-home:/home/dev               o MESMO HOME usado nas sessões.
#   ai-memory install-mcp --client claude-code --apply
#                                          comando indicado pelo próprio ai-memory
#                                          no seu log ("Wire it manually with ...").
_ai_box_mcp_setup() {
  local TOKEN; TOKEN=$(_ai_box_token)
  _ai_box_server_up
  docker run --rm --user 1000:1000 \
    --network container:ai-memory-server \
    -e AI_MEMORY_AUTH_TOKEN="$TOKEN" \
    -v ai-box-home:/home/dev \
    ai-box ai-memory install-mcp --client claude-code --apply
}


# -----------------------------------------------------------------------------
# _ai_box_login  —  login do Claude FORA do jail
# -----------------------------------------------------------------------------
#   Por que fora do jail: o jail só deixa o tráfego passar para uma lista de
#   hosts, e a tela de login precisa falar com o serviço de autenticação.
#   Aqui o container tem rede normal, mas NÃO monta o seu projeto e não usa
#   --yolo: só serve para autenticar.
#
#   -v ai-box-home:/home/dev   o MESMO HOME das sessões: o login gravado aqui
#                              (~/.claude e ~/.claude.json) é o que o jail usa.
#   -w /home/dev               pasta de trabalho neutra (não usa /workspace).
#   claude auth login          fluxo de login por linha de comando: imprime o
#                              link e espera o código colado no terminal.
_ai_box_login() {
  echo "ai-box: login do Claude fora do jail (claude auth login)."
  echo "  1) copie o link e abra no navegador do Windows   2) cole o código aqui quando pedir"
  docker run --rm -it --user 1000:1000 -w /home/dev -v ai-box-home:/home/dev ai-box claude auth login
}

# _ai_box_status  —  mostra o estado do login (saída 0 = logado, 1 = não)
_ai_box_status() {
  docker run --rm --user 1000:1000 -w /home/dev -v ai-box-home:/home/dev ai-box claude auth status --text
}

# -----------------------------------------------------------------------------
# _ai_box_install_local  —  instala o Ollama numa imagem ai-box já existente
# -----------------------------------------------------------------------------
#   Reconstrói a imagem com INSTALL_OLLAMA=1 usando o 01-build-image.sh que está ao
#   lado deste arquivo. As camadas anteriores vêm do cache do Docker; só a camada do
#   Ollama é refeita (baixa uns 2,4 GB). Os modelos do volume ollama-models não são
#   tocados. Para voltar à imagem sem Ollama: ./setup.sh 1 (padrão --local-no).
_ai_box_install_local() {
  local dir; dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  if [ ! -f "$dir/01-build-image.sh" ]; then
    echo "ai-box --install-local: não achei 01-build-image.sh ao lado do 03 ($dir)." >&2
    return 1
  fi
  echo "ai-box: reconstruindo a imagem COM Ollama (só a camada do Ollama é refeita)."
  AI_BOX_INSTALL_OLLAMA=1 bash "$dir/01-build-image.sh"
}


# -----------------------------------------------------------------------------
# UM CONTAINER POR PROJETO (nome fixo)
# -----------------------------------------------------------------------------
#   Cada projeto abre num container de nome fixo: ai-box-<pasta>-<hash do caminho>
#   (com --local: ...-local). Se um já estiver rodando (ex.: a janela do terminal
#   foi fechada e o container ficou vivo esperando no "Select [q]:"), o ai-box
#   avisa em vez de abrir outro, que ficaria travado esperando a memória do
#   projeto ("the workstream is held by ...").
#     [e] entrar nele (docker attach; para sair sem fechar: Ctrl-P Ctrl-Q)
#     [p] parar o antigo e abrir um novo (docker stop: o proxy da homologação
#         ainda faz o logout)
#     [c] cancelar
#   ai-box --ps lista os containers do ai-box abertos e a pasta de cada um.

# _ai_box_cname [SUFIXO]  —  nome do container deste projeto
_ai_box_cname() {
  local b h
  b=$(basename "$PWD" | tr -c 'A-Za-z0-9_.-' '-' | sed 's/-\{2,\}/-/g; s/^[-.]*//; s/-$//' | cut -c1-40)
  h=$(printf '%s' "$PWD" | sha256sum | cut -c1-8)
  echo "ai-box-${b:-proj}-$h${1:+-$1}"
}

# _ai_box_ps  —  ai-box --ps
_ai_box_ps() {
  local out
  out=$(docker ps --filter label=ai-box.project --format '{{.ID}}\t{{.RunningFor}}\t{{.Label "ai-box.project"}}\t{{.Names}}')
  if [ -z "$out" ]; then echo "(nenhum ai-box aberto)"; return 0; fi
  if command -v column >/dev/null; then
    printf 'ID\tABERTO HÁ\tPROJETO\tNOME\n%s\n' "$out" | column -t -s $'\t'
  else
    printf '%s\n' "$out"
  fi
}

# _ai_box_claim NOME  —  garante que não há outro container com esse nome.
#   Saída 0 = pode abrir; 1 = não abrir; 2 = entrou no existente (já terminou).
_ai_box_claim() {
  local name=$1 info id st ago ans i
  info=$(docker ps -a --filter "name=^/${name}\$" --format '{{.ID}}|{{.State}}|{{.RunningFor}}' 2>/dev/null)
  [ -n "$info" ] || return 0
  IFS='|' read -r id st ago <<<"$info"
  if [ "$st" != running ]; then
    docker rm -f "$name" >/dev/null 2>&1; return 0
  fi
  echo "ai-box: já existe um ai-box aberto para este projeto (aberto: $ago, $id)." >&2
  if [ ! -t 0 ]; then echo "ai-box: sem terminal para perguntar; nada foi aberto (pare com: docker stop $name)." >&2; return 1; fi
  read -r -p "  [e] entrar nele   [p] parar e abrir um novo   [c] cancelar: " ans
  case "$ans" in
    e|E)
      echo "ai-box: entrando (para sair sem fechar: Ctrl-P Ctrl-Q; se a tela ficar parada, aperte Enter)." >&2
      docker attach "$name"; return 2 ;;
    p|P)
      echo "ai-box: parando $id..." >&2
      docker stop -t 15 "$name" >/dev/null
      # --rm remove o container logo depois de parar; espera o nome ficar livre.
      for i in 1 2 3 4 5 6 7 8 9 10; do
        docker ps -a -q --filter "name=^/${name}\$" | grep -q . || return 0
        sleep 1
      done
      docker rm -f "$name" >/dev/null 2>&1; return 0 ;;
    *) echo "ai-box: cancelado." >&2; return 1 ;;
  esac
}


# -----------------------------------------------------------------------------
# ai-box --rename DESTINO [--dry-run]  —  move a pasta do projeto levando junto
# o histórico do Claude Code (conversas e memory/) do volume ai-box-home
# -----------------------------------------------------------------------------
#   Rode na raiz do projeto, no WSL, com o ai-box dele fechado. Como é uma função
#   do shell, no fim o terminal já fica na pasta nova.
#
#   DESTINO (parecido com o mv)
#     ai-box --rename novo            só um nome: pasta-irmã, ../novo (troca o nome)
#     ai-box --rename ../work/novo    caminho (com "/"): resolvido a partir da pasta
#     ai-box --rename ~/work/novo       atual, como no shell; vira exatamente esse
#     ai-box --rename ~/mono/apps/    com "/" no fim: PARA DENTRO, ~/mono/apps/<nome-atual>
#   Diferença do mv: sem "/" no fim, uma pasta que já existe é o DESTINO, não o
#   lugar onde entrar. Assim dá para preparar o caminho final antes:
#     - não existe: cria (as pastas-mãe que faltarem são criadas após confirmar);
#     - existe e está vazia: ocupa sem perguntar;
#     - existe com arquivos: avisa e pergunta se junta [Y/n]. Nada é
#       sobrescrito: se algum arquivo existir dos dois lados com conteúdo
#       diferente, ou se os dois lados forem repositórios git, lista e aborta
#       ANTES de mexer em qualquer coisa.
#
#   O QUE MUDA
#     - a pasta (e tudo dentro, inclusive .git e .ai-memory.toml);
#     - no volume: ~/.claude/projects/<caminho codificado> da pasta e das
#       subpastas que tiverem histórico (o Claude Code troca tudo que não é
#       letra/número por "-"). Se o destino já tiver histórico, junta: as sessões
#       têm id único; no memory/, o MEMORY.md recebe as linhas que faltam e um
#       arquivo de mesmo nome com conteúdo diferente aborta (antes de mexer);
#     - a confirmação das listas do .ai-box.toml (o arquivo é o hash do caminho);
#     - git worktree repair, se houver worktrees.
#   O QUE NÃO MUDA (de propósito)
#     - .ai-memory.toml: o ai-memory segue no mesmo workspace/project;
#     - a aprovação do ai-jail: a tela aparece uma vez na pasta nova;
#     - ~/.claude/history.jsonl (prompts da seta para cima) e a telemetria já
#       coletada.
#   Se o destino ficar dentro de outro repositório git (monorepo), avisa: o
#   projeto vira um repositório aninhado. Unir os históricos é outro passo.

# _AI_BOX_MERGE_SH  —  junta SRC em DST sem sobrescrever (roda no host e no container)
#   sh -c "$_AI_BOX_MERGE_SH" _ check|apply ESPECIAL SRC DST
#   check: lista (uma por linha) o que impede juntar; nada impressa = pode.
#   apply: DST ausente ou vazio → mv; senão move o que falta, apaga de SRC as
#          cópias idênticas e (ESPECIAL=1) acrescenta ao MEMORY.md as linhas novas.
_AI_BOX_MERGE_SH='
mode=$1; special=$2; src=$3; dst=$4
same() { [ -f "$1" ] && [ -f "$2" ] && [ "$(sha256sum <"$1")" = "$(sha256sum <"$2")" ]; }
there() { [ -e "$1" ] || [ -L "$1" ]; }
mem() { [ "$special" = 1 ] && [ "${1##*/}" = MEMORY.md ] && [ -f "$src/$1" ] && [ -f "$dst/$1" ]; }
case $mode in
check)
  [ -d "$dst" ] || { there "$dst" && echo "(o destino existe e não é uma pasta)"; exit 0; }
  there "$src/.git" && there "$dst/.git" && echo ".git (os dois lados são repositórios git)"
  cd "$src" || exit 1
  find . -mindepth 1 ! -path ./.git ! -path "./.git/*" | while IFS= read -r p; do
    p=${p#./}
    there "$dst/$p" || continue
    if [ -d "$p" ] && [ ! -L "$p" ]; then
      { [ -d "$dst/$p" ] && [ ! -L "$dst/$p" ]; } || echo "$p"
    else
      mem "$p" || same "$p" "$dst/$p" || echo "$p"
    fi
  done ;;
apply)
  if ! there "$dst"; then mkdir -p "$(dirname "$dst")" && mv "$src" "$dst"; exit; fi
  if [ -d "$dst" ] && [ -z "$(ls -A "$dst")" ]; then rmdir "$dst" && mv "$src" "$dst"; exit; fi
  cd "$src" || exit 1
  list=$(find . -mindepth 1 -type d)
  printf "%s\n" "$list" | while IFS= read -r p; do
    [ -n "$p" ] && [ -d "$p" ] || continue
    there "$dst/$p" || mv "$p" "$dst/$p" || exit 1
  done || exit 1
  list=$(find . -mindepth 1 ! -type d)
  printf "%s\n" "$list" | while IFS= read -r p; do
    [ -n "$p" ] || continue
    if ! there "$dst/$p"; then mv "$p" "$dst/$p" || exit 1
    elif mem "${p#./}"; then
      [ -n "$(tail -c1 "$dst/$p")" ] && echo >>"$dst/$p"
      grep -vxF -f "$dst/$p" "$p" >>"$dst/$p"
      rm -f "$p"
    elif same "$p" "$dst/$p"; then rm -f "$p"
    else echo "conflito inesperado: $p" >&2; exit 1
    fi
  done || exit 1
  find . -depth -mindepth 1 -type d -empty -delete
  cd / && rmdir "$src" ;;
esac
'

# _ai_box_enc CAMINHO  —  nome da pasta de histórico do Claude Code para o caminho
_ai_box_enc() { printf '%s' "$1" | sed 's/[^A-Za-z0-9]/-/g'; }

# _ai_box_home_sh SCRIPT ARGS...  —  roda um sh no volume ai-box-home (fora do jail)
_ai_box_home_sh() {
  local s=$1; shift
  docker run --rm --user 1000:1000 -v ai-box-home:/home/dev ai-box sh -c "$s" _ "$@"
}

# _ai_box_ask PERGUNTA  —  [Y/n]; sem terminal, responde não
_ai_box_ask() {
  local ans
  if [ ! -t 0 ]; then echo "ai-box: sem terminal para confirmar; nada foi feito." >&2; return 1; fi
  read -r -p "$1 [Y/n] " ans
  case "$ans" in ""|y|Y|s|S|yes|sim) return 0 ;; *) return 1 ;; esac
}

_ai_box_rename() {
  local dest="" dry=0 a
  for a in "$@"; do
    case "$a" in
      --dry-run) dry=1 ;;
      -*) echo "ai-box --rename: opção desconhecida: $a" >&2; return 2 ;;
      *) [ -z "$dest" ] || { echo "ai-box --rename: só um destino." >&2; return 2; }; dest=$a ;;
    esac
  done
  if [ -z "$dest" ]; then
    echo "uso: ai-box --rename NOVO_NOME|CAMINHO|PASTA/ [--dry-run]   (veja o comentário de _ai_box_rename)" >&2; return 2
  fi

  # --- caminhos ----------------------------------------------------------------
  local old=$PWD new base
  if [ ! -e .ai-memory.toml ] && [ ! -e .ai-box.toml ] && [ ! -e .git ]; then
    echo "ai-box --rename: rode na raiz do projeto (não achei .ai-memory.toml, .ai-box.toml nem .git em $old)." >&2; return 1
  fi
  case "$dest" in /*) base=$dest ;; */*) base="$old/$dest" ;; *) base="$(dirname "$old")/$dest" ;; esac
  case "$dest" in */) base="${base%/}/$(basename "$old")" ;; esac
  new=$(realpath -m -s -- "$base") || return 1
  case "$new" in
    "$old")   echo "ai-box --rename: o destino é a própria pasta." >&2; return 1 ;;
    "$old"/*) echo "ai-box --rename: o destino fica dentro da própria pasta." >&2; return 1 ;;
  esac
  case "$old" in "$new"/*) echo "ai-box --rename: o destino ($new) contém o projeto; escolha outra pasta." >&2; return 1 ;; esac

  # --- docker / ai-box aberto ----------------------------------------------------
  command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1 \
    || { echo "ai-box --rename: o Docker não responde (o histórico fica no volume ai-box-home)." >&2; return 1; }
  local p open=""
  while IFS= read -r p; do
    case "$p" in "$old"|"$old"/*) open+="  $p"$'\n' ;; esac
  done < <(docker ps --filter label=ai-box.project --format '{{.Label "ai-box.project"}}')
  if [ -n "$open" ]; then
    printf 'ai-box --rename: feche antes o ai-box aberto em:\n%s(veja: ai-box --ps)\n' "$open" >&2; return 1
  fi
  local hasvol=1
  docker volume inspect ai-box-home >/dev/null 2>&1 || hasvol=0

  # --- destino no host ---------------------------------------------------------------
  local kind conf warn="" anc
  if [ ! -e "$new" ] && [ ! -L "$new" ]; then kind=novo
  elif [ ! -d "$new" ]; then echo "ai-box --rename: $new existe e não é uma pasta." >&2; return 1
  elif [ -z "$(ls -A "$new")" ]; then kind=vazio
  else
    kind=juntar
    conf=$(sh -c "$_AI_BOX_MERGE_SH" _ check 0 "$old" "$new") || return 1
    if [ -n "$conf" ]; then
      printf 'ai-box --rename: %s não está vazio e estes itens existem dos dois lados (nada foi feito):\n' "$new" >&2
      printf '%s\n' "$conf" | head -20 | sed 's/^/  /' >&2
      [ "$(printf '%s\n' "$conf" | wc -l)" -gt 20 ] && echo "  ..." >&2
      return 1
    fi
  fi
  anc=$(dirname "$new"); while [ ! -d "$anc" ]; do anc=$(dirname "$anc"); done
  local mkparents=""; [ "$anc" = "$(dirname "$new")" ] || mkparents=$(dirname "$new")
  local top; top=$(git -C "$anc" rev-parse --show-toplevel 2>/dev/null) || top=""
  if [ -n "$top" ] && [ -e "$old/.git" ]; then
    warn+="  - o destino fica dentro do repositório git $top: o projeto vira um repositório"$'\n'
    warn+="    ANINHADO (o git de lá registra só um ponteiro, sem os arquivos). Para unir os"$'\n'
    warn+="    históricos use git subtree ou git filter-repo depois."$'\n'
  fi
  if [ ! -e "$old/.ai-memory.toml" ]; then
    warn+="  - sem .ai-memory.toml: o ai-memory identifica o projeto pelo remote do git ou"$'\n'
    warn+="    pelo NOME DA PASTA, e pode tratá-lo como projeto novo. Rode 'ai-box init' antes."$'\n'
  fi
  git config --global --get-all safe.directory 2>/dev/null | grep -qxF -- "$old" \
    && warn+="  - o safe.directory global do git cita $old: atualize para $new."$'\n'

  # --- histórico do Claude no volume -------------------------------------------------
  #   Pastas com histórico: a raiz e as subpastas (até 4 níveis; sem .git e node_modules).
  local -a hsrc=() hdst=() rels=()
  local have="" rel d
  if [ "$hasvol" = 1 ]; then
    have=$(_ai_box_home_sh 'ls -1 /home/dev/.claude/projects 2>/dev/null' ) || have=""
    while IFS= read -r d; do
      rel=${d#"$old"}
      if printf '%s\n' "$have" | grep -qxF -- "$(_ai_box_enc "$d")"; then
        hsrc+=("$(_ai_box_enc "$d")"); hdst+=("$(_ai_box_enc "$new$rel")"); rels+=("$rel")
      fi
    done < <(printf '%s\n' "$old"; find "$old" -mindepth 1 -maxdepth 4 \( -name .git -o -name node_modules \) -prune -o -type d -print 2>/dev/null)
  fi
  local i vjoin=0 vconf=""
  if [ ${#hsrc[@]} -gt 0 ]; then
    local -a cargs=()
    for i in "${!hsrc[@]}"; do cargs+=("/home/dev/.claude/projects/${hsrc[$i]}" "/home/dev/.claude/projects/${hdst[$i]}"); done
    vconf=$(_ai_box_home_sh '
      m=$1; shift
      while [ $# -ge 2 ]; do
        c=$(sh -c "$m" _ check 1 "$1" "$2") || exit 1
        [ -n "$c" ] && printf "%s\n" "$c" | sed "s|^|${2##*/}/|"
        [ -d "$2" ] && [ -n "$(ls -A "$2")" ] && echo "#juntar"
        shift 2
      done' "$_AI_BOX_MERGE_SH" "${cargs[@]}") \
      || { echo "ai-box --rename: não consegui ler o volume ai-box-home." >&2; return 1; }
    if printf '%s\n' "$vconf" | grep -qxF '#juntar'; then vjoin=1; fi
    vconf=$(printf '%s\n' "$vconf" | grep -vxF '#juntar' || true)
    if [ -n "$vconf" ]; then
      echo "ai-box --rename: o histórico do Claude no destino já tem arquivos com o mesmo nome e conteúdo diferente (nada foi feito):" >&2
      printf '%s\n' "$vconf" | head -20 | sed 's/^/  /' >&2
      return 1
    fi
  fi

  # --- plano -------------------------------------------------------------------------
  echo "ai-box --rename"
  echo "  de:   $old"
  case "$kind" in
    novo)   echo "  para: $new" ;;
    vazio)  echo "  para: $new  (pasta vazia, será ocupada)" ;;
    juntar) echo "  para: $new  (JUNTAR com o que já está lá)" ;;
  esac
  [ -n "$mkparents" ] && echo "  cria: $mkparents"
  if [ "$hasvol" = 0 ]; then
    echo "  histórico do Claude: volume ai-box-home não existe (nada a mover)"
  elif [ ${#hsrc[@]} -eq 0 ]; then
    echo "  histórico do Claude: nenhum para esta pasta"
  else
    echo "  histórico do Claude (volume ai-box-home):"
    for i in "${!hsrc[@]}"; do echo "    ${hsrc[$i]} -> ${hdst[$i]}"; done
    [ "$vjoin" = 1 ] && echo "    (o destino já tem histórico: as sessões e o memory/ serão juntados)"
  fi
  [ -n "$warn" ] && printf 'AVISOS:\n%s' "$warn"

  if [ "$dry" = 1 ]; then echo "(--dry-run: nada foi feito)"; return 0; fi
  if [ "$kind" = juntar ]; then
    echo "AVISO: $new NÃO está vazio ($(ls -A "$new" | wc -l) itens, ex.: $(ls -A "$new" | head -3 | paste -sd, - | sed 's/,/, /g'))."
    _ai_box_ask "Juntar o projeto com o conteúdo de lá?" || { echo "ai-box: cancelado."; return 1; }
  elif [ -n "$mkparents" ] || [ -n "$warn" ]; then
    _ai_box_ask "Continuar?" || { echo "ai-box: cancelado."; return 1; }
  fi

  # --- 1. pasta no host --------------------------------------------------------------
  [ -z "$mkparents" ] || mkdir -p -- "$mkparents" || return 1
  cd / || return 1
  if ! sh -c "$_AI_BOX_MERGE_SH" _ apply 0 "$old" "$new"; then
    cd "$old" 2>/dev/null || cd "$new" 2>/dev/null
    echo "ai-box --rename: falhou ao mover a pasta. Confira $old e $new." >&2; return 1
  fi

  # --- 2. histórico no volume (se falhar e não foi junção, desfaz o passo 1) --------
  if [ ${#hsrc[@]} -gt 0 ]; then
    if ! _ai_box_home_sh '
        m=$1; shift
        while [ $# -ge 2 ]; do sh -c "$m" _ apply 1 "$1" "$2" || exit 1; shift 2; done' \
        "$_AI_BOX_MERGE_SH" "${cargs[@]}"; then
      if [ "$kind" != juntar ] && mv -- "$new" "$old"; then
        [ "$kind" = vazio ] && mkdir -p -- "$new"
        cd "$old" || true
        echo "ai-box --rename: falhou ao mover o histórico; a pasta voltou para $old. Confira o volume com: ai-box --rename ... --dry-run" >&2
      else
        cd "$new" || true
        echo "ai-box --rename: a pasta foi movida para $new, mas o histórico NÃO. Pastas no volume: ${hsrc[*]}" >&2
      fi
      return 1
    fi
  fi

  # --- 3. confirmação das listas do .ai-box.toml (hash do caminho) --------------------
  local so sn
  for rel in "" "${rels[@]}"; do
    so=$(PWD="$old$rel" _ai_box_lists_stamp); sn=$(PWD="$new$rel" _ai_box_lists_stamp)
    [ -f "$so" ] && [ ! -e "$sn" ] && mv -- "$so" "$sn"
  done

  # --- 4. git worktrees -----------------------------------------------------------------
  if [ -e "$new/.git" ] && [ "$(git -C "$new" worktree list 2>/dev/null | wc -l)" -gt 1 ]; then
    git -C "$new" worktree repair && echo "  git worktree repair: ok"
  fi

  cd "$new" || return 1
  echo "ai-box: pronto. Você está em $new"
  echo "  na próxima abertura o ai-jail pede a configuração de novo (a aprovação é por caminho)."
}


# -----------------------------------------------------------------------------
# ai-box  —  a função principal
# -----------------------------------------------------------------------------
# Arquivo e data de modificação desta versão carregada (para a auto-recarga).
_AI_BOX_SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
_AI_BOX_SRC_MTIME=$(stat -c "%Y %s %i" "$_AI_BOX_SRC" 2>/dev/null)

ai-box() {

  # ---------------------------------------------------------------------------
  # AUTO-RECARGA: se este arquivo mudou depois que o terminal o carregou (git
  # pull, setup.sh), carrega a versão nova e roda nela. Assim um terminal aberto
  # antes da atualização não usa a função velha (sem precisar de source ~/.bashrc).
  # ---------------------------------------------------------------------------
  if [ -f "$_AI_BOX_SRC" ] && [ "$(stat -c "%Y %s %i" "$_AI_BOX_SRC" 2>/dev/null)" != "$_AI_BOX_SRC_MTIME" ]; then
    echo "ai-box: o ai-box foi atualizado; carregando a versão nova." >&2
    # shellcheck source=/dev/null
    source "$_AI_BOX_SRC" || return 1
    ai-box "$@"; return $?
  fi

  # ---------------------------------------------------------------------------
  # Comandos de manutenção: olham só o PRIMEIRO argumento.
  #   case "${1:-}" in ... esac   compara o primeiro argumento (vazio se não houver).
  #   --config      shift remove "--config" da lista de argumentos; depois do reset
  #                 a função CONTINUA e inicia o Claude (o ai-jail pergunta o acesso).
  #                 "|| return $?" aborta se o reset falhar.
  #   --show-config e --mcp-setup terminam sem iniciar o Claude (return).
  # ---------------------------------------------------------------------------
  case "${1:-}" in
    --config)      shift; _ai_box_policy_reset || return $? ;;
    --show-config) _ai_box_policy_show; return $? ;;
    --mcp-setup)   _ai_box_mcp_setup;   return $? ;;
    --login)       _ai_box_login;       return $? ;;
    --status)      _ai_box_status;      return $? ;;
    --install-local) _ai_box_install_local; return $? ;;
    init)          shift; _ai_box_init "$@"; return $? ;;
    --tools)       _ai_box_tools_catalog;   return $? ;;
    --ps)          _ai_box_ps;              return $? ;;
    --rename)      shift; _ai_box_rename "$@";  return $? ;;
  esac

  # ---------------------------------------------------------------------------
  # FERRAMENTAS: flags do catálogo (--go, --postgres...) em qualquer posição antes
  # de um "--". Saem da lista de argumentos (o resto vai para o Claude) e, se
  # houver alguma, somam-se ao tools do .ai-box.toml. --no-tools zera a lista
  # (sozinho grava []; com outras flags, troca tudo por elas).
  # ---------------------------------------------------------------------------
  # PASTAS DE APOIO: --import PASTA grava no imports do .ai-box.toml;
  # --import-once PASTA vale só nesta sessão (imports_once, lido pelo
  # _ai_box_lists_flags). Aceitam também --import=PASTA. Repetíveis.
  # MÁSCARAS: --mask ARQUIVO grava no mask do .ai-box.toml; --mask-once ARQUIVO
  # vale só nesta sessão (masks_once). Mesmo formato do --import.
  local -a args=() tnew=() inew=() imports_once=() mnew=() masks_once=()
  local tset=0 treset=0 a t endopts=0 want=""
  for a in "$@"; do
    if [ "$endopts" = 1 ]; then args+=("$a"); continue; fi
    case "$want" in
      import) inew+=("$a"); want=""; continue ;;
      once)   imports_once+=("$a"); want=""; continue ;;
      mask)   mnew+=("$a"); want=""; continue ;;
      monce)  masks_once+=("$a"); want=""; continue ;;
    esac
    case "$a" in
      --)         endopts=1; args+=("$a") ;;
      --no-tools) tset=1; treset=1 ;;
      --import)        want=import ;;
      --import=*)      inew+=("${a#--import=}") ;;
      --import-once)   want=once ;;
      --import-once=*) imports_once+=("${a#--import-once=}") ;;
      --mask)          want=mask ;;
      --mask=*)        mnew+=("${a#--mask=}") ;;
      --mask-once)     want=monce ;;
      --mask-once=*)   masks_once+=("${a#--mask-once=}") ;;
      --?*)       if _ai_box_tool_file "${a#--}" >/dev/null; then tnew+=("${a#--}"); tset=1; else args+=("$a"); fi ;;
      *)          args+=("$a") ;;
    esac
  done
  case "$want" in
    import|once) echo "ai-box: --import / --import-once precisa de uma pasta. Ex.: ai-box --import ../docs" >&2; return 1 ;;
    mask|monce)  echo "ai-box: --mask / --mask-once precisa de um arquivo. Ex.: ai-box --mask .env.local" >&2; return 1 ;;
  esac
  set -- ${args[@]+"${args[@]}"}
  if [ ${#inew[@]} -gt 0 ]; then _ai_box_imports_add "${inew[@]}" || return 1; fi
  if [ ${#mnew[@]} -gt 0 ]; then _ai_box_masks_add "${mnew[@]}" || return 1; fi
  if [ "$tset" = 1 ]; then _ai_box_tools_add "$treset" ${tnew[@]+"${tnew[@]}"} || return 1; fi
  local -a tools=()
  mapfile -t tools < <(_ai_box_tools_current) || true
  _ai_box_tools_current >/dev/null || return 1
  if [ ${#tools[@]} -eq 0 ] && ! grep -qs '^[[:space:]]*tools[[:space:]]*=' .ai-box.toml; then
    echo "ai-box: sem ferramentas declaradas: só a base (git, make, python3). Ex.: ai-box --go --postgres  (lista: ai-box --tools)" >&2
    [ -f "${XDG_CONFIG_HOME:-$HOME/.config}/ai-box/tools-migrated" ] \
      || echo "ai-box: AVISO: a migração das ferramentas ainda não rodou. Rode ./setup.sh no ambient-setup." >&2
  fi

  # --local (opcional): usa o Ollama na GPU como backend do Claude. Sem a flag,
  # nada abaixo muda o comportamento normal. Só vale como PRIMEIRO argumento.
  local use_local=0
  if [ "${1:-}" = "--local" ]; then use_local=1; shift; fi
  # A imagem precisa ter o Ollama (instalado por --local-yes ou --install-local).
  # Com AI_BOX_OLLAMA_URL (Ollama externo) a imagem não precisa dele.
  if [ "$use_local" = 1 ] && [ -z "${AI_BOX_OLLAMA_URL:-}" ]; then
    if ! docker run --rm --user 1000:1000 ai-box sh -c 'command -v ollama' >/dev/null 2>&1; then
      echo "ai-box --local: esta imagem não tem o Ollama. Rode: ai-box --install-local" >&2
      return 1
    fi
  fi

  local TOKEN; TOKEN=$(_ai_box_token)
  _ai_box_server_up

  # ---------------------------------------------------------------------------
  # LISTA run_flags: flags do container do PROJETO (descartável).
  # ---------------------------------------------------------------------------
  local -a run_flags=(
    # --rm  remove o container ao sair. Persistem os volumes e a sua pasta.
    --rm

    # -it   terminal interativo (stdin + TTY) para conversar com o Claude.
    -it

    # --user 1000:1000
    #       Usuário "dev" (uid 1000), não root: obrigatório para o --yolo do
    #       Claude Code e mantém o dono certo dos arquivos do projeto.
    --user 1000:1000

    # --network container:ai-memory-server
    #       Entra na rede do servidor: o "127.0.0.1:49374" do container chega no
    #       servidor. Dentro do jail o loopback é outro; quem resolve é o
    #       --forward-port mais abaixo.
    --network container:ai-memory-server

    # --memory "${AI_BOX_MEM:-3g}"
    #       Teto de RAM. "${VAR:-3g}" usa AI_BOX_MEM se existir, senão 3g.
    #       Exemplo: AI_BOX_MEM=1500m ai-box.  Com 16 GB de RAM: 6g.
    --memory "${AI_BOX_MEM:-3g}"

    # --cpus "${AI_BOX_CPUS:-4}"
    #       Teto de núcleos (de 6 no i5-9400F). Padrão 4; use 3 para dois projetos.
    --cpus "${AI_BOX_CPUS:-4}"

    # --cap-drop ALL
    #       Remove todos os poderes especiais de root do container.
    --cap-drop ALL

    # --security-opt no-new-privileges
    #       Impede ganhar mais privilégios (ex.: via setuid).
    --security-opt no-new-privileges

    # --security-opt seccomp=unconfined
    #       Remove o filtro de chamadas de sistema do Docker. NECESSÁRIO para o
    #       bubblewrap criar namespaces dentro do container (seu teste BWRAP_OK).
    --security-opt seccomp=unconfined

    # --security-opt apparmor=unconfined
    #       Desliga o perfil AppArmor padrão (pode nem existir no Docker Desktop).
    --security-opt apparmor=unconfined

    # --security-opt systempaths=unconfined
    #       Tira as máscaras do /proc e /sys para o bwrap montar um /proc próprio.
    --security-opt systempaths=unconfined

    # -e AI_MEMORY_AUTH_TOKEN="$TOKEN"
    #       Entrega o token ao processo ai-jail (que o repassa ao jail pelo --env
    #       abaixo). Sem esta linha o --env não teria o que copiar.
    -e AI_MEMORY_AUTH_TOKEN="$TOKEN"

    # -v "$PWD":"$PWD"
    #       Monta a pasta atual NO MESMO CAMINHO dentro do container (ex.:
    #       /home/alex-nabo/projects/loja). Cada projeto tem caminho único:
    #       aprovações do ai-jail, histórico do Claude e escopo do ai-memory não
    #       se misturam. As aspas protegem espaços. É a ÚNICA parte do seu disco
    #       visível ao agente.
    -v "$PWD":"$PWD"

    # -w "$PWD"   começa dentro do projeto.
    -w "$PWD"

    # -v ai-box-home:/home/dev
    #       Volume do HOME do dev: login do Claude, aprovações do ai-jail
    #       (/home/dev/.config/ai-jail) e estado do ai-memory persistem entre
    #       execuções e projetos. Zerar tudo: docker volume rm ai-box-home.
    -v ai-box-home:/home/dev
  )

  # ---------------------------------------------------------------------------
  # LISTA jail_flags: opções do PRÓPRIO ai-jail (vêm antes de "ai-memory run").
  # ---------------------------------------------------------------------------
  local -a jail_flags=(
    # --forward-port 49374
    #       Expõe a porta do servidor de memória no loopback isolado do jail
    #       (efeito confirmado no seu log: forward_ports = [49374] e eventos
    #       salvos no servidor). O "host" aqui é o container, que compartilha a
    #       rede do servidor. Sem rede aberta.
    --forward-port 49374

    # --env AI_MEMORY_AUTH_TOKEN
    #       Repassa ao jail o token PELO NOME (o --help recomenda esta forma:
    #       "--env NOME=VALOR" deixaria o segredo visível na linha de comando).
    #       O agente dentro do jail passa a ter o token do servidor de memória.
    --env AI_MEMORY_AUTH_TOKEN

    # --allow-host platform.claude.com
    #       O Claude renova sozinho o token de login (ele vence depois de
    #       algumas horas) falando com este host. Sem liberá-lo, o proxy do jail
    #       bloqueia (erro ERR_PROXY_TUNNEL do seu log) e o login "expira" de
    #       tempos em tempos. Só este host é acrescentado à lista padrão do
    #       ai-jail (api.anthropic.com, registries, github...). O ai-jail pode
    #       pedir uma nova aprovação na primeira vez que ver esta flag.
    --allow-host platform.claude.com
  )

  # ---------------------------------------------------------------------------
  # LISTA extra_jail: flags opcionais do ai-jail vindas da variável
  #   AI_BOX_JAIL_FLAGS. Sem aspas de propósito em ${...}: o shell separa
  #   a variável em palavras (cada flag vira um argumento).
  #   Exemplo: AI_BOX_JAIL_FLAGS="--allow-host exemplo.com --allow-host b.com"
  # ---------------------------------------------------------------------------
  #   read -r -a separa por espaços SEM expandir glob: "--mask .env.*" chega
  #   literal ao ai-jail (com ( ${VAR} ) o shell trocaria .env.* pelos arquivos
  #   da pasta, ex.: .env.local .env.example).
  local -a extra_jail=()
  read -r -a extra_jail <<<"${AI_BOX_JAIL_FLAGS:-}"

  # Listas do .ai-box.toml (allow_sites, mask, imports), confirmadas fora do
  # jail. imports: lists_run traz os -v ...:ro do Docker; lists_jail, o --map.
  local -a lists_jail=() lists_run=()
  _ai_box_lists_flags || return $?
  run_flags+=( ${lists_run[@]+"${lists_run[@]}"} )

  # ---------------------------------------------------------------------------
  # MODO --local: Ollama na GPU como backend (só entra se use_local=1).
  #   AI_BOX_LOCAL_MODEL ....... modelo (padrão qwen3:8b); baixado sozinho se faltar
  #   AI_BOX_LOCAL_KEEP_ALIVE .. tempo com o modelo na VRAM (padrão 2m, p/ liberar a GPU)
  #   AI_BOX_LOCAL_CTX ......... contexto (padrão 32768; o Claude Code precisa de contexto grande)
  #   AI_BOX_OLLAMA_URL ........ PONTO DE EXTENSÃO: se definida, NÃO sobe Ollama interno e
  #                                  usa esta URL (libere o host em AI_BOX_JAIL_FLAGS).
  # Como funciona: o ollama serve roda no container, FORA do ai-jail (a GPU não vai
  # para o jail: no_gpu continua valendo). O jail alcança 127.0.0.1:11434 pelo mesmo
  # --forward-port já usado no ai-memory; o ai-jail e o ai-memory continuam ativos.
  # ---------------------------------------------------------------------------
  # ISOLAMENTO: o --local não toca em nada do modo normal.
  #   --project "<projeto>-local" ... projeto próprio no ai-memory (mesmo servidor). A
  #       "workstream atual" fica no servidor, por projeto: num projeto separado, o que o
  #       ai-box normal retoma nunca muda.
  #   --claude-dir ~/.claude-local .. config própria do Claude (sessões, settings,
  #       .claude.json). O modelo local nunca entra no ~/.claude do modo normal.
  #   --harness claude .............. com flags antes de "claude", o ai-jail não reconhece
  #       o harness sozinho; sem isto ele não monta a config do Claude.
  local model="" ollama_url="" local_boot="" local_proj=""
  local -a pre=()
  if [ "$use_local" = 1 ]; then
    model="${AI_BOX_LOCAL_MODEL:-qwen3:8b}"
    local_proj=$(sed -n 's/^project *= *"\(.*\)"/\1/p' .ai-memory.toml 2>/dev/null | head -1)
    local_proj="${local_proj:-$(basename "$PWD")}-local"
    ollama_url="${AI_BOX_OLLAMA_URL:-}"
    # --memory repetido: vale o último; o Ollama carrega o modelo dentro deste container.
    run_flags+=( --memory "${AI_BOX_MEM:-6g}" -e ANTHROPIC_AUTH_TOKEN=ollama -e ANTHROPIC_API_KEY= )
    jail_flags+=( --harness claude --claude-dir /home/dev/.claude-local --env ANTHROPIC_BASE_URL --env ANTHROPIC_AUTH_TOKEN --env ANTHROPIC_API_KEY )
    if [ -n "$ollama_url" ]; then
      run_flags+=( -e ANTHROPIC_BASE_URL="$ollama_url" )
      pre=( sh -c 'mkdir -p /home/dev/.claude-local && exec "$@"' ai-box-local )
    else
      run_flags+=(
        --gpus all
        -v ollama-models:/ollama-models
        -e OLLAMA_MODELS=/ollama-models
        -e OLLAMA_KEEP_ALIVE="${AI_BOX_LOCAL_KEEP_ALIVE:-2m}"
        -e OLLAMA_CONTEXT_LENGTH="${AI_BOX_LOCAL_CTX:-32768}"
        -e ANTHROPIC_BASE_URL=http://127.0.0.1:11434
      )
      jail_flags+=( --forward-port 11434 )
      # Roda no container (fora do jail): sobe o servidor, espera responder (até 60 s),
      # baixa o modelo se faltar e então troca de processo para o ai-jail (exec).
      local_boot=$(cat <<'EOS'
model=$1; shift
ollama serve >/tmp/ollama.log 2>&1 &
i=0
until curl -fs http://127.0.0.1:11434/api/version >/dev/null 2>&1; do
  i=$((i+1))
  if [ "$i" -gt 60 ]; then
    echo "ai-box --local: o Ollama não respondeu em 60 s. Fim do log:" >&2
    tail -20 /tmp/ollama.log >&2
    exit 1
  fi
  sleep 1
done
ollama show "$model" >/dev/null 2>&1 || ollama pull "$model" || exit 1
mkdir -p /home/dev/.claude-local
exec "$@"
EOS
)
      pre=( sh -c "$local_boot" ai-box-local "$model" )
    fi
  fi

  # ---------------------------------------------------------------------------
  # LINHA FINAL:
  #   docker run RUN_FLAGS ai-box ai-jail JAIL_FLAGS EXTRA ai-memory run --yolo claude "$@"
  #
  #   ai-jail ... ai-memory run --yolo claude
  #       De fora para dentro: o ai-jail abre o sandbox e roda dentro dele o
  #       "ai-memory run" (workstream, hooks, memória), que inicia o "claude" em
  #       modo --yolo (sem pedir confirmação).
  #   "$@"
  #       Argumentos extras depois de ai-box vão para o fim.
  #       Exemplo: ai-box --model opus.
  #
  #   Ao sair do Claude, o ai-memory mostra "r) run claude again / q) quit
  #   (default)": Enter ou q encerra; r reinicia o Claude no mesmo jail.
  # ---------------------------------------------------------------------------
  # ---------------------------------------------------------------------------
  # HOMOLOGAÇÃO (opcional): AI_BOX_HOMOLOG_URL=http://HOST/caminho/ ai-box
  #   Sobe o 08-homolog-proxy.py no container, FORA do jail, em 127.0.0.1:PORTA.
  #   Ele só repassa o caminho da URL (ex.: /desenv/...) e recusa o resto (403).
  #   O jail recebe só --forward-port PORTA: não ganha acesso à rede local.
  #   O agente usa $HOMOLOG_URL (ex.: http://127.0.0.1:8088/desenv/).
  #   AI_BOX_HOMOLOG_PORT ... porta local (padrão 8088). Log das requisições:
  #     docker exec CONTAINER cat /tmp/homolog-proxy.log
  #   Vale nos dois modos (normal e --local). Sem a variável, nada muda.
  # ---------------------------------------------------------------------------
  # Ligada por padrão: sem AI_BOX_HOMOLOG_URL, usa a linha HOMOLOG_URL= do .env
  # do projeto (ou de AI_BOX_HOMOLOG_ENV). Sem essa linha, nada muda.
  local henv="${AI_BOX_HOMOLOG_ENV:-$PWD/.env}"
  local AI_BOX_HOMOLOG_URL="${AI_BOX_HOMOLOG_URL:-}"   # cópia local: não vaza para o shell
  if [ -z "${AI_BOX_HOMOLOG_URL:-}" ] && [ -f "$henv" ]; then
    AI_BOX_HOMOLOG_URL=$(sed -n 's/^HOMOLOG_URL=//p' "$henv" | head -1 | tr -d '\r"'"'"'')
  fi
  if [ -n "${AI_BOX_HOMOLOG_URL:-}" ]; then
    local hdir hport="${AI_BOX_HOMOLOG_PORT:-8088}" hpath
    hdir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    if [ ! -f "$hdir/08-homolog-proxy.py" ] || [ ! -f "$hdir/08-homolog-run.sh" ]; then
      echo "ai-box: não achei 08-homolog-proxy.py/08-homolog-run.sh ao lado do 03 ($hdir)." >&2; return 1
    fi
    case "$AI_BOX_HOMOLOG_URL" in
      http://*/?*|https://*/?*) ;;
      *) echo "ai-box: AI_BOX_HOMOLOG_URL precisa ser http(s)://HOST/caminho/ (não a raiz)." >&2; return 1 ;;
    esac
    case "$hport" in ''|*[!0-9]*) echo "ai-box: AI_BOX_HOMOLOG_PORT inválida." >&2; return 1 ;; esac
    hpath="/${AI_BOX_HOMOLOG_URL#*://*/}"; hpath="${hpath%%\?*}"; hpath="/${hpath#/}"; hpath="${hpath%/}/"
    # Login automático: lê SÓ HOMOLOG_USER e HOMOLOG_PASS do .env do projeto (ou de
    # AI_BOX_HOMOLOG_ENV). Elas vão só para o proxy (por stdin) e são apagadas do
    # ambiente antes do ai-jail: o agente não as recebe. Mascare o .env no .ai-jail
    # e mantenha-o no .gitignore. HOMOLOG_FORCE=1 derruba outra sessão do usuário.
    local -x HOMOLOG_USER="" HOMOLOG_PASS="" HOMOLOG_FORCE="${HOMOLOG_FORCE:-}"
    if [ -f "$henv" ]; then
      HOMOLOG_USER=$(sed -n 's/^HOMOLOG_USER=//p' "$henv" | head -1 | tr -d '\r')
      HOMOLOG_PASS=$(sed -n 's/^HOMOLOG_PASS=//p' "$henv" | head -1 | tr -d '\r')
    fi
    if [ -n "$HOMOLOG_USER" ] && [ -n "$HOMOLOG_PASS" ]; then
      run_flags+=( -e HOMOLOG_USER -e HOMOLOG_PASS -e HOMOLOG_FORCE )
      echo "ai-box: homologação com login automático (credencial lida de $henv)." >&2
    else
      echo "ai-box: homologação SEM login automático (HOMOLOG_USER/HOMOLOG_PASS não encontrados em $henv)." >&2
    fi
    run_flags+=(
      -v "$hdir/08-homolog-proxy.py":/opt/ai-box/homolog-proxy.py:ro
      -v "$hdir/08-homolog-run.sh":/opt/ai-box/homolog-run.sh:ro
      -e HOMOLOG_URL="http://127.0.0.1:${hport}${hpath}"
    )
    jail_flags+=( --forward-port "$hport" --env HOMOLOG_URL )
    # Prefixo encadeável: o 08-homolog-run.sh sobe o proxy, tira a credencial do
    # próprio ambiente (exec) e roda o resto (Ollama/ai-jail) por cima. Ao sair do
    # Claude, o proxy recebe TERM e faz o logout no sistema (para a próxima
    # abertura não tomar 409); só então o container termina.
    pre=( sh /opt/ai-box/homolog-run.sh "$AI_BOX_HOMOLOG_URL" "$hport" ${pre[@]+"${pre[@]}"} )
  fi

  # Imagem: a base ou a das ferramentas do projeto (construída na 1ª vez).
  local img; img=$(_ai_box_image ${tools[@]+"${tools[@]}"}) || return 1

  # Nome fixo por projeto (ver _ai_box_claim): evita dois containers no mesmo
  # projeto, que travariam esperando a memória um do outro.
  local cname rc=0
  if [ "$use_local" = 1 ]; then cname=$(_ai_box_cname local); else cname=$(_ai_box_cname); fi
  _ai_box_claim "$cname" || rc=$?
  [ "$rc" = 2 ] && return 0
  [ "$rc" = 0 ] || return 1
  run_flags+=( --name "$cname" --label "ai-box.project=$PWD" )

  if [ "$use_local" = 1 ]; then
    docker run "${run_flags[@]}" "$img" ${pre[@]+"${pre[@]}"} ai-jail "${jail_flags[@]}" ${lists_jail[@]+"${lists_jail[@]}"} "${extra_jail[@]}" ai-memory run --yolo --project "$local_proj" claude --model "$model" "$@"
  else
    docker run "${run_flags[@]}" "$img" ${pre[@]+"${pre[@]}"} ai-jail "${jail_flags[@]}" ${lists_jail[@]+"${lists_jail[@]}"} "${extra_jail[@]}" ai-memory run --yolo claude "$@"
  fi
}


# =============================================================================
# _ai_box_init  (ai-box init)  —  cria o marcador .ai-memory.toml do projeto atual
# =============================================================================
#   Uso:
#       cd ~/projects/websocketTest
#       ai-box init              # workspace = "projects", project = "websocketTest"
#       ai-box init cliente-a    # workspace = "cliente-a", project = "websocketTest"
#
#   Roda no WSL (fora do container); só escreve um arquivo de texto na pasta
#   atual. Não sobrescreve um marcador que já exista. Evite aspas dentro de
#   nomes de pasta (o nome vai literalmente para dentro do arquivo TOML).
_ai_box_init() {
  # Flags de ferramenta (ai-box init --go --postgres) saem da lista; o primeiro
  # argumento que sobrar é o workspace. Sem argumento: o nome da pasta-mãe
  # (dirname "$PWD" = pasta-mãe; basename = só o último nome).
  local -a pos=() tnew=()
  local a tset=0 treset=0
  for a in "$@"; do
    case "$a" in
      --no-tools) tset=1; treset=1 ;;
      --?*) _ai_box_tool_file "${a#--}" >/dev/null || { echo "ai-box init: flag desconhecida: $a (veja: ai-box --tools)" >&2; return 1; }
            tnew+=("${a#--}"); tset=1 ;;
      *) pos+=("$a") ;;
    esac
  done
  # valida antes de criar qualquer arquivo (ferramenta desconhecida, conflito)
  if [ "$tset" = 1 ]; then _ai_box_tools_expand ${tnew[@]+"${tnew[@]}"} >/dev/null || return 1; fi
  local ws="${pos[0]:-$(basename "$(dirname "$PWD")")}"
  local proj; proj=$(basename "$PWD")

  # Se já existe, não mexe: mostra o conteúdo atual.
  if [ -e .ai-memory.toml ]; then
    echo ".ai-memory.toml já existe; nada foi alterado:"
    cat .ai-memory.toml
  else
    # printf escreve as duas linhas do TOML; o \n separa as linhas.
    printf 'workspace = "%s"\nproject = "%s"\n' "$ws" "$proj" > .ai-memory.toml
    echo "criado .ai-memory.toml  (workspace=$ws, project=$proj)"
  fi
  if [ "$tset" = 1 ]; then _ai_box_tools_add "$treset" ${tnew[@]+"${tnew[@]}"} || return 1; fi
}
