#!/usr/bin/env bash
# deploy.sh — заливка raw-образа диска на таргет: zstd | ssh | dd,
# затем расширение последнего раздела и ФС под весь диск.
# Запускать на хосте. Использование:
#   ./deploy.sh <образ.img> <ssh-цель> [диск] [--yes] [--dry-run]
# Пример:
#   ./deploy.sh /home/lfs-build/lfs.img root@192.168.31.199 /dev/sda
set -euo pipefail

IMG=${1:-}
DEST=${2:-}
DEV=${3:-/dev/sda}
YES=0 DRY=0
for a in "${@:4}"; do
  case $a in
    --yes) YES=1 ;;
    --dry-run) DRY=1 ;;
    *) echo "неизвестный флаг: $a" >&2; exit 2 ;;
  esac
done

[[ -n $IMG && -n $DEST ]] || {
  echo "использование: $0 <образ.img> <ssh-цель> [диск] [--yes] [--dry-run]" >&2
  exit 2
}
[[ -f $IMG ]] || { echo "нет образа: $IMG" >&2; exit 1; }
command -v zstd ssh >/dev/null || { echo "нужны zstd и ssh на хосте" >&2; exit 1; }

img_size=$(stat -c %s "$IMG")
img_id=$(fdisk -l "$IMG" 2>/dev/null | awk '/Disk identifier/{print $3}')
echo "образ: $IMG ($img_size байт), идентификатор MBR: ${img_id:-неизвестен}"

# --- проверки на таргете ---
echo "проверяю таргет $DEST ..."
target_info=$(ssh -o BatchMode=yes -o ConnectTimeout=8 "$DEST" "
  [[ -b $DEV ]] || exit 1
  size=\$(lsblk -bdno SIZE $DEV | head -1)
  ident=\$(fdisk -l $DEV | awk '/Disk identifier/{print \$3}')
  lastp=\$(lsblk -nro NAME $DEV | tail -1)
  model=\$(cat /sys/block/\$(basename $DEV)/device/model 2>/dev/null | xargs)
  printf 'OK|%s|%s|%s|%s\n' \"\$size\" \"\$ident\" \"\$lastp\" \"\$model\"
") || { echo "таргет недоступен по ssh или нет устройства $DEV" >&2; exit 1; }

IFS='|' read -r _ t_size t_id t_last t_model <<<"$target_info"
echo "таргет: $DEV ($t_model, $t_size байт), идентификатор MBR: $t_id, последний раздел: $t_last"

(( t_size >= img_size )) || {
  echo "ошибка: диск таргета ($t_size) меньше образа ($img_size)" >&2; exit 1
}

if [[ -n $img_id && $t_id != "$img_id" ]]; then
  echo "ВНИМАНИЕ: идентификаторы MBR различаются ($img_id != $t_id) —" >&2
  echo "либо первый деплой на этот диск, либо НЕ ТОТ диск/таргет!" >&2
fi

if (( DRY )); then
  echo "[dry-run] запись не выполнялась"
  exit 0
fi

if (( YES == 0 )); then
  printf 'залить %s → %s:%s и расширить раздел? [yes/N] ' "$IMG" "$DEST" "$DEV"
  read -r ans
  [[ $ans == yes ]] || { echo "отменено"; exit 0; }
fi

echo "заливаю образ (zstd -T0 | ssh | dd bs=4M) ..."
zstd -T0 -3 -c "$IMG" | ssh "$DEST" "zstd -d | dd of=$DEV bs=4M conv=fsync status=progress"

# расширить последний раздел под весь диск, если он больше образа
if (( t_size > img_size )); then
  echo "расширяю $t_last под весь диск и ращу ФС ..."
  num=${t_last##*[!0-9]}
  sep=''
  if [[ $DEV == *[0-9] ]]; then sep=p; fi
  ssh "$DEST" "
    echo 'size=+' | sfdisk --no-reread $DEV -N$num &&
    partx -u $DEV &&
    ( resize2fs $DEV$sep$num ||
      echo 'расширение ФС отложено — после reboot выполните: resize2fs $DEV$sep$num' ) &&
    sync
  "
fi

echo "готово. перезагрузите таргет: ssh $DEST reboot"
echo "после dd и до перезагрузки не выполняйте на таргете операций с диском"
