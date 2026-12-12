# Целевой стек ThinkPad X200s

Принятые решения по BLFS-слою (сессия 2026-12-12). Роль машины —
**шоукей/учебная**: довести до красивого минимального GUI. Сборка — в
образе через `lfs-chroot` на хосте, проверка `qemu-check`, заливка
`deploy-image`.

## Стек

| Слой | Выбор | Почему |
|---|---|---|
| Трекинг пакетов | `blpkg` — find-снапшот до/после `make install`, манифесты в `/var/lib/blpkg/` | первый BLFS-мод; ставится до всего остального |
| Графика | **Xorg, modesetting-DDX** (без xf86-video-intel) | KMS i915 в ядре, DDX-драйвер не нужен |
| Mesa | **crocus**-gallium, без llvmpipe/vulkan | GMA 4500 = gen4.5; classic-драйвер из Mesa выпилен, crocus покрывает gen4–7 |
| WM | **dwm** (suckless) | минимум зависимостей: X11+Xft+Xinerama; bar встроенный |
| Терминал | **st** (suckless) | те же зависимости, config.h |
| Тема | **Gruvbox** | config.h для dwm/st |
| Обои | feh (+imlib2, BLFS ch.25) | без композитора, без отдельной панели — dwm bar достаточно |
| Вход | tty-логин → `startx` вручную | DM не ставим |
| Лок | slock | suckless-локер, 3 зависимости |
| Клавиатура | setxkbmap `us,ru`, toggle | конфиг в профиль |
| Шрифт | **Terminus** | битмап, чёткий на 1280×800; и в консоль, и в st |
| Файл-менеджер | ranger | python3 уже в системе |
| CLI-набор | tmux, htop, fzf, neofetch, scrot | шоукей-набор |
| Браузер | нет | — |
| Аудио | alsa-utils | нужен для клавиш громкости (Intel HDA) |
| ThinkPad-железо | thinkfan, tp_smapi+hdaps, Fn-клавиши | отдельные моды |

## Порядок сборки

Фазы строго по зависимостям; внутри фазы — порядок книги.

1. **Инфраструктура**: `blpkg` (с этого момента всё логируется),
   pciutils, usbutils — диагностика.
2. **Xorg core** (BLFS ch. 24): util-macros → xorgproto → libXau →
   libXdmcp → xcb-proto → libxcb → Xorg Libraries → libxcvt → xcb-util →
   XCB Utilities → **Mesa-26.1.7 (crocus)** → xbitmaps → Xorg
   Applications → Xorg Fonts + terminus → XKeyboardConfig → libevdev +
   libinput → Xorg-Server → Xorg Input Drivers → xinit → тест
   `startx`→twm.
3. **Пользовательский слой**: dwm (config.h gruvbox), st (config.h
   gruvbox), feh (+imlib2), slock, terminus-шрифты, setxkbmap-конфиг,
   tmux/htop/fzf/ranger/neofetch/scrot.
4. **Железо**: thinkfan, tp_smapi (out-of-tree модуль ядра), alsa-utils,
   Fn-клавиши (acpi-events), dwm bar-скрипт (батарея/время/сеть).
5. **Полировка**: xinitrc/.bash_profile-флоу, обои, neofetch-карточка,
   qemu-check + deploy, скриншот в репозиторий.

## Что станет модами / файлами профиля

- **Моды** (`mods/blfs/`, NN = глава BLFS 13.1):
  `02-pkgmgmt/blpkg`, `03-postlfs/console-terminus`, `24-xorg/mesa-crocus`
  (нештатные флаги сборки), `beyond/dwm-gruvbox`, `beyond/st-gruvbox`,
  `beyond/thinkpad-hotkeys`, `beyond/tp-smapi`, `beyond/thinkfan`.
- **Профиль** (`profiles/thinkpad-x200s/blfs/`):
  `xinitrc`, `.bash_profile` (startx-флоу), `Xresources` (gruvbox для
  st/dwm), `setxkbmap`-файл, обои (png), thinkfan.conf (пороги под этот
  CPU), список установленных пакетов (заменит этот README по мере сборки).
