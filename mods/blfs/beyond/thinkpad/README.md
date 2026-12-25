# thinkpad

Железный слой для ThinkPad: внедревные модули ядра `tp_smapi` +
`thinkpad_ec` + `hdaps` (заряд/пороги батареи, акселерометр), `thinkfan`
(управление вентилятором через `thinkpad_acpi.fan_control=1`), скрипты
яркости `tpc-bright` и статус-бара `dwm-status`, udev-правило на запись
в `intel_backlight` для группы `video`. Всё ставится под `blpkg`,
идемпотентно.

| | |
|---|---|
| Этап | BLFS, after-userland |
| Где выполняется | chroot в образе (root) |
| Проверено | BLFS 13.1, ядро 7.2.10, `lfs.img` |
| Требования | `xorg-stack` + `userland`, `/proc` смонтирован в chroot (иначе падает `objtool` при сборке модулей), тарбол ядра `/sources/linux-7.2.10.tar.xz` |
| Риск | medium — патчит исходник ядра вне-дерева, меняет `grub.cfg` |
| Откат | `blpkg remove tp-smapi-0.45 thinkfan-2.0.0 yaml-cpp-0.8.0 thinkpad-files`; убрать `thinkpad_acpi.fan_control=1` из `grub.cfg` |

## Применение

1. Скопируйте `files/` в образ как `/sources/blfs/thinkpad-files/`,
   а `build-thinkpad.sh` — как `/sources/blfs/build-thinkpad.sh`.
2. В chroot с поднятыми `/proc /sys /dev /dev/pts /dev/shm /run`
   (как делает `tools/lfs-chroot`):

   ```bash
   bash /sources/blfs/build-thinkpad.sh
   ```

Скрипт сам: распакует дерево ядра в `/usr/src/linux-7.2.10` (если нет
`build`-симлинка в `/lib/modules/<kver>/`), соберёт модули и thinkfan,
разложит скрипты/правила/конфиги, допишет `fan_control=1` в grub.cfg.

## Проверка

```bash
modinfo tp_smapi && lsmod | grep tp_smapi      # после загрузки на железе
cat /sys/devices/platform/smapi/BAT0/start_charge_thresh
thinkfan -n -c /etc/thinkfan.yaml               # ручной прогон вентилятора
tpc-bright +                                     # яркость вверх
```

## Заметки

- **tp_smapi 0.45 на ядре ≥6.9**: `strncpy` выпилен из ядра — скрипт
  sed'ом заменяет вызов на `strscpy`. Репозиторий переехал:
  `linux-thinkpad/tp-smapi` → `linux-thinkpad/tp_smapi`, тег
  `tp-smapi/0.45`.
- **objtool падает без /proc**: сборка модулей в «голом» chroot умирает
  с `read_stack_limit: fopen failed` — objtool читает `/proc/self/maps`.
  Нужны смонтированные виртуальные ФС.
- **yaml-cpp 0.8.0**: cmake ≥4.2 требует `-DCMAKE_POLICY_VERSION_MINIMUM=3.5`;
  на GCC 15+ не хватает `uint16_t` — собирается с
  `-DCMAKE_CXX_FLAGS=-include cstdint`.
- **thinkfan 2.0.0 без lm-sensors**: `src/libsensors.cpp` безусловно в
  `SRC_FILES`, а класс объявлен под `#ifdef USE_LM_SENSORS` — скрипт
  вырезает файл из `CMakeLists.txt` при `-DUSE_LM_SENSORS=OFF`. Датчики
  идут через `hwmon` (`thinkpad_acpi`), lm-sensors не нужен.
- `thinkfan.yaml` — профиль под X200s (пороги 45–80°C, датчик
  `thinkpad_acpi/temp1`). Под другую машину — свои температурные ступени
  и пути hwmon.
- `40-backlight.rules` даёт группе `video` запись в
  `intel_backlight/brightness` → `tpc-bright` работает от юзера без sudo.
  На X200s драйвер `intel_backlight` не поднимается (i915 на GMA 4500
  отдаёт подсветку acpi) — устройство называется `acpi_video0`; правило
  матчится по `SUBSYSTEM=="backlight"` без привязки к имени, а
  `tpc-bright` сам находит единственное устройство в sysfs, так что оба
  варианта покрыты. Главное — юзер в группе `video`;
  dwm-клавиши `XF86MonBrightnessUp/Down` уже завязаны на него в
  `userland/configs/dwm-config.h`.
- `dwm-status` — цикл `xsetroot -name` с батареей/сетью/временем;
  запускается из профильного `xinitrc` до `exec dwm`.
