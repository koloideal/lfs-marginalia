# Профиль ThinkPad X200s — слой BLFS

Два состояния, которые важно не путать:

- **`manifests/`** — точный инвентарь BLFS-слоя внутри `lfs.img` на хосте:
  118 манифестов `blpkg` (`<имя>.files` — список путей пакета, `<имя>.meta`
  — когда записан). Это будущее состояние машины после деплоя образа.
- **Таблица ниже** — то, что физически стоит на живой машине сейчас
  (инвентаризация от 2026-12-12, собрана по следам в `/sources`, до
  появления `blpkg`). После следующего `deploy.sh` машина придёт к
  состоянию `manifests/`.

План стека — в `stack.md`; сборка Xorg-слоя в образе — мод
`mods/blfs/24-xorg/xorg-stack`.

## Установленные BLFS-пакеты (живая машина, до передеплоя)

Версии — из имён тарболов в `/sources` и вывода бинарей.

| Пакет | Версия | Зачем / заметки |
|---|---|---|
| dbus | 1.16.2 | `dbus.service` работает; нужен logind/systemd-экосистеме |
| expat | 2.9.0 | зависимость dbus |
| inetutils | 2.8 | даёт `ping`, `traceroute` (iputils не ставился) |
| iw | 6.17 | управление wlan (`/usr/sbin/iw`) |
| libnl | 3.12.0 | зависимость wpa_supplicant |
| libtasn1 | 4.21.0 | зависимость p11-kit |
| p11-kit | 0.26.5 | зависимость make-ca |
| make-ca | 1.16.1 | CA-сертификаты в `/etc/ssl/certs` сгенерированы |
| openssh | 10.5p1 | `sshd.service` enabled; единственный вход снаружи |
| sudo | 1.9.17p2 | `kolo` в `wheel` |
| wget | 1.25.0 | загрузка исходников |
| wpa_supplicant | 2.12 | `wpa_supplicant@wlp3s0.service` — поднимает WiFi |
| sqlite | 3.54 (autoconf-3540000) | `sqlite3.pc` установлен; каталог сборки в /sources вычищен |
| blfs-systemd-units | 20251204 | unit-файлы BLFS (в т.ч. `wpa_supplicant@.service`) |
| linux-firmware | только `iwlwifi-5000-5.ucode` | 340K в `/usr/lib/firmware` — выборочно, под железо |

OpenSSL 4.0.3 — пакет из **LFS** (патч `Python-3.14.8-openssl_4-1.patch`
в `/sources` показывает, что он собирался до Python).

## Слой Xorg в lfs.img (118 пакетов, см. manifests/)

Xorg 21.1.24 (modesetting, suid-wrapper), Mesa 26.1.7 (crocus + llvmpipe),
полные бандлы x7lib/x7app/x7font/xcb-utilities, fontconfig, freetype,
libinput-стек, xinit, twm, xterm, terminus (PCF+PSF+OTB), LLVM 22.1.8 +
cmake + SPIRV-цепочка (тянутся Mesa), pciutils/usbutils.

## Не установлено (заметные отсутствия)

На живой машине: `git`, `curl`, `rsync`, `iwd`, Xorg. В образе: `git`,
`curl`, `rsync` — по-прежнему нет; Xorg-стек собран полностью.
Пользовательский слой (dwm, st, feh, slock, ranger, tmux, htop, fzf,
neofetch, scrot, alsa-utils) — следующая фаза, см. `stack.md`.

## Конфиги этого слоя

Пока только документация состояния. Машинно-зависимые BLFS-конфиги
(wpa_supplicant.conf и т.п.) будут лежать здесь же — с содержимым,
которое надо переписывать под свою сеть.

## Заметки

- Дубли тарболов `*.tar.gz.1` в `/sources` — повторные скачивания wget'ом;
  при чистке их можно выкинуть первыми.
- `wpa_supplicant.conf` в репозиторий не кладём — там PSK.
- Манифесты обновлять из образа после каждой сборочной сессии:
  `cp -r /mnt/lfs/var/lib/blpkg/. profiles/thinkpad-x200s/blfs/manifests/`.
