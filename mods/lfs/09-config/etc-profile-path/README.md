← [все моды](../../../README.md#сводная-таблица-модов)

# etc-profile-path — честный PATH и подхват profile.d в /etc/profile

В свежесобранной системе `/etc/profile` может оказаться без двух вещей,
которые в книге подразумеваются: экспорта PATH с `/usr/local/bin` и цикла
подхвата `/etc/profile.d/*.sh`. Симптомы на первый взгляд невинны, но
ядовиты накопительно: login-shell получает урезанный `/usr/sbin:/usr/bin`
(deфолт из systemd/bash), и всё, что ставится в `/usr/local` — suckless,
BLFS-утилиты — «не находится» в интерактивных сессиях. Хуже того,
программы, которые сами зовут другие программы через `sh -c` (пример:
rfxh зовёт fastfetch), падают молча и непонятно, потому что PATH
у процесса зависит от того, как именно его запустили.

| | |
|---|---|
| **Этап** | 9 — настройка системы, до или после первой загрузки |
| **Где** | chroot или живая система |
| **Проверено** | LFS 13.1-systemd на ThinkPad X200s |
| **Требования** | нет |
| **Риск** | низкий: файл `.orig` рядом |
| **Откат** | `cp /etc/profile.orig /etc/profile` |

## Применение

```bash
cp /etc/profile /etc/profile.orig
cat >> /etc/profile <<'EOF'

# PATH: /usr/local первым — пользовательский слой
if [ "$(id -u)" -eq 0 ]; then
  export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
else
  export PATH=/usr/local/bin:/usr/local/sbin:/usr/bin:/usr/sbin:/bin:/sbin
fi

# сценарии /etc/profile.d
for script in /etc/profile.d/*.sh; do
  if [ -r "$script" ]; then
    . "$script"
  fi
done
unset script
EOF
```

## Проверка

```bash
bash -l -c 'echo $PATH'   # должен начинаться с /usr/local
```

## Заметки

- **sudo режет PATH независимо от profile** (env_reset/secure_path) —
  тестировать PATH надо в честной login-сессии, а не через
  `sudo -u user`. Это долгое время маскировало проблему при отладке.
- dwm/st и прочий софт в X был неуязвим к этому дефекту благодаря явному
  `export PATH` в xinitrc — ещё одна причина, почему баг долго жил
  незамеченным: в X всё работало, а в ssh/console-сессиях нет.
- В образе `lfs.img` репы фикс уже применён (25.12.2026).
