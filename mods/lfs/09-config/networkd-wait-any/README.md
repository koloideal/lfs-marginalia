← [все моды](../../../README.md#сводная-таблица-модов)

# networkd-wait-any — boot не «degraded» из-за медленного второго линка

`systemd-networkd-wait-online.service` по умолчанию ждёт, пока **все**
управляемые networkd интерфейсы не станут online. На машине с Ethernet и
WiFi это значит: wlan ещё ассоциируется и ждёт DHCP, а wait-online уже
упал по таймауту — boot помечается `degraded`, хотя сеть фактически есть.

Drop-in переводит сервис в режим `--any`: сеть считается online, когда
поднялся хотя бы один линк — обычно проводной успевает за секунды.

| | |
|---|---|
| **Этап** | глава 9, настройка сети — или на уже установленной системе |
| **Где** | chroot; файл ложится в `/etc/systemd/system/` — работает и на живой системе |
| **Проверено** | LFS 13.1 systemd, ThinkPad X200s (enp0s25 + wlp3s0) |
| **Требования** | `systemd-networkd` + `systemd-networkd-wait-online.service` enabled; systemd с опцией `--any` (v247+) |
| **Риск** | низкий: в худшем случае юнит завершится раньше, чем поднимется нужный линк — то, что реально ждёт сети (монтирования по сети и т.п.), может стартовать рано |
| **Откат** | удалить drop-in и `systemctl daemon-reload` |

## Применение

1. Положить drop-in — в chroot к `/sources` или сразу на целевой системе:

   ```bash
   install -D -m 644 wait-any.conf \
     /etc/systemd/system/systemd-networkd-wait-online.service.d/wait-any.conf
   ```

2. Применить без перезагрузки:

   ```bash
   systemctl daemon-reload
   systemctl restart systemd-networkd-wait-online.service
   ```

   В chroot достаточно первого пункта — сервис подхватит drop-in
   на следующем boot.

## Проверка

```bash
systemctl is-system-running          # running, не degraded
systemctl cat systemd-networkd-wait-online.service | grep any   # drop-in подхвачен
```

## Заметки

- Альтернатива для конкретного линка: `RequiredForOnline=no` в секции
  `[Link]` файла `*.network` — тогда линк не учитывается в проверке
  вообще. `--any` мягче: wifi остаётся «нужной» сетью, просто её задержка
  не блокирует переход в online, если проводной линк уже жив.
- Если сеть бывает **только** по WiFi — оставьте дефолт: `--any` не
  изменит поведение при одном линке, но и вреда не будет.
- Таймаут по умолчанию 90 секунд регулируется `--timeout=` в том же
  drop-in при необходимости.
