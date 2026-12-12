#!/usr/bin/env bash
# Железный слой ThinkPad — внутри lfs-chroot (root).
# tp_smapi+thinkpad_ec+hdaps (вне-дерево модули ядра) + thinkfan +
# backlight-правила и вспомогательные скрипты. Под blpkg, идемпотентно.
set -euo pipefail

export PATH=/usr/bin:/usr/sbin:/bin:/sbin:/usr/local/bin
export MAKEFLAGS="-j$(nproc)"
SRC=/sources/blfs
KSRC_TB=/sources/linux-7.2.10.tar.xz   # тарбол из LFS-сборки
KSRC=/usr/src/linux-7.2.10
KVER=$(basename /boot/vmlinuz-* | sed 's/^vmlinuz-//')
FILES=/sources/blfs/thinkpad-files      # сюда копируется files/ из мода
mkdir -p "$SRC"

die()  { echo "FAIL: $*" >&2; exit 1; }
step() { printf '\n════════ %s  %s\n' "$(date +%T)" "$*"; }
installed() { [ -f "/var/lib/blpkg/$1.files" ]; }
fetch() { local n=${2:-${1##*/}}; [ -f "$SRC/$n" ] || wget -nv -c -O "$SRC/$n" "$1" || die "wget $1"; }
extract() {
  local tb=$1 d
  d=$(mktemp -d /tmp/pkg.XXXXXX)
  tar -xf "$SRC/$tb" -C "$d" --strip-components=1
  echo "$d"
}

################## 0. дерево ядра для внешних модулей #######################

if [ ! -f "/lib/modules/$KVER/build/Makefile" ]; then
  step "kernel tree $KVER → modules_prepare"
  mkdir -p /usr/src
  [ -d "$KSRC" ] || tar -xf "$KSRC_TB" -C /usr/src
  cp "/boot/config-$KVER" "$KSRC/.config"
  make -C "$KSRC" olddefconfig modules_prepare || die modules_prepare
  mkdir -p "/lib/modules/$KVER"
  ln -sfn "$KSRC" "/lib/modules/$KVER/build"
fi

################## 1. tp_smapi + thinkpad_ec + hdaps ########################

fetch https://github.com/linux-thinkpad/tp_smapi/archive/refs/tags/tp-smapi/0.45.tar.gz tp-smapi-0.45.tar.gz
if ! installed tp-smapi-0.45; then
  step "tp_smapi-0.45 (+hdaps)"
  d=$(extract tp-smapi-0.45.tar.gz)
  # strncpy выпилен из ядра 6.9+ → strscpy (tp_smapi 0.45 ещё на старом API)
  sed -i 's|strncpy(buf, (char \*)row+offset, maxlen)|strscpy(buf, (char *)row+offset, maxlen)|' "$d/tp_smapi.c"
  ( cd "$d" && make KVER="$KVER" HDAPS=1 ) || die tp-smapi
  blpkg begin tp-smapi-0.45
  ( cd "$d" && make KVER="$KVER" HDAPS=1 install ) || die "tp-smapi install"
  # автозагрузка при старте
  cat > /etc/modules-load.d/tp-smapi.conf <<'EOF'
thinkpad_ec
tp_smapi
hdaps
EOF
  blpkg end tp-smapi-0.45
  rm -rf "$d"
fi

################## 2. yaml-cpp → thinkfan ###################################

fetch https://github.com/jbeder/yaml-cpp/archive/refs/tags/0.8.0.tar.gz yaml-cpp-0.8.0.tar.gz
if ! installed yaml-cpp-0.8.0; then
  step "yaml-cpp-0.8.0"
  d=$(extract yaml-cpp-0.8.0.tar.gz)
  ( cd "$d" && cmake -B build -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX=/usr -DBUILD_SHARED_LIBS=ON \
      -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
      -DCMAKE_CXX_FLAGS=-include\ cstdint \
      -DYAML_BUILD_SHARED_LIBS=ON -DYAML_CPP_BUILD_TESTS=OFF \
      -DYAML_CPP_BUILD_TOOLS=OFF -DYAML_CPP_BUILD_CONTRIB=OFF \
    && cmake --build build ) || die yaml-cpp
  blpkg begin yaml-cpp-0.8.0
  ( cd "$d" && cmake --install build ) || die "yaml-cpp install"
  blpkg end yaml-cpp-0.8.0
  rm -rf "$d" && /sbin/ldconfig
fi

fetch https://github.com/vmatare/thinkfan/archive/refs/tags/2.0.0.tar.gz thinkfan-2.0.0.tar.gz
if ! installed thinkfan-2.0.0; then
  step "thinkfan-2.0.0"
  d=$(extract thinkfan-2.0.0.tar.gz)
  # баг 2.0.0: libsensors.cpp попадает в SRC_FILES безусловно, а класс объявлен
  # под #ifdef USE_LM_SENSORS — без lm-sensors файл не компилируется
  sed -i '/src\/libsensors.cpp/d' "$d/CMakeLists.txt"
  ( cd "$d" && cmake -B build -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX=/usr -DUSE_YAML=ON -DUSE_NVML=OFF \
      -DUSE_LM_SENSORS=OFF \
    && cmake --build build ) || die thinkfan
  blpkg begin thinkfan-2.0.0
  ( cd "$d" && cmake --install build ) || die "thinkfan install"
  install -D -m644 "$FILES/thinkfan.yaml" /etc/thinkfan.yaml
  blpkg end thinkfan-2.0.0
  rm -rf "$d" && /sbin/ldconfig
fi

# thinkfan.service ставится cmake'ом; в chroot systemctl enable работает
# офлайн (создаёт wants-симлинк)
systemctl enable thinkfan.service 2>/dev/null || \
  ln -sfn /usr/lib/systemd/system/thinkfan.service \
    /etc/systemd/system/multi-user.target.wants/thinkfan.service

################## 3. backlight + скрипты + группы ##########################

if ! installed thinkpad-files; then
  step "tpc-bright + dwm-status + udev-rule + video group"
  blpkg begin thinkpad-files
  install -m755 "$FILES/tpc-bright" /usr/local/bin/tpc-bright
  install -m755 "$FILES/dwm-status" /usr/local/bin/dwm-status
  install -m644 "$FILES/40-backlight.rules" /etc/udev/rules.d/40-backlight.rules
  blpkg end thinkpad-files
fi
usermod -aG video kolo

################## 4. cmdline ядра: fan_control для thinkpad_acpi ###########

if ! grep -q 'thinkpad_acpi.fan_control=1' /boot/grub/grub.cfg; then
  step "grub.cfg: +thinkpad_acpi.fan_control=1"
  sed -i.bak 's|ro fbcon=|ro thinkpad_acpi.fan_control=1 fbcon=|' /boot/grub/grub.cfg
fi

step "ГОТОВО — thinkpad-слой собран"
