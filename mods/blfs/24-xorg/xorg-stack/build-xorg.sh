#!/usr/bin/env bash
# Сборка Xorg-стека BLFS 13.1 на ThinkPad X200s — внутри lfs-chroot (root).
# Каждый пакет ставится под blpkg: манифест /var/lib/blpkg/<имя>.files.
# Идемпотентен: пакет с манифестом пропускается — при падении перезапуск
# продолжает с того же места.
set -euo pipefail

export PATH=/usr/bin:/usr/sbin:/bin:/sbin
export XORG_PREFIX=/usr
export XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"
export ACLOCAL="aclocal -I /usr/share/aclocal"
export MAKEFLAGS="-j$(nproc)"

SRC=/sources/blfs
mkdir -p "$SRC" && cd "$SRC"

step() { printf '\n════════ %s  %s\n' "$(date +%T)" "$*"; }
die()  { echo "FAIL: $*" >&2; exit 1; }
installed() { [ -f "/var/lib/blpkg/$1.files" ]; }
fetch() { [ -f "$SRC/${1##*/}" ] || wget -nv -c -P "$SRC" "$1" || die "wget $1"; }

extract() { # tarball -> свежая директория (печатает путь)
  local d
  d=$(mktemp -d "/tmp/pkg.XXXXXX")
  tar -xf "$SRC/$1" -C "$d" --strip-components=1 || die "untar $1"
  echo "$d"
}

conf_pkg() { # <имя-манифеста> <tarball> [configure args]
  local name=$1 tb=$2 d; shift 2
  installed "$name" && { step "$name — уже собран"; return; }
  step "$name"
  d=$(extract "$tb")
  ( cd "$d" && ./configure $XORG_CONFIG "$@" && make ) || die "configure/make $name"
  blpkg begin "$name"
  ( cd "$d" && make install ) || die "install $name"
  blpkg end "$name"
  rm -rf "$d" && /sbin/ldconfig
}

meson_pkg() { # <имя-манифеста> <tarball> [meson args]
  local name=$1 tb=$2 d; shift 2
  installed "$name" && { step "$name — уже собран"; return; }
  step "$name"
  d=$(extract "$tb")
  ( cd "$d" && meson setup build --prefix="$XORG_PREFIX" --buildtype=release "$@" \
      && ninja -C build ) || die "meson/ninja $name"
  blpkg begin "$name"
  ( cd "$d" && ninja -C build install ) || die "install $name"
  blpkg end "$name"
  rm -rf "$d" && /sbin/ldconfig
}

# бандл: md5-файл в $SRC + базовый URL; книжный цикл, каждый пакет — в blpkg
bundle() { # <md5-файл> <base-url>
  local md5f=$1 base=$2 pkg pd dir
  dir=$SRC/bundle-${md5f%.md5}
  mkdir -p "$dir" && cd "$dir"
  for pkg in $(grep -v '^#' "$SRC/$md5f" | awk '{print $2}'); do
    [ -f "$pkg" ] || wget -nv -c "$base$pkg" || die "wget $pkg"
  done
  md5sum -c "$SRC/$md5f" >/dev/null || die "md5 mismatch $md5f"
  for pkg in $(grep -v '^#' "$SRC/$md5f" | awk '{print $2}'); do
    pd=${pkg%.tar.?z*}
    installed "$pd" && continue
    step "$pd  (бандл $md5f)"
    rm -rf "$pd"; tar -xf "$pkg"; cd "$pd"
    case "$pd" in
      libXfont2-*)
        ./configure $XORG_CONFIG --docdir="$XORG_PREFIX/share/doc/$pd" --disable-devel-docs && make ;;
      libXt-*)
        ./configure $XORG_CONFIG --docdir="$XORG_PREFIX/share/doc/$pd" --with-appdefaultdir=/etc/X11/app-defaults && make ;;
      libXpm-*)
        ./configure $XORG_CONFIG --docdir="$XORG_PREFIX/share/doc/$pd" --disable-open-zfile && make ;;
      libpciaccess-*|libxkbfile-*)
        meson setup build --prefix="$XORG_PREFIX" --buildtype=release && ninja -C build ;;
      *)
        ./configure $XORG_CONFIG && make ;;
    esac || die "build $pd"
    blpkg begin "$pd"
    case "$pd" in
      libpciaccess-*|libxkbfile-*) ninja -C build install ;;
      *) make install ;;
    esac || die "install $pd"
    blpkg end "$pd"
    cd "$dir" && rm -rf "$pd" && /sbin/ldconfig
  done
  cd "$SRC"
}

############################ 0. среда Xorg ##################################

