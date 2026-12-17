#!/bin/sh
# =============================================================================
# 08-homolog-run.sh  —  sobe o proxy da homologação e roda o comando por cima
# =============================================================================
#   Roda DENTRO do container, FORA do ai-jail (montado pelo 03).
#   Uso: 08-homolog-run.sh URL PORTA COMANDO...
#
#   Etapa 1: sobe o 08-homolog-proxy.py (credencial por stdin) e espera ele
#            responder; depois faz exec de si mesmo SEM HOMOLOG_USER/PASS/FORCE.
#            O exec troca a imagem do processo, então /proc/PID/environ (do PID 1
#            do container) deixa de conter a senha. Sem isso, o sh que recebeu
#            "-e HOMOLOG_PASS" ficaria vivo com ela no ambiente inicial.
#   Etapa 2: roda o COMANDO em primeiro plano. Ao terminar (ou em TERM/HUP), manda
#            TERM ao proxy, que faz o logout no sistema; espera ele sair e mostra
#            as linhas "logout:" do log no terminal.
up=$1; port=$2; shift 2
log=/tmp/homolog-proxy.log

if [ "${HOMOLOG_WRAP_STAGE:-1}" = 1 ]; then
  printf '%s\n%s\n' "${HOMOLOG_USER:-}" "${HOMOLOG_PASS:-}" |
    env -u HOMOLOG_USER -u HOMOLOG_PASS python3 -I /opt/ai-box/homolog-proxy.py "$up" "$port" >"$log" 2>&1 &
  pp=$!
  i=0
  until curl -s -o /dev/null --noproxy "*" "http://127.0.0.1:$port/"; do
    i=$((i+1))
    if [ "$i" -gt 20 ]; then
      echo "ai-box: o proxy da homologação não subiu:" >&2; cat "$log" >&2; exit 1
    fi
    sleep 0.5
  done
  exec env -u HOMOLOG_USER -u HOMOLOG_PASS -u HOMOLOG_FORCE \
    HOMOLOG_WRAP_STAGE=2 HOMOLOG_WRAP_PID="$pp" sh "$0" "$up" "$port" "$@"
fi

pp=$HOMOLOG_WRAP_PID
unset HOMOLOG_WRAP_STAGE HOMOLOG_WRAP_PID
finish() {
  kill -TERM "$pp" 2>/dev/null
  # Após o exec o proxy não é "filho conhecido" deste shell (wait não serve):
  # espera pelo /proc, tratando zumbi (estado Z) como terminado.
  n=0
  while [ "$n" -lt 75 ] && [ -r "/proc/$pp/stat" ]; do
    case "$(cut -d' ' -f3 "/proc/$pp/stat" 2>/dev/null)" in Z|'') break ;; esac
    sleep 0.2; n=$((n+1))
  done
  grep -a "logout" "$log" >&2
}
trap 'exit 143' TERM HUP
trap finish EXIT
"$@"
