# desc: Node.js via nvm (LTS padrão; segue o .nvmrc) com npm, pnpm, yarn, TypeScript e tsx
# aliases: javascript js typescript ts nodejs npm pnpm yarn nvm
# hosts: nodejs.org
# check: node --version && npm --version && pnpm --version && tsc --version && nvm --version
#
# COMO FUNCIONA (o jail limpa o ambiente e não lê .bashrc, então "nvm use" não
# teria efeito; os atalhos abaixo fazem o papel dele):
#   - Build: nvm em /opt/nvm, Node LTS instalado e marcado como padrão, com
#     pnpm, yarn, typescript e tsx globais nele.
#   - node, npm, npx, pnpm, yarn, tsc, tsx... em /usr/local/bin apontam para
#     /usr/local/lib/ai-box/node-shim, que procura um .nvmrc da pasta atual para
#     cima e roda a versão pedida; sem .nvmrc, a LTS do build.
#   - "nvm install" no jail grava em ~/.nvm (o HOME persiste entre sessões e
#     projetos; /opt é só leitura). Precisa do nodejs.org, liberado no "hosts:".
#   - Versão do .nvmrc que não está instalada: o comando para e diz para rodar
#     "nvm install". pnpm/yarn/tsc/tsx que faltem nela vêm da versão padrão.
#
# O binário oficial do Node precisa da libatomic.so.1, que a base não traz
# (sem ela: "node: error while loading shared libraries: libatomic.so.1").
apt_install libatomic1

export NVM_DIR=/opt/nvm
TAG=$(curl -fsSL https://api.github.com/repos/nvm-sh/nvm/releases/latest | jq -r .tag_name)
git clone -q --depth 1 --branch "$TAG" https://github.com/nvm-sh/nvm.git "$NVM_DIR"
rm -rf "$NVM_DIR/.git"

# nvm.sh não roda com "set -eu" (variáveis não definidas, retornos != 0 normais)
set +eu
. "$NVM_DIR/nvm.sh"
nvm install --lts --no-progress || exit 1
nvm alias default 'lts/*' >/dev/null || exit 1
npm install -g --no-fund --no-audit pnpm yarn typescript tsx || exit 1
DEF=$(nvm version default)
set -eu
[[ "$DEF" == v* ]] || { echo "nvm: versão padrão não encontrada" >&2; exit 1; }
echo "$DEF" > "$NVM_DIR/ai-box-default"

mkdir -p /usr/local/lib/ai-box
cat > /usr/local/lib/ai-box/node-shim <<'SHIM'
#!/bin/bash
# node-shim  —  roda node/npm/pnpm... na versão do .nvmrc (ou na padrão do build)
SYS=/opt/nvm/versions/node
USR=${NVM_DIR:-$HOME/.nvm}/versions/node
DEF=$(cat /opt/nvm/ai-box-default)
cmd=${0##*/}

# .nvmrc da pasta atual para cima (primeira palavra; ignora comentários)
spec="" d=$PWD
while :; do
  if [ -f "$d/.nvmrc" ]; then
    spec=$(sed 's/#.*//' "$d/.nvmrc" | tr -d '[:space:]'); rcfile="$d/.nvmrc"; break
  fi
  [ "$d" = / ] && break; d=$(dirname "$d")
done

# instaladas: as do build (/opt) e as do "nvm install" (~/.nvm)
installed() { ls -1d "$SYS"/v* "$USR"/v* 2>/dev/null | sed 's#.*/##' | sort -uV; }
# A do build (/opt, só leitura) sempre ganha: o ~/.nvm é gravável e compartilhado
# entre projetos, e não pode "trocar" a versão padrão por baixo dos panos.
dir_of() { if [ -d "$SYS/$1" ]; then echo "$SYS/$1"; else echo "$USR/$1"; fi; }

ver=$DEF
if [ -n "$spec" ]; then
  if [[ "$spec" =~ ^v?[0-9]+(\.[0-9]+){0,2}$ ]]; then
    p=${spec#v}
    ver=$(installed | awk -v p="v$p" '$0 == p || index($0, p ".") == 1' | tail -n1)
  else
    # lts/*, lts/iron, node...: o próprio nvm resolve (mais lento, ~0,2 s),
    # primeiro entre as do "nvm install" (~/.nvm), depois entre as do build.
    ver=""
    for nd in "${NVM_DIR:-$HOME/.nvm}" /opt/nvm; do
      [ -d "$nd/versions/node" ] || continue
      ver=$(export NVM_DIR=$nd; . /opt/nvm/nvm.sh --no-use >/dev/null 2>&1; nvm version "$spec" 2>/dev/null)
      [[ "$ver" == v* ]] && break; ver=""
    done
  fi
  if [ -z "$ver" ]; then
    echo "ai-box: $rcfile pede Node '$spec', que não está instalado." >&2
    echo "        Rode: nvm install   (instaladas: $(installed | tr '\n' ' '))" >&2
    exit 1
  fi
fi

vbin=$(dir_of "$ver")/bin
# pnpm, yarn, tsc... que faltem nesta versão: usa os da versão padrão, mas
# rodando no node da versão pedida (vbin primeiro no PATH, para o "env node")
bin=$vbin
[ -x "$bin/$cmd" ] || bin=$SYS/$DEF/bin
[ -x "$bin/$cmd" ] || { echo "ai-box: '$cmd' não existe no Node $ver." >&2; exit 127; }
export PATH="$vbin:$PATH"
exec "$bin/$cmd" "$@"
SHIM

cat > /usr/local/bin/nvm <<'NVM'
#!/bin/bash
# nvm  —  instala versões em ~/.nvm (o /opt/nvm do build é só leitura no jail)
export NVM_DIR=${NVM_DIR:-$HOME/.nvm}
mkdir -p "$NVM_DIR"
# o script do nvm vem sempre do /opt (só leitura), nunca de uma cópia no HOME
for f in nvm.sh nvm-exec bash_completion; do ln -sfn "/opt/nvm/$f" "$NVM_DIR/$f"; done
case "${1:-}" in
  use)
    echo "ai-box: 'nvm use' não vale aqui: escreva a versão no .nvmrc do projeto" >&2
    echo "        (ex.: echo 20 > .nvmrc); node, npm e cia. seguem o .nvmrc sozinhos." >&2
    exit 1 ;;
esac
set +eu
. /opt/nvm/nvm.sh --no-use
# "nvm install" sem argumento usa o .nvmrc, como no nvm normal
nvm "$@"
NVM
chmod 755 /usr/local/lib/ai-box/node-shim /usr/local/bin/nvm

for b in node npm npx corepack pnpm pnpx yarn yarnpkg tsc tsserver tsx; do
  ln -sf /usr/local/lib/ai-box/node-shim "/usr/local/bin/$b"
done
