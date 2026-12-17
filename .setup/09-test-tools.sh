#!/usr/bin/env bash
# =============================================================================
# 09-test-tools.sh  —  constrói e testa as ferramentas do catálogo (.setup/tools)
# =============================================================================
#   Para cada ferramenta: monta a imagem ai-box-tools:<nome> (com as
#   dependências) e roda o "# check:" dela como o usuário dev. No fim, um resumo
#   OK/FALHOU. Roda no WSL, fora do jail; precisa da imagem base (./setup.sh 1).
#
#   ./09-test-tools.sh               testa TODAS (demora e baixa vários GB)
#   ./09-test-tools.sh go node pg    testa só essas (aceita os outros nomes)
#
#   As imagens ficam no Docker e servem de cache para os projetos. Para apagar
#   todas: docker images 'ai-box-tools' -q | xargs -r docker rmi
# =============================================================================
set -uo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=03-ai-box-function.sh
source "$DIR/03-ai-box-function.sh"

names=("$@")
if [ ${#names[@]} -eq 0 ]; then
  for f in "$DIR"/tools/[0-9]*-*.sh; do n=$(basename "$f" .sh); names+=("${n#*-}"); done
fi

ok=(); bad=()
for t in "${names[@]}"; do
  printf '\n\033[1;36m==> %s\033[0m\n' "$t"
  mapfile -t exp < <(_ai_box_tools_expand "$t") || { bad+=("$t (nome)"); continue; }
  img=$(_ai_box_image "${exp[@]}") || { bad+=("$t (build)"); continue; }
  chk=$(_ai_box_tool_meta "$(_ai_box_tool_file "$t")" check)
  if docker run --rm --user 1000:1000 "$img" bash -c "$chk"; then ok+=("$t"); else bad+=("$t (check)"); fi
done

printf '\n\033[1mResumo\033[0m\n  OK (%d): %s\n' "${#ok[@]}" "${ok[*]:-}"
if [ ${#bad[@]} -gt 0 ]; then printf '  \033[1;31mFALHOU (%d): %s\033[0m\n' "${#bad[@]}" "${bad[*]}"; exit 1; fi
