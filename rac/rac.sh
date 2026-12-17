#!/usr/bin/env bash
# Simple driver for the 3-node Oracle RAC docker compose stack.
#
#   ./rac.sh up        create secrets (first run), start everything, follow setup log
#   ./rac.sh status    container health + clusterware/database status
#   ./rac.sh logs [n]  follow the setup log on node n (default 1)
#   ./rac.sh shell [n] bash shell on node n (default 1)
#   ./rac.sh sql       sqlplus as sysdba on node 1
#   ./rac.sh stop      stop containers (keeps the cluster)
#   ./rac.sh start     start a stopped cluster (also after a Docker restart)
#   ./rac.sh down      remove containers/networks, detach ASM loop devices
#                      (keeps the ASM volume + secrets)
#   ./rac.sh clean     remove everything, including ASM disks and secrets
set -euo pipefail

cd "$(dirname "$0")"
[ -f .env ] || cp .env.example .env
# shellcheck disable=SC1091
set -a; . ./.env; set +a

IMAGE="container-registry.oracle.com/database/rac:${RAC_IMAGE_TAG:-23.26.1.0}"
SECRETS_DIR="$PWD/secrets"
NODES=(racnodep1 racnodep2 racnodep3)
DC=(docker compose)

die() { echo "ERROR: $*" >&2; exit 1; }
info() { echo "==> $*"; }

node() {
  local n="${1:-1}"
  [[ "$n" =~ ^[1-3]$ ]] || die "node must be 1, 2 or 3"
  echo "racnodep$n"
}

preflight() {
  command -v docker >/dev/null || die "docker not found"
  docker info >/dev/null 2>&1 || die "cannot talk to the docker daemon"
  docker compose version >/dev/null 2>&1 || die "docker compose v2 is required"

  local arch mem_gb
  arch=$(docker info --format '{{.Architecture}}')
  if [[ "$arch" != "x86_64" ]]; then
    echo "NOTE: docker host architecture is $arch; the linux/amd64 RAC image runs under"
    echo "      emulation (Rosetta). Expect setup to take well over an hour."
  fi
  mem_gb=$(( $(docker info --format '{{.MemTotal}}') / 1024 / 1024 / 1024 ))
  if (( mem_gb < 30 )); then
    die "docker has ${mem_gb} GiB RAM; 3 RAC nodes need about 32 GiB (Docker Desktop: Settings > Resources)."
  fi

  if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
    info "Pulling $IMAGE (log in first: docker login container-registry.oracle.com)"
    docker pull --platform linux/amd64 "$IMAGE"
  fi
}

# Generates key.pem + pwdfile.enc the way the image expects (openssl pkeyutl).
# Runs openssl inside the RAC image so host openssl/LibreSSL differences don't matter.
make_secrets() {
  if [[ -f "$SECRETS_DIR/pwdfile.enc" && -f "$SECRETS_DIR/key.pem" ]]; then
    return
  fi
  mkdir -p "$SECRETS_DIR"
  local pw="${RAC_PASSWORD:-}"
  if [[ -z "$pw" ]]; then
    # 16 chars, starts with a letter, includes upper/lower/digit/special.
    pw="Rac$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 11)_9"
  fi
  info "Creating password secrets in $SECRETS_DIR"
  printf '%s' "$pw" | docker run --rm -i --platform linux/amd64 --network none \
    -v "$SECRETS_DIR:/secrets" --entrypoint /bin/bash "$IMAGE" -c '
      set -e
      cd /secrets
      cat > /tmp/pwdfile.txt
      openssl genrsa -out key.pem 4096 2>/dev/null
      openssl rsa -in key.pem -out key.pub -pubout 2>/dev/null
      openssl pkeyutl -in /tmp/pwdfile.txt -out pwdfile.enc -pubin -inkey key.pub -encrypt
      rm -f /tmp/pwdfile.txt key.pub
      chmod 644 key.pem pwdfile.enc'
  umask 077
  printf '%s\n' "$pw" > "$SECRETS_DIR/password.txt"
  info "Password for grid/oracle/SYS/SYSTEM saved to secrets/password.txt"
}

wait_ready() {
  info "Following setup log on racnodep1 (Ctrl-C to stop watching; setup continues)"
  info "Initial setup typically takes 30-60+ minutes."
  local log=/tmp/orod/oracle_db_setup.log
  until docker exec racnodep1 test -f "$log" 2>/dev/null; do sleep 5; done
  docker exec racnodep1 tail -n +1 -F "$log" &
  local tail_pid=$!
  trap 'kill $tail_pid 2>/dev/null; exit 130' INT
  until docker exec racnodep1 grep -q "ORACLE RAC DATABASE IS READY TO USE" "$log" 2>/dev/null; do
    if docker exec racnodep1 grep -qE "Exiting|Error:" "$log" 2>/dev/null &&
       ! docker exec racnodep1 pgrep -f main.py >/dev/null 2>&1; then
      kill "$tail_pid" 2>/dev/null || true
      die "setup appears to have failed; see ./rac.sh logs"
    fi
    sleep 15
  done
  kill "$tail_pid" 2>/dev/null || true
  trap - INT
  info "ORACLE RAC DATABASE IS READY TO USE"
}

cmd_up() {
  preflight
  make_secrets
  "${DC[@]}" up -d --build
  wait_ready
  cmd_status
}

cmd_status() {
  "${DC[@]}" ps
  if docker exec racnodep1 test -x /u01/app/23ai/grid/bin/crsctl 2>/dev/null; then
    echo
    docker exec racnodep1 su - grid -c "crsctl check cluster -all" || true
    docker exec racnodep1 su - oracle -c "srvctl status database -d ${RAC_DB_NAME:-ORCLCDB}" || true
  fi
}

# Detach the ASM loop devices (/dev/loop40-42) from the Docker host/VM.
detach_loops() {
  docker run --rm --privileged --network none alpine:3.22 sh -c \
    'for n in 40 41 42; do losetup -d /dev/loop$n 2>/dev/null && echo "Detached /dev/loop$n"; done; true'
}

cmd_down() {
  "${DC[@]}" down --remove-orphans
  detach_loops
}

cmd_clean() {
  read -r -p "This deletes the cluster, ASM disks and secrets. Continue? [y/N] " a
  [[ "$a" =~ ^[Yy]$ ]] || exit 0
  "${DC[@]}" down --remove-orphans
  detach_loops
  docker volume rm rac-asm 2>/dev/null || true
  rm -rf "$SECRETS_DIR"
}

case "${1:-}" in
  up)     cmd_up ;;
  status) cmd_status ;;
  logs)   docker exec -it "$(node "${2:-1}")" tail -f /tmp/orod/oracle_db_setup.log ;;
  shell)  docker exec -it "$(node "${2:-1}")" /bin/bash ;;
  sql)    docker exec -it racnodep1 su - oracle -c "sqlplus / as sysdba" ;;
  stop)   "${DC[@]}" stop ;;
  # "up" (not "start") so rac-asm-init re-attaches the loop devices, which
  # don't survive a Docker Desktop restart.
  start)  "${DC[@]}" up -d ;;
  down)   cmd_down ;;
  clean)  cmd_clean ;;
  *) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
