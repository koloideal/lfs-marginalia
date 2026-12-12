#!/usr/bin/env bash
# qemu-check.sh — smoke-test образа: загрузка в QEMU со -snapshot,
# ожидание sshd, проверка состояния системы, выключение.
# Запускать на хосте. Использование:
#   ./qemu-check.sh [образ.img] [--gui]
#   --gui — окно QEMU вместо headless-режима с проверкой по ssh.
# Параметры: IMG PORT MEM
set -euo pipefail

IMG=${IMG:-/home/lfs-build/lfs.img}
PORT=${PORT:-2222}
MEM=${MEM:-1G}
GUI=0
for a in "$@"; do
  case $a in
    --gui) GUI=1 ;;
    *) IMG=$a ;;
  esac
done

[[ -f $IMG ]] || { echo "нет образа: $IMG" >&2; exit 1; }
command -v qemu-system-x86_64 >/dev/null || { echo "нет qemu-system-x86_64" >&2; exit 1; }

QEMU=(qemu-system-x86_64
  -machine pc -cpu Penryn -smp 2 -m "$MEM"
  -drive file="$IMG",format=raw,if=virtio
  -snapshot
  -netdev "user,id=n0,hostfwd=tcp:127.0.0.1:${PORT}-:22"
  -device e1000e,netdev=n0)

if (( GUI )); then
  echo "запускаю QEMU с окном; -snapshot: образ не изменится"
  exec "${QEMU[@]}" -display gtk
fi

PID=$(mktemp -u --suffix=.qpid)
trap '[[ -f $PID ]] && kill "$(cat "$PID")" 2>/dev/null; rm -f "$PID"' EXIT

echo "загрузка $IMG в QEMU (headless, -snapshot) ..."
"${QEMU[@]}" -display none -daemonize -pidfile "$PID"

SSH=(ssh -o BatchMode=yes -o ConnectTimeout=3
     -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null
     -p "$PORT" root@127.0.0.1)

echo "жду sshd внутри гостя (до ~2 мин, порт $PORT) ..."
ok=0
for _ in $(seq 1 40); do
  # баннер sshd уже доказывает: загрузка + сеть + sshd живы
  if timeout 3 bash -c "exec 3<>/dev/tcp/127.0.0.1/$PORT && head -c4 <&3" 2>/dev/null | grep -q 'SSH-'; then
    ok=1; break
  fi
  sleep 3
done
(( ok )) || { echo "sshd в госте не ответил — смотрите загрузку с --gui" >&2; exit 1; }
echo "гость загрузился, sshd отвечает"

echo
if "${SSH[@]}" true 2>/dev/null; then
  echo "--- состояние гостя ---"
  "${SSH[@]}" 'hostname; cat /etc/lfs-release 2>/dev/null; uname -r;
               systemctl is-system-running; systemctl --failed --no-legend;
               networkctl list --no-legend 2>/dev/null | grep -v lo'
  echo "--- конец ---"
else
  echo "войти по ключу не вышло: в образе нет вашего ключа у root." >&2
  echo "система при этом поднялась (sshd отвечает) — проверка пройдена." >&2
  echo "чтобы получать полный отчёт, добавьте ключ в /root/.ssh/authorized_keys внутри образа." >&2
fi
