# _prelude.sh  —  colado antes de CADA script de ferramenta, no build (como root).
#   Não é uma ferramenta (o "_" no nome tira ele do catálogo).
#   O jail limpa o ambiente (só PATH, HOME...): por isso tudo vai para
#   /usr/local/bin (atalhos) e a configuração, quando há, para /etc.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
ARCH=$(dpkg --print-architecture)          # amd64 | arm64 (Debian/Go/Terraform)
case "$ARCH" in
  amd64) XARCH=x64;   UARCH=x86_64 ;;      # XARCH: Node/Dart   UARCH: Deno/Zig
  arm64) XARCH=arm64; UARCH=aarch64 ;;
  *) echo "arquitetura não suportada: $ARCH" >&2; exit 1 ;;
esac
apt_install() { apt-get update -q && apt-get install -y -q --no-install-recommends "$@" && rm -rf /var/lib/apt/lists/*; }
link() { local b; for b in "$@"; do ln -sf "$b" /usr/local/bin/; done; }   # link /caminho/bin/x ...