step "Xorg-окружение: /etc/profile.d/xorg.sh"
if [ ! -f /etc/profile.d/xorg.sh ]; then
  cat > /etc/profile.d/xorg.sh <<'EOF'
XORG_PREFIX="/usr"
XORG_CONFIG="--prefix=$XORG_PREFIX --sysconfdir=/etc --localstatedir=/var --disable-static"
export XORG_PREFIX XORG_CONFIG
EOF
  chmod 644 /etc/profile.d/xorg.sh
fi
grep -qx '/usr/lib' /etc/ld.so.conf || echo "/usr/lib" >> /etc/ld.so.conf

########################## 1. диагностика ###################################

fetch https://mj.ucw.cz/download/linux/pci/pciutils-3.15.0.tar.gz
if ! installed pciutils-3.15.0; then
  step "pciutils-3.15.0"
  d=$(extract pciutils-3.15.0.tar.gz)
  ( cd "$d"
    sed -r '/INSTALL/{/PCI_IDS|update-pciids /d; s/update-pciids.8//}' -i Makefile
    make PREFIX=/usr SHAREDIR=/usr/share/hwdata SHARED=yes ) || die pciutils
  blpkg begin pciutils-3.15.0
  ( cd "$d" && make PREFIX=/usr SHAREDIR=/usr/share/hwdata SHARED=yes install install-lib \
      && chmod -v 755 /usr/lib/libpci.so ) || die "pciutils install"
  blpkg end pciutils-3.15.0
  rm -rf "$d"
fi

#################### 2. фундамент протокола #################################

fetch https://www.x.org/pub/individual/util/util-macros-1.20.2.tar.xz
conf_pkg util-macros-1.20.2 util-macros-1.20.2.tar.xz

fetch https://xorg.freedesktop.org/archive/individual/proto/xorgproto-2025.1.tar.xz
if ! installed xorgproto-2025.1; then
  step "xorgproto-2025.1"
  d=$(extract xorgproto-2025.1.tar.xz)
  ( cd "$d" && meson setup build --prefix="$XORG_PREFIX" && ninja -C build ) || die xorgproto
  blpkg begin xorgproto-2025.1
  ( cd "$d" && ninja -C build install \
      && mv -v "$XORG_PREFIX/share/doc/xorgproto"{,-2025.1} ) || die "xorgproto install"
  blpkg end xorgproto-2025.1
  rm -rf "$d"
fi

fetch https://www.x.org/pub/individual/lib/libXau-1.0.12.tar.xz
conf_pkg libXau-1.0.12 libXau-1.0.12.tar.xz

fetch https://www.x.org/pub/individual/lib/libXdmcp-1.1.5.tar.xz
conf_pkg libXdmcp-1.1.5 libXdmcp-1.1.5.tar.xz --docdir='${datadir}'/doc/libXdmcp-1.1.5

fetch https://xorg.freedesktop.org/archive/individual/proto/xcb-proto-1.17.0.tar.xz
if ! installed xcb-proto-1.17.0; then
  step "xcb-proto-1.17.0"
  d=$(extract xcb-proto-1.17.0.tar.xz)
  ( cd "$d" && PYTHON=python3 ./configure $XORG_CONFIG && make ) || die xcb-proto
  blpkg begin xcb-proto-1.17.0
  ( cd "$d" && make install \
      && rm -f "$XORG_PREFIX/lib/pkgconfig/xcb-proto.pc" ) || die "xcb-proto install"
  blpkg end xcb-proto-1.17.0
  rm -rf "$d"
fi

fetch https://xorg.freedesktop.org/archive/individual/lib/libxcb-1.17.0.tar.xz
conf_pkg libxcb-1.17.0 libxcb-1.17.0.tar.xz --without-doxygen --docdir='${datadir}'/doc/libxcb-1.17.0

############### 3. шрифтовой стек (нужен до x7lib) ##########################

fetch https://downloads.sourceforge.net/libpng/libpng-1.6.58.tar.gz
fetch https://downloads.sourceforge.net/sourceforge/libpng-apng/libpng-1.6.58-apng.patch.gz
if ! installed libpng-1.6.58; then
  step "libpng-1.6.58 (+apng)"
  d=$(extract libpng-1.6.58.tar.gz)
  ( cd "$d" && zcat "$SRC/libpng-1.6.58-apng.patch.gz" | patch -p1 \
      && ./configure --prefix=/usr --disable-static && make ) || die libpng
  blpkg begin libpng-1.6.58
  ( cd "$d" && make install \
      && install -vDm644 README libpng-manual.txt -t /usr/share/doc/libpng-1.6.58 ) || die "libpng install"
  blpkg end libpng-1.6.58
  rm -rf "$d" && /sbin/ldconfig
fi

