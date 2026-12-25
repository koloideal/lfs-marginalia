# lfs-marginalia — записи на полях Linux From Scratch

Сборник модификаций, патчей и машинных профилей для книг семейства
[*LFS](https://www.linuxfromscratch.org/) — записи на полях книги:
то, чего в ней нет, но что хочется иметь в собранной системе.
Оформлено так, чтобы любой, кто идёт по книге, мог взять нужное себе:
сразу видно, на каком этапе применяется модификация, где она выполняется
и подходит ли под конкретную систему.

## Что такое LFS

**Linux From Scratch** — не дистрибутив, а книга-инструкция: полноценная
Linux-система собирается вручную из исходников, от кросс-компилятора и glibc
до ядра и загрузчика. На выходе — система без единого чужого бинарника
и полное понимание того, как она устроена изнутри. Поверх базовой системы
продолжается **BLFS** (Beyond LFS): Xorg, демоны, DE и всё остальное.

Процесс по главам книги:

| Главы | Что происходит |
|---|---|
| 1–4 | подготовка хоста: проверка зависимостей, разметка диска, скачивание исходников |
| 5–6 | сборка кросс-тулчейна и временных инструментов |
| 7 | вход в chroot — дальнейшая работа идёт «внутри» будущей системы |
| 8 | сборка базовой системы: ~90 пакетов, от GCC до systemd |
| 9 | конфигурация: fstab, сеть, часы, locale |
| 10 | ядро и загрузчик — система становится загружаемой |
| 11 | финал, штамп версии, первый реальный boot |

Основные ссылки:

- **Книга LFS** (stable, systemd и sysvinit редакции): https://www.linuxfromscratch.org/lfs/read.html
- Онлайн-версия stable-systemd: https://www.linuxfromscratch.org/lfs/view/stable-systemd/
- Скачать книгу и пакеты: https://www.linuxfromscratch.org/lfs/downloads.html
- **BLFS — Beyond LFS**: https://www.linuxfromscratch.org/blfs/
- **LFS Hints**: https://www.linuxfromscratch.org/hints/ — коллекция заметок о модификациях; этот репозиторий по сути тот же жанр
- **ALFS**: https://www.linuxfromscratch.org/alfs/ — автоматизированная сборка LFS
- Wiki сообщества: https://wiki.linuxfromscratch.org/

## Что в этом репозитории

Сборка LFS **13.1 (systemd-редакция)** выполнялась на хосте Arch Linux —
внутри raw-образа диска, под [ThinkPad X200s](profiles/thinkpad-x200s/)
(Core 2 Duo/Penryn, i915, BIOS).
Проверка образа — в QEMU, заливка на целевую машину — через `zstd | ssh | dd`.

Точные проверенные версии зафиксированы в `versions.env`. При других версиях
книги или ядра модификация может всё равно подойти: см. карточку мода
и прогоните `patch --dry-run` до применения.

## Моды и профили — главное различие репозитория

Содержимое делится на два типа, и путать их нельзя:

| | **Мод** (`mods/`) | **Профиль** (`profiles/`) |
|---|---|---|
| Что это | законченная модификация: патч, скрипт, рецепт | набор конфигов одной конкретной машины |
| Что с ним делать | применять по инструкции из README — как есть | использовать как референс — значения подставляются свои |
| Признак | содержит только переносимое | значения существуют только на конкретном железе/разметке: PARTUUID, разрешение панели, имя ядра |

Простой тест: если в файле есть хоть одно значение, которое на другой
машине будет другим (PARTUUID, `gfxpayload`, разметка, UEFI vs BIOS) —
это профиль. Если применяется буквально — это мод.

## Сводная таблица модов

<!-- Сгенерировано tools/gen-mod-table.py из mod.yaml — не править вручную -->

| Мод | Книга | Этап | Где | Требования | Риск |
|---|---|---|---|---|---|
| [blpkg](mods/blfs/02-pkgmgmt/blpkg/) | blfs | глава 2, Package Management — до первого BLFS-пакета | chroot | root; базовая система LFS (bash, coreutils, findutils) | низкий |
| [xorg-stack](mods/blfs/24-xorg/xorg-stack/) | blfs | глава 24, X Window System — после blpkg, до WM/терминала | chroot | blpkg; meson/ninja/pip в образе; DNS в chroot; ~600МБ скачиваний | средний |
| [thinkpad](mods/blfs/beyond/thinkpad/) | blfs | после beyond/userland — на живой X200s перед первым загрузочным прогоном | chroot | xorg-stack + userland, дерево ядра для внешних модулей, /proc в chroot | средний |
| [userland](mods/blfs/beyond/userland/) | blfs | после 24-xorg/xorg-stack — настольный софт до первого startx | chroot | blpkg, xorg-stack; nobody/nogroup для slock; ~50МБ скачиваний | низкий |
| [mkimg](mods/lfs/02-host/mkimg/) | lfs | 2 — подготовка хоста: раздел и ФС под сборку в образе | host | sfdisk, losetup, udevadm, mkswap, mkfs.ext4; sudo | средний |
| [lfs-chroot](mods/lfs/07-chroot/lfs-chroot/) | lfs | 7.4 и далее при каждом входе | host | сборка в raw-образе через loop; bash, util-linux, udevadm, sudo | низкий |
| [gmp-target-cpu](mods/lfs/08-base/gmp-target-cpu/) | lfs | 8 — пакет gmp в базовой системе, или постфактум на готовой | chroot | исходники gmp в /sources; GCC <15 не нужен -std=gnu17 | низкий |
| [etc-profile-path](mods/lfs/09-config/etc-profile-path/) | lfs | 9 — настройка системы | chroot или живая система | нет | низкий |
| [networkd-wait-any](mods/lfs/09-config/networkd-wait-any/) | lfs | 9 — настройка сети, или на установленной системе | chroot | systemd-networkd, networkd-wait-online enabled, systemd v247+ | низкий |
| [custom-boot-logo](mods/lfs/10-kernel/custom-boot-logo/) | lfs | 10.4 — сборка ядра | chroot | CONFIG_LOGO=y, CONFIG_LOGO_LINUX_CLUT224=y; python3 — только для генерации | низкий |
| [fbcon-logo-right](mods/lfs/10-kernel/fbcon-logo-right/) | lfs | 10.4 — сборка ядра | chroot | CONFIG_LOGO=y, CONFIG_FRAMEBUFFER_CONSOLE=y, один CONFIG_LOGO_*=y | низкий |
| [deploy-image](mods/lfs/post-install/deploy-image/) | lfs | после сборки — развёртывание и обновления | host | root-доступ по ssh-ключу; zstd на обеих сторонах; sfdisk/partx/resize2fs на таргете | высокий |
| [qemu-check](mods/lfs/post-install/qemu-check/) | lfs | после сборки — проверка образа до деплоя на железо | host | qemu-system-x86_64; ssh-ключ root внутри образа; порт $PORT свободен | низкий |

## Как пользоваться модом

1. Найдите модификацию в таблице выше по этапу, на котором находится сборка.
2. Откройте её `README.md`. Карточка в начале отвечает «подойдёт ли мне»:
   этап, где выполняется, требования, риск, откат.
3. Раздел «Применение» выполняется сверху вниз как есть — шаги идут
   в порядке выполнения, команды можно копировать. Где есть `apply.sh`,
   скрипт сам проверит предусловия и сделает `patch --dry-run` до
   реального применения.

## Структура

```
├── versions.env                # версии, на которых всё проверено
├── AGENTS.md                   # правила для агентов
├── CONTRIBUTING.md             # инструкция для контрибьюторов
├── tools/gen-mod-table.py      # генератор сводной таблицы из mod.yaml
├── mods/
│   ├── _template/              # шаблон нового мода (README + mod.yaml)
│   └── <книга>/<глава>-<тема>/<имя-мода>/
│       └── например: lfs/07-chroot/lfs-chroot/, lfs/10-kernel/…
└── profiles/<имя-машины>/lfs/  # конфиги конкретной машины
```

## Контрибьютинг и лицензия

Правила и процесс — в `CONTRIBUTING.md`.
Лицензия — GPL-2.0 (см. `LICENSE`); патчи на ядро производны от
GPL-кода апстрима и покрыты ею автоматически.
