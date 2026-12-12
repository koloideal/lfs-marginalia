#!/usr/bin/env bash
# mkimg.sh — создаёт raw-образ для сборки LFS: файл → MBR → swap + ext4.
# Разметка: p1 = swap, p2 = корень (bootable) — как в profiles/thinkpad-x200s.
# Запускать на хосте. Использование:
#   ./mkimg.sh              # создать образ, упасть если файл уже есть
#   ./mkimg.sh --replace    # перезаписать существующий (СТИРАЕТ образ!)
# Параметры — переменными окружения: IMG SIZE SWAP_SIZE LABEL_ID ROOT_LABEL
set -euo pipefail

IMG=${IMG:-/home/lfs-build/lfs.img}
SIZE=${SIZE:-24G}
SWAP_SIZE=${SWAP_SIZE:-2G}
LABEL_ID=${LABEL_ID:-0xbace5795}   # подпись MBR → из неё PARTUUID в fstab/grub.cfg
ROOT_LABEL=${ROOT_LABEL:-lfsroot}

if [[ $EUID -ne 0 ]]; then
  exec sudo "$(readlink -f "$0")" "$@"
fi

if [[ ${1:-} == --replace ]]; then
  [[ -e $IMG ]] && echo "образ $IMG будет ПЕРЕЗАПИСАН"
elif [[ -e $IMG ]]; then
  echo "образ уже существует: $IMG" >&2
  echo "для перезаписи запустите с --replace (содержимое будет стёрто)" >&2
  exit 1
fi

for t in truncate sfdisk losetup udevadm mkswap mkfs.ext4; do
  command -v "$t" >/dev/null || { echo "нет инструмента: $t" >&2; exit 1; }
done

echo "создаю $IMG (размер $SIZE: swap $SWAP_SIZE + корень ext4, label-id $LABEL_ID) ..."
truncate -s "$SIZE" "$IMG"

sfdisk "$IMG" <<EOF
label: dos
label-id: $LABEL_ID
,$SWAP_SIZE,82
,+,83,*
EOF

LOOP=$(losetup -fP --show "$IMG")
trap 'losetup -d "$LOOP" 2>/dev/null || true' EXIT
udevadm settle

mkswap "${LOOP}p1"
mkfs.ext4 -L "$ROOT_LABEL" "${LOOP}p2"

losetup -d "$LOOP"
trap - EXIT

partuuid=${LABEL_ID#0x}
echo
echo "готово: $IMG"
echo "  p1 swap     PARTUUID=${partuuid}-01"
echo "  p2 root     PARTUUID=${partuuid}-02  (label: $ROOT_LABEL)"
echo "следующий шаг: примонтировать корень к \$LFS или войти через lfs-chroot"
