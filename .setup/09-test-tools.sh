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
#   ./09-test-tools.sh --keep node   mantém as imagens e o cache de build
#
#   LIMPEZA (padrão): só o que o teste construiu, para não deixar GBs no disco.
#   - Imagem construída pelo teste: apagada logo depois do check. A que JÁ
#     existia antes (e serve a algum projeto) fica.
#   - Cache de build: o teste anota os registros antes de começar (docker
#     buildx du --verbose) e no fim apaga só os que surgiram durante ele
#     (docker builder prune --filter id=...). O resto do cache fica. Se você
#     construir outra imagem enquanto o teste roda, o cache dela vai junto.
#   Para apagar todas as imagens de ferramentas:
#   docker images 'ai-box-tools' -q | xargs -r docker rmi
# =============================================================================
set -uo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=03-ai-box-function.sh
source "$DIR/03-ai-box-function.sh"

keep=0
if [ "${1:-}" = "--keep" ]; then keep=1; shift; fi
names=("$@")
if [ ${#names[@]} -eq 0 ]; then
  for f in "$DIR"/tools/[0-9]*-*.sh; do n=$(basename "$f" .sh); names+=("${n#*-}"); done
fi

# ids do cache de build (um por linha); vazio se o buildx não estiver disponível
cache_ids() { docker buildx du --verbose 2>/dev/null | awk '$1 == "ID:" { print $2 }' | sort -u; }
[ "$keep" = 1 ] || cache_before=$(cache_ids)

ok=(); bad=()
for t in "${names[@]}"; do
  printf '\n\033[1;36m==> %s\033[0m\n' "$t"
  mapfile -t exp < <(_ai_box_tools_expand "$t") || { bad+=("$t (nome)"); continue; }
  # imagem que já existia antes do teste: é de algum projeto, não apaga
  # (mesmo nome que o _ai_box_image dá: nomes juntos por "-", ou hash se longo)
  tag=$(IFS=-; echo "${exp[*]}")
  [ ${#tag} -le 100 ] || tag=$(printf '%s' "${exp[*]}" | sha256sum | cut -c1-16)
  before=$(docker image inspect -f '{{.Id}}' "ai-box-tools:$tag" 2>/dev/null || true)
  img=$(_ai_box_image "${exp[@]}") || { bad+=("$t (build)"); continue; }
  chk=$(_ai_box_tool_meta "$(_ai_box_tool_file "$t")" check)
  if docker run --rm --user 1000:1000 "$img" bash -c "$chk"; then ok+=("$t"); else bad+=("$t (check)"); fi
  if [ "$keep" = 0 ]; then
    after=$(docker image inspect -f '{{.Id}}' "$img" 2>/dev/null || true)
    if [ -n "$after" ] && [ "$after" != "$before" ]; then
      docker rmi "$img" >/dev/null && echo "apagada: $img (construída pelo teste)"
      # versão antiga que o rebuild deixou sem nome: apaga também (se ninguém usa)
      [ -z "$before" ] || docker rmi "$before" >/dev/null 2>&1 || true
    fi
  fi
done

if [ "$keep" = 0 ]; then
  printf '\n\033[1mLimpando o cache de build criado pelo teste\033[0m\n'
  if ! docker buildx du >/dev/null 2>&1; then
    echo "  docker buildx indisponível: cache de build não foi limpo (veja: docker buildx du)"
  else
    mapfile -t new_ids < <(comm -13 <(printf '%s\n' "$cache_before") <(cache_ids) | sed '/^$/d')
    if [ ${#new_ids[@]} -eq 0 ]; then
      echo "  nada novo no cache."
    else
      # um por vez (vários --filter id= num comando podem virar "e", não "ou");
      # repete: registro que era "pai" de outro só fica livre depois que o filho sai
      for _ in 1 2 3; do
        for id in "${new_ids[@]}"; do docker builder prune -f --filter "id=$id" >/dev/null 2>&1 || true; done
      done
      left=$(comm -12 <(printf '%s\n' "${new_ids[@]}" | sort) <(cache_ids) | sed '/^$/d' | wc -l)
      echo "  apagados $(( ${#new_ids[@]} - left )) de ${#new_ids[@]} registros novos do cache."
      [ "$left" = 0 ] || echo "  $left continuam (em uso por outra imagem); docker buildx du --verbose mostra quais."
    fi
  fi
fi

printf '\n\033[1mResumo\033[0m\n  OK (%d): %s\n' "${#ok[@]}" "${ok[*]:-}"
if [ ${#bad[@]} -gt 0 ]; then printf '  \033[1;31mFALHOU (%d): %s\033[0m\n' "${#bad[@]}" "${bad[*]}"; exit 1; fi
