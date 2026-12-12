← [все моды](../../../README.md#сводная-таблица-модов)

# userland — пользовательский слой поверх Xorg (dwm/st/gruvbox)

`build-userland.sh` собирает «настольный» слой: оконный менеджер `dwm`
и терминал `st` с конфигами в gruvbox на Terminus, `dmenu`, `slock`,
просмотр/скриншоты (`feh`, `scrot` через `imlib2`), консольные утилиты
(`tmux`, `htop`, `fzf`, `ranger`, `neofetch`) и звук (`alsa-lib` +
`alsa-utils` для Fn-клавиш громкости). Каждый пакет — под `blpkg`.

Пакеты ставятся в `/usr/local` — визуально отделяют слой от `/usr`
(система + книжный BLFS). Конфиги suckless лежат в `configs/` и
копируются поверх `config.def.h` до сборки — это и есть «тема мода».

| | |
|---|---|
| **Этап** | после мода `24-xorg/xorg-stack` — на готовый X-сервер |
| **Где** | chroot внутри `lfs.img` |
| **Проверено** | BLFS 13.1, образ `lfs.img`; dwm+st подняты в QEMU (скриншот через `scrot`) |
| **Требования** | `blpkg`, `xorg-stack`; для slock — юзеры `nobody`/`nogroup` (есть в LFS) |
| **Риск** | низкий: все пакеты маленькие, скачиваний ~50 МБ; `slock` получает `chmod u+s` (читает `/etc/shadow`, PAM в системе нет) |
| **Откат** | `blpkg remove <пакет> --yes` |

## Применение

1. Смонтировать образ (`tools/lfs-chroot mount /home/lfs-build/lfs.img`),
   проверить DNS (`/etc/resolv.conf` с реальным nameserver).

2. Положить скрипт и конфиги в образ:

   ```bash
   sudo install -D -m755 mods/blfs/beyond/userland/build-userland.sh \
     /mnt/lfs/sources/blfs/build-userland.sh
   sudo cp -r mods/blfs/beyond/userland/configs \
     /mnt/lfs/sources/blfs/userland-configs
   ```

3. Запустить:

   ```bash
   sudo chroot /mnt/lfs bash -lc \
     'nohup bash /sources/blfs/build-userland.sh > /sources/blfs/userland.log 2>&1 &'
   tail -f /mnt/lfs/sources/blfs/userland.log
   ```

4. Применить конфиги профиля (`profiles/<машина>/blfs/`): `xinitrc` →
   `~/.xinitrc`, `Xresources` → `~/.Xresources`, фрагмент
   `bash_profile.d-startx` → конец `~/.bash_profile`,
   `vconsole.conf` → `/etc/vconsole.conf`.

## Проверка

```bash
command -v dwm st dmenu slock feh scrot tmux htop amixer ranger fzf neofetch
fc-match Terminus          # должен найти грань, не fallback
```

В QEMU (`-device virtio-vga`): `startx` от юзера → dwm с gruvbox-баром,
`Mod+Shift+Enter` → st с Terminus. Скриншот:
`DISPLAY=:0 XAUTHORITY=~/.Xauthority scrot /tmp/desk.png`.

## Заметки

- **st зовёт `c99`** — в LFS его нет, сборка идёт с `CC=cc`.
- **fontconfig режет bitmap-шрифты**: в `conf.d` по умолчанию включён
  `70-no-bitmaps-except-emoji.conf` — без правки Terminus (OTB) в списке
  `fc-list` не появляется и st не найдёт шрифт. Скрипт удаляет
  no-bitmaps-ссылки и включает `70-yes-bitmaps.conf`.
- **slock без PAM** читает `/etc/shadow` → обязателен `chmod u+s`;
  права он сбрасывает на `nobody`/`nogroup` (config.h).
- **`xinitrc` обязан экспортировать `PATH=/usr/local/bin:...`** — окружение
  xinit минимально, без него `exec dwm` не найдёт бинарь.
- **ranger ставится через `pip3`** (пакет `ranger-fm`), fzf — готовый
  бинарник с GitHub Releases (сборка из исходников тянет toolchain Go),
  neofetch — один bash-скрипт.
- **dmenu** в конфиге присутствует только ради `Mod+P` (`dmenu_run`) —
  без него хоткей dwm мёртв.
- Обои: `feh` смотрит на `~/.wallpaper` — кладите файл в профиль или
  домашку пользователя; без него фон заливается `#282828` (gruvbox bg0).