fetch https://downloads.sourceforge.net/freetype/freetype-2.14.3.tar.xz
fetch https://downloads.sourceforge.net/freetype/freetype-doc-2.14.3.tar.xz
if ! installed freetype-2.14.3; then
  step "freetype-2.14.3"
  d=$(extract freetype-2.14.3.tar.xz)
  ( cd "$d"
    tar -xf "$SRC/freetype-doc-2.14.3.tar.xz" --strip-components=2 -C docs
    sed -ri "s:.*(AUX_MODULES.*valid):\1:" modules.cfg
    sed -r "s:.*(#.*SUBPIXEL_RENDERING) .*:\1:" -i include/freetype/config/ftoption.h
    ./configure --prefix=/usr --disable-static --enable-freetype-config --with-harfbuzz=dynamic
    make ) || die freetype
  blpkg begin freetype-2.14.3
  ( cd "$d" && make install && cp -v -R docs -T /usr/share/doc/freetype-2.14.3 \
      && rm -v /usr/share/doc/freetype-2.14.3/freetype-config.1 ) || die "freetype install"
  blpkg end freetype-2.14.3
  rm -rf "$d" && /sbin/ldconfig
fi

fetch https://gitlab.freedesktop.org/api/v4/projects/890/packages/generic/fontconfig/2.18.3/fontconfig-2.18.3.tar.xz
if ! installed fontconfig-2.18.3; then
  step "fontconfig-2.18.3"
  d=$(extract fontconfig-2.18.3.tar.xz)
  ( cd "$d" && ./configure --prefix=/usr --sysconfdir=/etc --localstatedir=/var \
      --disable-docs --docdir=/usr/share/doc/fontconfig-2.18.3 && make ) || die fontconfig
  blpkg begin fontconfig-2.18.3
  ( cd "$d" && make install \
      && install -v -dm755 /usr/share/{man/man{1,3,5},doc/fontconfig-2.18.3} \
      && install -v -m644 fc-*/*.1 /usr/share/man/man1 \
      && install -v -m644 doc/*.3 /usr/share/man/man3 \
      && install -v -m644 doc/fonts-conf.5 /usr/share/man/man5 \
      && install -v -m644 doc/*.{pdf,sgml,txt,html} /usr/share/doc/fontconfig-2.18.3 ) || die "fontconfig install"
  blpkg end fontconfig-2.18.3
  rm -rf "$d" && /sbin/ldconfig
fi

########################## 4. бандлы Xorg-libs ##############################

cat > "$SRC/lib-7.md5" <<'EOF'
6ad67d4858814ac24e618b8072900664  xtrans-1.6.0.tar.xz
b617a053d2003cc81309f4e13d01379c  libX11-1.8.13.tar.xz
ea8149187a26e9df6dbd94a60b3d8da0  libXext-1.3.7.tar.xz
c5cc0942ed39c49b8fcd47a427bd4305  libFS-1.0.10.tar.xz
d1ffde0a07709654b20bada3f9abdd16  libICE-1.1.2.tar.xz
3aeeea05091db1c69e6f768e0950a431  libSM-1.2.6.tar.xz
ec09c90a1cfd2c0630321d366a5e7203  libXScrnSaver-1.2.5.tar.xz
9acd189c68750b5028cf120e53c68009  libXt-1.3.1.tar.xz
1ef8065f0284e76c2238770365012ab2  libXmu-1.3.1.tar.xz
cdc7a83243dba674b1ea3c365a1deab1  libXpm-3.5.19.tar.xz
2a9793533224f92ddad256492265dd82  libXaw-1.0.16.tar.xz
baa39ada682dd524491a165bb0dfc708  libXfixes-6.0.2.tar.xz
132816d5efccb883bbc2bf45eb905770  libXcomposite-0.4.7.tar.xz
4c54dce455d96e3bdee90823b0869f89  libXrender-0.9.12.tar.xz
5ce55e952ec2d84d9817169d5fdb7865  libXcursor-1.2.3.tar.xz
72bb73f2a07f81784ad69a39d7df1da2  libXdamage-1.1.7.tar.xz
3cba344d6b351cf308114865afa0d91e  libfontenc-1.1.9.tar.xz
134b3f673f6ecd3e67c0e892dd1a89e8  libXfont2-2.0.9.tar.xz
d378be0fcbd1f689f9a132e0d642bc4b  libXft-2.3.9.tar.xz
2b1cde310bc361464df43276fb969adf  libXi-1.8.3.tar.xz
5f3f5754a40730d1518233a60ba5c48e  libXinerama-1.1.6.tar.xz
b550dfa388292a821aecdd52acecc94c  libXrandr-1.5.5.tar.xz
5014282a08b54ec0edfa73c5cf9ae2c1  libXres-1.2.3.tar.xz
b62dc44d8e63a67bb10230d54c44dcb7  libXtst-1.2.5.tar.xz
8a26503185afcb1bbd2c65e43f775a67  libXv-1.0.13.tar.xz
de4227c5722a8f5ca5748f3ef524aeee  libXvMC-1.0.15.tar.xz
543164f1239fbe92cc0a9128d8da88e9  libXxf86dga-1.1.7.tar.xz
bea9e3707fae6c3275769e771006fa0f  libXxf86vm-1.1.7.tar.xz
0c11ea502b531e59563a9aa7979146fc  libpciaccess-0.19.tar.xz
fa0faa5b6a8e726186c535d73712ccea  libxkbfile-1.2.0.tar.xz
9805be7e18f858bed9938542ed2905dc  libxshmfence-1.3.3.tar.xz
53b72ce969745f8d3e41175d6549ce0b  libXpresent-1.0.2.tar.xz
EOF
bundle lib-7.md5 https://www.x.org/pub/individual/lib/

fetch https://www.x.org/pub/individual/lib/libxcvt-0.1.3.tar.xz
meson_pkg libxcvt-0.1.3 libxcvt-0.1.3.tar.xz

fetch https://xcb.freedesktop.org/dist/xcb-util-0.4.1.tar.xz
conf_pkg xcb-util-0.4.1 xcb-util-0.4.1.tar.xz

cat > "$SRC/xcb-utils.md5" <<'EOF'
a67bfac2eff696170259ef1f5ce1b611  xcb-util-image-0.4.1.tar.xz
fbdc05f86f72f287ed71b162f1a9725a  xcb-util-keysyms-0.4.1.tar.xz
193b890e2a89a53c31e2ece3afcbd55f  xcb-util-renderutil-0.3.10.tar.xz
581b3a092e3c0c1b4de6416d90b969c3  xcb-util-wm-0.4.2.tar.xz
e85bccd1993992be07232f8b80a814c8  xcb-util-cursor-0.1.6.tar.xz
322cf9df283625223933ffcecb4a1cca  xcb-util-errors-1.0.1.tar.xz
EOF
bundle xcb-utils.md5 https://xorg.freedesktop.org/archive/individual/lib/

################### 5. GL-стек: pixman → libdrm → mesa ######################

fetch https://www.cairographics.org/releases/pixman-0.46.4.tar.gz
meson_pkg pixman-0.46.4 pixman-0.46.4.tar.gz

fetch https://dri.freedesktop.org/libdrm/libdrm-2.4.134.tar.xz
meson_pkg libdrm-2.4.134 libdrm-2.4.134.tar.xz -D udev=true -D valgrind=disabled

step "python-модули для Mesa: Mako, PyYAML"
python3 -c 'import mako' 2>/dev/null || pip3 install --no-cache-dir Mako
python3 -c 'import yaml' 2>/dev/null || pip3 install --no-cache-dir PyYAML

# crocus в Mesa 26 тянет mesa_clc → нужен LLVM с clang; заодно
# получаем llvmpipe — программный GL в QEMU/на чужом железе.
fetch https://cmake.org/files/v4.4/cmake-4.4.2.tar.gz
if ! installed cmake-4.4.2; then
  step "cmake-4.4.2"
  d=$(extract cmake-4.4.2.tar.gz)
  ( cd "$d"
    sed -i '/"lib64"/s/64//' Modules/GNUInstallDirs.cmake
    ./bootstrap --prefix=/usr --mandir=/share/man \
        --docdir=/share/doc/cmake-4.4.2
    make ) || die cmake
  blpkg begin cmake-4.4.2
  ( cd "$d" && make install ) || die "cmake install"
  blpkg end cmake-4.4.2
  rm -rf "$d" && /sbin/ldconfig
fi

fetch https://github.com/llvm/llvm-project/releases/download/llvmorg-22.1.8/llvm-project-22.1.8.src.tar.xz
fetch https://www.linuxfromscratch.org/patches/blfs/13.1/llvm-22.1.8-upstream_fix-1.patch
if ! installed llvm-22.1.8; then
  step "llvm-22.1.8 (clang+compiler-rt) — долгая сборка"
  d=$(extract llvm-project-22.1.8.src.tar.xz)
  ( cd "$d"
    patch -Np1 -i "$SRC/llvm-22.1.8-upstream_fix-1.patch"
    grep -rl '#!.*python$' | xargs sed -i '1s/python$/python3/'
    sed 's/utility/tool/' -i llvm/utils/FileCheck/CMakeLists.txt
    mkdir -v llvm/build && cd llvm/build
    CC=gcc CXX=g++ cmake \
      -D CMAKE_INSTALL_PREFIX=/usr \
      -D CMAKE_SKIP_INSTALL_RPATH=ON \
      -D LLVM_ENABLE_FFI=ON \
      -D CMAKE_BUILD_TYPE=Release \
      -D LLVM_BUILD_LLVM_DYLIB=ON \
      -D LLVM_LINK_LLVM_DYLIB=ON \
      -D LLVM_ENABLE_RTTI=ON \
      -D LLVM_TARGETS_TO_BUILD="host;SPIRV" \
      -D LLVM_ENABLE_PROJECTS=clang \
      -D LLVM_ENABLE_RUNTIMES=compiler-rt \
      -D LLVM_BINUTILS_INCDIR=/usr/include \
      -D LLVM_INCLUDE_BENCHMARKS=OFF \
      -D CLANG_DEFAULT_PIE_ON_LINUX=ON \
      -D CLANG_CONFIG_FILE_SYSTEM_DIR=/etc/clang \
      -W no-author -G Ninja ..
    ninja ) || die llvm
  blpkg begin llvm-22.1.8
  ( cd "$d/llvm/build" && ninja install ) || die "llvm install"
  mkdir -pv /etc/clang
  for i in clang clang++; do echo -fstack-protector-strong > "/etc/clang/$i.cfg"; done
  blpkg end llvm-22.1.8
  rm -rf "$d" && /sbin/ldconfig
fi

# mesa_clc требует LLVMSPIRVLib → цепочка SPIRV-Headers → SPIRV-Tools
# → libxml2 → SPIRV-LLVM-Translator
fetch https://github.com/KhronosGroup/SPIRV-Headers/archive/vulkan-sdk-1.4.357.0/SPIRV-Headers-vulkan-sdk-1.4.357.0.tar.gz
if ! installed spirv-headers-1.4.357.0; then
  step "spirv-headers-1.4.357.0"
  d=$(extract SPIRV-Headers-vulkan-sdk-1.4.357.0.tar.gz)
  ( cd "$d" && mkdir build && cd build && cmake -D CMAKE_INSTALL_PREFIX=/usr -G Ninja .. && ninja ) || die spirv-headers
  blpkg begin spirv-headers-1.4.357.0
  ( cd "$d/build" && ninja install ) || die "spirv-headers install"
  blpkg end spirv-headers-1.4.357.0
  rm -rf "$d"
fi

fetch https://github.com/KhronosGroup/SPIRV-Tools/archive/vulkan-sdk-1.4.357.0/SPIRV-Tools-vulkan-sdk-1.4.357.0.tar.gz
if ! installed spirv-tools-1.4.357.0; then
  step "spirv-tools-1.4.357.0"
  d=$(extract SPIRV-Tools-vulkan-sdk-1.4.357.0.tar.gz)
  ( cd "$d" && mkdir build && cd build && cmake \
      -D CMAKE_INSTALL_PREFIX=/usr \
      -D CMAKE_BUILD_TYPE=Release \
      -D SPIRV_WERROR=OFF \
      -D BUILD_SHARED_LIBS=ON \
      -D SPIRV_TOOLS_BUILD_STATIC=OFF \
      -D SPIRV-Headers_SOURCE_DIR=/usr \
      -G Ninja .. && ninja ) || die spirv-tools
  blpkg begin spirv-tools-1.4.357.0
  ( cd "$d/build" && ninja install ) || die "spirv-tools install"
  blpkg end spirv-tools-1.4.357.0
  rm -rf "$d" && /sbin/ldconfig
fi

fetch https://download.gnome.org/sources/libxml2/2.15/libxml2-2.15.3.tar.xz
if ! installed libxml2-2.15.3; then
  step "libxml2-2.15.3"
  d=$(extract libxml2-2.15.3.tar.xz)
  ( cd "$d" && sed -i "/'git'/,+3d" meson.build \
      && meson setup build --prefix=/usr --buildtype=release -D history=enabled \
      && ninja -C build ) || die libxml2
  blpkg begin libxml2-2.15.3
  ( cd "$d" && ninja -C build install \
      && sed "s/--static/--shared/" -i /usr/bin/xml2-config ) || die "libxml2 install"
  blpkg end libxml2-2.15.3
  rm -rf "$d" && /sbin/ldconfig
fi

fetch https://github.com/KhronosGroup/SPIRV-LLVM-Translator/archive/v22.1.5/SPIRV-LLVM-Translator-22.1.5.tar.gz
if ! installed spirv-llvm-translator-22.1.5; then
  step "spirv-llvm-translator-22.1.5"
  d=$(extract SPIRV-LLVM-Translator-22.1.5.tar.gz)
  ( cd "$d" && mkdir build && cd build && cmake \
      -D CMAKE_INSTALL_PREFIX=/usr \
      -D CMAKE_BUILD_TYPE=Release \
      -D BUILD_SHARED_LIBS=ON \
      -D CMAKE_SKIP_INSTALL_RPATH=ON \
      -D LLVM_EXTERNAL_SPIRV_HEADERS_SOURCE_DIR=/usr \
      -G Ninja .. && ninja ) || die spirv-llvm-translator
  blpkg begin spirv-llvm-translator-22.1.5
  ( cd "$d/build" && ninja install ) || die "spirv-llvm-translator install"
  blpkg end spirv-llvm-translator-22.1.5
  rm -rf "$d" && /sbin/ldconfig
fi

fetch https://mesa.freedesktop.org/archive/mesa-26.1.7.tar.xz
if ! installed mesa-26.1.7; then
  step "mesa-26.1.7 (crocus+llvmpipe, x11-only)"
  d=$(extract mesa-26.1.7.tar.xz)
  ( cd "$d" && meson setup build \
      --prefix="$XORG_PREFIX" \
      --buildtype=release \
      -D platforms=x11 \
      -D gallium-drivers=crocus,llvmpipe \
      -D vulkan-drivers= \
      -D valgrind=disabled \
      -D video-codecs= \
      -D libunwind=disabled \
    && ninja -C build ) || die "mesa"
  blpkg begin mesa-26.1.7
  ( cd "$d" && ninja -C build install ) || die "mesa install"
  blpkg end mesa-26.1.7
  rm -rf "$d" && /sbin/ldconfig
fi

fetch https://download.gnome.org/sources/libepoxy/1.5/libepoxy-1.5.10.tar.xz
meson_pkg libepoxy-1.5.10 libepoxy-1.5.10.tar.xz

#################### 6. приложения, шрифты, данные ##########################

fetch https://www.x.org/pub/individual/data/xbitmaps-1.1.4.tar.xz
conf_pkg xbitmaps-1.1.4 xbitmaps-1.1.4.tar.xz

cat > "$SRC/app-7.md5" <<'EOF'
36936e5bcf04b982ea87b4556d082061  iceauth-1.0.11.tar.xz
83d943bbb0e3ab868cb0a7438e135544  mkfontscale-1.2.4.tar.xz
b9efe1d21615c474b22439d41981beef  sessreg-1.1.4.tar.xz
5a10223c3305f48bfb3b09e0a7a139d1  setxkbmap-1.3.5.tar.xz
6484cd8ee30354aaaf8f490988f5f6ef  smproxy-1.0.8.tar.xz
9cfdec89ad7bd86bcdfda150ae995955  xauth-1.1.5.tar.xz
37063ccf902fe3d55a90f387ed62fe1f  xcmsdb-1.0.7.tar.xz
f97e81b2c063f6ae9b18d4b4be7543f6  xcursorgen-1.0.9.tar.xz
700556957773d378fa16a65a4406be0a  xdpyinfo-1.4.0.tar.xz
830a54ef3ba338013e06a1b5b012b4bd  xdriinfo-1.0.8.tar.xz
6d2309b05267e31923b11ed2b83f33ae  xev-1.2.7.tar.xz
687e42aa5afaec37f14da3072651c635  xgamma-1.0.8.tar.xz
45c7e956941194e5f06a9c7307f5f971  xhost-1.0.10.tar.xz
8e4d14823b7cbefe1581c398c6ab0035  xinput-1.6.4.tar.xz
b8128ff6816897bd385ca437cd2886ee  xkbcomp-1.5.0.tar.xz
543c0535367ca30e0b0dbcfa90fefdf9  xkbevd-1.1.6.tar.xz
c572508053297094995f1fc4bc681624  xkbutils-1.0.7.tar.xz
294db9393a9d8e6613e1e3dd4fe0273f  xkill-1.0.7.tar.xz
a98d83568d19cc606b114b133d6ed8be  xlsatoms-1.1.5.tar.xz
cf2fc9e9d298c149253cfc77faaa475e  xlsclients-1.1.6.tar.xz
ba2dd3db3361e374fefe2b1c797c46eb  xmessage-1.0.7.tar.xz
4e6b8655260cca88252e86f5431041c0  xmodmap-1.0.12.tar.xz
ab6c9d17eb1940afcfb80a72319270ae  xpr-1.2.0.tar.xz
5ef4784b406d11bed0fdf07cc6fba16c  xprop-1.2.8.tar.xz
211abd989eef11708cc0a4978d101014  xrandr-1.5.4.tar.xz
44894ebd60a40c54ccc44c67ad3b7de8  xrdb-1.2.3.tar.xz
af26f2a7f128f27e0df30ef246687726  xrefresh-1.1.1.tar.xz
95fcb2ae70ee7e7ef7fe70b096b3d254  xset-1.2.6.tar.xz
33c80b7744f9a452bf9e39ea7303650e  xsetroot-1.1.4.tar.xz
5076c46fe4f6da29377e462ad25c893d  xvinfo-1.1.6.tar.xz
ee94a7722c8b9e37a28f1ac0fc371454  xwd-1.0.10.tar.xz
e24406c671ab09a7ab0e13a7d1ef2752  xwininfo-1.1.7.tar.xz
53d99fe7077b162b0cb87189f7ed71ce  xwud-1.0.8.tar.xz
EOF
bundle app-7.md5 https://www.x.org/pub/individual/app/
rm -f /usr/bin/xkeystone || true

fetch https://invisible-mirror.net/archives/luit/luit-20250912.tgz
conf_pkg luit-20250912 luit-20250912.tgz

fetch https://www.x.org/pub/individual/data/xcursor-themes-1.0.7.tar.xz
conf_pkg xcursor-themes-1.0.7 xcursor-themes-1.0.7.tar.xz

cat > "$SRC/font-7.md5" <<'EOF'
42ea8cc91549e43e9251ccbd664e7864  font-util-1.4.2.tar.xz
a56b1a7f2c14173f71f010225fa131f1  encodings-1.1.0.tar.xz
dd1a744b97eb6d388d4e78b17011193e  font-alias-1.0.6.tar.xz
546d17feab30d4e3abcf332b454f58ed  font-adobe-utopia-type1-1.0.5.tar.xz
063bfa1456c8a68208bf96a33f472bb1  font-bh-ttf-1.0.4.tar.xz
51a17c981275439b85e15430a3d711ee  font-bh-type1-1.0.4.tar.xz
00f64a84b6c9886040241e081347a853  font-ibm-type1-1.0.4.tar.xz
fe972eaf13176fa9aa7e74a12ecc801a  font-misc-ethiopic-1.0.5.tar.xz
3b47fed2c032af3a32aad9acc1d25150  font-xfree86-type1-1.0.5.tar.xz
EOF
bundle font-7.md5 https://www.x.org/pub/individual/font/

# bdftopcf: конвертер BDF→PCF, нужен font-misc-misc (в бандле app-7 книги его нет)
fetch https://www.x.org/pub/individual/app/bdftopcf-1.1.tar.bz2
conf_pkg bdftopcf-1.1 bdftopcf-1.1.tar.bz2

# font-misc-misc: классический "fixed"-шрифт для xterm/X-сервера
fetch https://www.x.org/pub/individual/font/font-misc-misc-1.1.3.tar.xz
conf_pkg font-misc-misc-1.1.3 font-misc-misc-1.1.3.tar.xz

install -v -d -m755 /usr/share/fonts
ln -svfn "$XORG_PREFIX/share/fonts/X11/OTF" /usr/share/fonts/X11-OTF || true
ln -svfn "$XORG_PREFIX/share/fonts/X11/TTF" /usr/share/fonts/X11-TTF || true

fetch https://www.x.org/pub/individual/data/xkeyboard-config/xkeyboard-config-2.48.tar.xz
if ! installed xkeyboard-config-2.48; then
  step "xkeyboard-config-2.48"
  [ -d "$XORG_PREFIX/share/X11/xkb" ] && rm -rf "$XORG_PREFIX/share/X11/xkb"
  d=$(extract xkeyboard-config-2.48.tar.xz)
  ( cd "$d" && meson setup build --prefix="$XORG_PREFIX" --buildtype=release && ninja -C build ) || die xkbconf
  blpkg begin xkeyboard-config-2.48
  ( cd "$d" && ninja -C build install ) || die "xkbconf install"
  blpkg end xkeyboard-config-2.48
  rm -rf "$d" && /sbin/ldconfig
fi

################## 7. сервер, ввод, xinit ###################################

fetch https://www.x.org/pub/individual/xserver/xorg-server-21.1.24.tar.xz
fetch https://www.linuxfromscratch.org/patches/blfs/13.1/xorg-server-21.1.24-tearfree_backport-1.patch
if ! installed xorg-server-21.1.24; then
  step "xorg-server-21.1.24 (+tearfree)"
  d=$(extract xorg-server-21.1.24.tar.xz)
  ( cd "$d" && patch -Np1 -i "$SRC/xorg-server-21.1.24-tearfree_backport-1.patch" \
      && meson setup build \
        --prefix="$XORG_PREFIX" --localstatedir=/var \
        -D glamor=true -D xkb_output_dir=/var/lib/xkb \
        -D secure-rpc=false -D suid_wrapper=true \
      && ninja -C build ) || die xorg-server
  blpkg begin xorg-server-21.1.24
  ( cd "$d" && ninja -C build install && mkdir -pv /etc/X11/xorg.conf.d ) || die "xorg-server install"
  blpkg end xorg-server-21.1.24
  rm -rf "$d" && /sbin/ldconfig
fi

fetch https://www.freedesktop.org/software/libevdev/libevdev-1.13.6.tar.xz
meson_pkg libevdev-1.13.6 libevdev-1.13.6.tar.xz -D documentation=disabled -D tests=disabled

fetch https://bitmath.org/code/mtdev/mtdev-1.1.7.tar.bz2
conf_pkg mtdev-1.1.7 mtdev-1.1.7.tar.bz2 --disable-static

fetch https://gitlab.freedesktop.org/libinput/libinput/-/archive/1.31.3/libinput-1.31.3.tar.gz
if ! installed libinput-1.31.3; then
  step "libinput-1.31.3"
  d=$(extract libinput-1.31.3.tar.gz)
  ( cd "$d" && meson setup build \
      --prefix="$XORG_PREFIX" --buildtype=release \
      -D documentation=false -D tests=false -D libwacom=false \
      -D debug-gui=false -D udev-dir=/usr/lib/udev \
    && ninja -C build ) || die libinput
  blpkg begin libinput-1.31.3
  ( cd "$d" && ninja -C build install ) || die "libinput install"
  blpkg end libinput-1.31.3
  rm -rf "$d" && /sbin/ldconfig
fi

fetch https://www.x.org/pub/individual/driver/xf86-input-libinput-1.5.0.tar.xz
conf_pkg xf86-input-libinput-1.5.0 xf86-input-libinput-1.5.0.tar.xz

fetch https://www.x.org/pub/individual/app/twm-1.0.13.1.tar.xz
if ! installed twm-1.0.13.1; then
  step "twm-1.0.13.1"
  d=$(extract twm-1.0.13.1.tar.xz)
  ( cd "$d" && sed -i -e '/^rcdir =/s,^\(rcdir = \).*,\1/etc/X11/app-defaults,' src/Makefile.in \
      && ./configure $XORG_CONFIG && make ) || die twm
  blpkg begin twm-1.0.13.1
  ( cd "$d" && make install ) || die "twm install"
  blpkg end twm-1.0.13.1
  rm -rf "$d"
fi

fetch https://www.x.org/pub/individual/app/xclock-1.2.1.tar.xz
conf_pkg xclock-1.2.1 xclock-1.2.1.tar.xz

fetch https://invisible-mirror.net/archives/xterm/xterm-411.tgz
if ! installed xterm-411; then
  step "xterm-411"
  d=$(extract xterm-411.tgz)
  ( cd "$d"
    sed -i '/v0/{n;s/new:/new:kb=^?:/}' termcap
    printf '\tkbs=\\177,\n' >> terminfo
    TERMINFO=/usr/share/terminfo ./configure $XORG_CONFIG --with-app-defaults=/etc/X11/app-defaults
    make ) || die xterm
  blpkg begin xterm-411
  ( cd "$d" && make install && mkdir -pv /usr/share/applications \
      && cp -v *.desktop /usr/share/applications/ ) || die "xterm install"
  blpkg end xterm-411
  rm -rf "$d"
  cat >> /etc/X11/app-defaults/XTerm <<'EOF'
*VT100*locale: true
*VT100*faceName: Monospace
*VT100*faceSize: 10
*backarrowKeyIsErase: true
*ptyInitialErase: true
EOF
fi

fetch https://www.x.org/pub/individual/app/xinit-1.4.4.tar.xz
conf_pkg xinit-1.4.4 xinit-1.4.4.tar.xz --with-xinitdir=/etc/X11/app-defaults

# terminus: PCF для X + PSF для консоли
fetch https://sourceforge.net/projects/terminus-font/files/terminus-font-4.49/terminus-font-4.49.1.tar.gz
if ! installed terminus-font; then
  step "terminus-font-4.49.1 (PCF+PSF)"
  d=$(extract terminus-font-4.49.1.tar.gz)
  ( cd "$d" && ./configure --prefix=/usr \
      --x11dir=/usr/share/fonts/misc \
      --psfdir=/usr/share/kbd/consolefonts \
      --otbdir=/usr/share/fonts/terminus \
    && make pcf psf otb ) || die terminus
  blpkg begin terminus-font
  ( cd "$d" && make install-pcf install-psf install-otb ) || die "terminus install"
  blpkg end terminus-font
  rm -rf "$d" && /sbin/ldconfig
fi
fc-cache -f 2>/dev/null || true

step "ГОТОВО — Xorg-стек собран"
blpkg list
