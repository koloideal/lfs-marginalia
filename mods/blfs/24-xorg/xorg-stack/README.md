← [все моды](../../../README.md#сводная-таблица-модов)

# xorg-stack — сборка X-сервера по BLFS 13.1 одним скриптом

`build-xorg.sh` прогоняет главу 24 книги целиком: от `util-macros` до
`xinit` + `twm`/`xclock`/`xterm` — 118 пакетов. Каждый пакет ставится под
`blpkg`, поэтому вся история ложится манифестами в `/var/lib/blpkg/`.

Скрипт идемпотентен: пакет с готовым манифестом пропускается. При любом
падении (сеть, зависимость, ошибка сборки) исправляете причину и
перезапускаете тот же скрипт — он продолжит с места остановки.

Помимо книжной последовательности в скрипт зашиты отклонения, без которых
стек на чистом LFS не собирается — см. «Заметки».

| | |
|---|---|
| **Этап** | глава 24 BLFS «X Window System Environment» — после модов `blpkg` и базовых утилит, до пользовательского слоя (WM, терминал) |
| **Где** | chroot внутри `lfs.img` на хосте (весь трафик скачиваний и компиляция — в образе) |
| **Проверено** | BLFS 13.1, образ `lfs.img` на хосте Arch (16 потоков); `startx` поднят в QEMU с virtio-vga |
| **Требования** | `blpkg` установлен (мод `02-pkgmgmt/blpkg`); в образе есть meson, ninja, python3+pip; DNS в chroot (`/etc/resolv.conf` с реальным nameserver — stub resolved не работает) |
| **Риск** | средний: ~600 МБ скачиваний с x.org/freedesktop/sourceforge, flaky-сети рвут соединения — лечится перезапуском; при разборе падений не монтировать образ дважды (см. «Заметки») |
| **Откат** | `blpkg remove <пакет> --yes` по манифестам; точечно — удалить `/var/lib/blpkg/*.files` |

## Применение

1. Смонтировать образ и поднять chroot-окружение:

   ```bash
   # с хоста, из корня репозитория — см. tools/lfs-chroot
   sudo tools/lfs-chroot mount /home/lfs-build/lfs.img
   ```

2. Проверить DNS внутри образа (одна строка, один раз на сессию сборки):

   ```bash
   echo 'nameserver <ip-роутера>' | sudo tee /mnt/lfs/etc/resolv.conf
   ```

3. Положить скрипт в образ и запустить в фоне:

   ```bash
   sudo install -D -m755 mods/blfs/24-xorg/xorg-stack/build-xorg.sh \
     /mnt/lfs/sources/blfs/build-xorg.sh
   sudo chroot /mnt/lfs bash -lc \
     'nohup bash /sources/blfs/build-xorg.sh >> /sources/blfs/run.log 2>&1 &'
   ```

4. Наблюдать с хоста:

   ```bash
   tail -f /mnt/lfs/sources/blfs/run.log
   ls /mnt/lfs/var/lib/blpkg/*.files | wc -l   # цель — 118
   ```

5. При `FAIL` — смотреть хвост `run.log`, чинить, перезапускать шаг 3.
   Финал — строка `ГОТОВО — Xorg-стек собран` и вывод `blpkg list`.

## Проверка

Smoke-тест в QEMU (см. мод `post-install/qemu-check`, только добавить
`-device virtio-vga` — в ядре `CONFIG_DRM_VIRTIO_GPU=y`):

```bash
# внутри гостя по ssh:
startx &                                   # twm + xclock + 3×xterm
DISPLAY=:0 xdpyinfo | grep dimensions      # 1280x800 pixels
ls /usr/lib/xorg/modules/drivers/          # modesetting_drv.so
ls /usr/lib/dri/                           # crocus_dri.so, swrast_dri.so
```

В QEMU glamor падает на llvmpipe и GLX уходит в swrast — это норма.
На целевом железе (i915, GMA 4500) GL поднимет `crocus`.

## Заметки

Отклонения от книги, зашитые в скрипт:

- **Mesa требует LLVM**: `gallium-drivers=crocus` → `mesa_clc` → clang +
  SPIRV-LLVM-Translator + SPIRV-Tools/Headers + libxml2. Сборка LLVM
  (cmake + ~30 мин компиляции) включена в скрипт до Mesa. Заодно включён
  `llvmpipe` — софтверный GL для запуска в QEMU и чужом железе.
  `xf86-video-intel` не нужен: i915 даёт KMS, работает modesetting-DDX.
- **bdftopcf**: из бандла `app-7` в BLFS 13.1 его убрали, но
  `font-misc-misc` (шрифт `fixed`, без него X-сервер не стартует) его
  требует — собирается отдельным пакетом до шрифтов.
- **xorg-server**: без libtirpc обязателен `-D secure-rpc=false`.
  `-D suid_wrapper=true` — иначе `startx` от обычного юзера не поднимет
  сервер (PAM в LFS нет, logind-сессии на tty-логине не создаётся).
- **Группа `input` — обязательна**: по той же причине отсутствия
  logind-сессии ACL на `/dev/input/event*` не выставляются — устройства
  остаются `root:input` с 0660, и Xorg от юзера не может их открыть
  (`Permission denied` в логе, клавиатура и мышь в X мертвы). Лечится
  добавлением юзера в группу input: `usermod -aG input kolo` — вступает
  в силу со следующего логина. На десктопных дистрибутивах это делает
  systemd-logind, здесь — руками.
- **terminus-font и kbd ищут шрифты в разных местах**: kbd
  (`setfont`/`systemd-vconsole-setup`) смотрит в `/usr/share/consolefonts/`,
  а terminus-font ставит свои PSF в `/usr/share/kbd/consolefonts/` — юнит
  vconsole-setup падает с `Can't open file ter-u16n`, система уходит в
  `degraded`. Лечится ссылками:
  `for f in /usr/share/kbd/consolefonts/ter-*.psf.gz; do ln -sf "$f" /usr/share/consolefonts/; done`
- **libinput**: обязательны `-D debug-gui=false -D tests=false
  -D libwacom=false -D udev-dir=/usr/lib/udev`, иначе meson тянет GTK3.
- **luit** собирается до `xterm` — xterm без него не собирается.
- **xkeyboard-config**: перед `meson setup` старый каталог
  `$XORG_PREFIX/share/X11/xkb` надо удалить — иначе инсталлятор
  ругается на существующие файлы.
- **bundle()**: при рестарте бандлы `lib-7`/`app-7`/`font-7` не
  перекачиваются целиком — по одному файлу с проверкой наличия;
  `wget -i- -c -B` на 30+ файлов разом рвался на flaky-сети.
- **Двойное монтирование**: если сборку убили, перед перезапуском
  проверить `findmnt /mnt/lfs` и `losetup -a` — повторный `losetup` на
  примонтированный образ + mount поверх даёт две ext4 на одних блоках
  и расхождение page cache (проверено `e2fsck` — структура цела,
  съезжают счётчики блоков, лечится).
- **Итоговые размеры**: ~118 манифестов; на хосте с 16 потоками —
  около полутора часов, бо́льшая часть — LLVM + Mesa.
