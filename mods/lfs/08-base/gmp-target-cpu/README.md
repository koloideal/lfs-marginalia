← [все моды](../../../README.md#сводная-таблица-модов)

# gmp-target-cpu — сборка gmp под CPU, слабее сборочного хоста

`configure` gmp — единственный в базовой системе, кто самостоятельно
определяет процессор **сборочной машины** и добавляет `-march` под неё.
Собранная на современном хосте (Zen и т.п.) libgmp содержит BMI/AVX
в самом теле C-функций (`blsr` внутри `mpz_out_str` — не в ассемблерных
cpuvec-путях). На старом железе (Core 2 Duo — максимум SSE4.1) любой
бинарник, линкующий gmp, падает с `Illegal instruction` при первом же
вызове — включая `expr`, из-за чего перестают работать configure-скрипты
и startx. Система при этом загружается и «в основном работает» — почти
никто не трогает gmp в рантайме, что делает баг особенно коварным.

| | |
|---|---|
| **Этап** | 8 — сборка базовой системы, пакет gmp; или постфактум на уже собранной системе |
| **Где** | chroot в образе на хосте |
| **Проверено** | LFS 13.1, gmp 6.3.0, хост Ryzen → таргет Core 2 Duo L9300 |
| **Требования** | исходники gmp из `/sources` |
| **Риск** | низкий |
| **Откат** | пересобрать штатно по книге |

## Применение

Две независимые проблемы решаются вместе: CPU-детект (шим `config.guess`)
и GCC ≥15, который в режиме C23 по умолчанию ломает K&R-тесты компилятора
в configure gmp (`too many arguments to function 'g'`) — для этого нужен
`-std=gnu17` в CFLAGS.

```bash
cd /tmp && tar xf /sources/gmp-6.3.0.tar.xz && cd gmp-6.3.0

# 1. config.guess врёт о процессоре: выбираем целевой CPU вместо хоста.
#    Имена — из gmp-шного configfsf/config.guess: core2, coreisbr, atom...
cp config.guess config.guess.orig
printf '#!/bin/sh\necho core2-pc-linux-gnu\n' > config.guess
chmod +x config.guess

# 2. -std=gnu17 обязателен при GCC 15+, иначе тесты компилятора не собираются.
#    -march не нужен: asm-рутины выберет cpu-детект (уже core2),
#    а generic-C код корректен на любом x86-64.
CFLAGS="-O2 -std=gnu17" ./configure --prefix=/usr --enable-cxx --disable-static
make -j"$(nproc)"
make install
```

Тестовые бинарники в configure собранные под core2 исполняются на новом
железе без проблем — «кросс» здесь обратно-совместим.

## Проверка

```bash
objdump -d /usr/lib/libgmp.so.10.5.0 | grep -cE '\s(blsr|blsi|blsmsk|bextr|mulx|shlx|shrx|sarx|bzhi)\s'
# должно быть 0 — нет BMI/AVX-инструкций
expr 40 + 2   # на целевой машине: 42, а не Illegal instruction
```

## mpfr — та же болезнь, вторым эшелоном

mpfr 4.2.2 заразился тем же путём, но механика другая: его configure
**читает `__GMP_CFLAGS` из установленного `gmp.h`** и наследует флаги,
с которыми собирался gmp. Раз gmp был собран с zen-мархом — mpfr получил
450 BMI/AVX-инструкций в plain-C коде. Симптом коварнее: mpfr в рантайме
вообще никто не трогает, кроме cc1/gcc — компилятор падает с
`internal compiler error: Illegal instruction` на любом файле, где есть
свёртка плавающих констант (тривиальный `int main(){}` собирается!).
Лечение — пересборка mpfr **после** исправления gmp: чистый gmp.h уже
несёт `-O2 -std=gnu17`, и configure унаследует правильные флаги сам.
Отличия от рецепта gmp:

- шим должен печатать `x86_64-pc-linux-gnu`, а не core2: у mpfr штатный
  GNU config.sub, который cpu-имён gmp (`core2` и т.п.) не знает —
  configure упадёт с `machine 'core2-pc' not recognized`;
- mpc и isl не страдают — mpc проверен нулём инструкций, это чистый C
  без автодетекта.

## libffi — третья жертва, без самодетекта

libffi тоже собралась с host-инструкциями (41 шт.) — при том, что её
configure CPU сам не ищет. Симптом точечный: сам python работает, но
`import ctypes` падает с SIGILL (rc=132) — тянет libffi. Лечение —
пересборка с явным generic-мархом, полагаться на configure нельзя:

```bash
CFLAGS="-O2 -march=x86-64 -mtune=generic" CXXFLAGS="-O2 -march=x86-64 -mtune=generic" \
  ./configure --prefix=/usr --disable-static --with-gcc-arch=x86-64
```

## Заметки

- **Не оставляйте бэкапы библиотек в `/usr/lib` с «либовым» именем**:
  `libgmp.so.10.5.0.broken` матчится правилами `ldconfig` как кандидат,
  и ссылка `libgmp.so.10` может быть пересоздана на него — проверено,
  ловил на живой системе. Бэкапьте в `/root` или с суффиксом `.bak` после
  точки в не-либовом виде.
- В образе этой репы gmp уже пересобрана таким способом (25.12.2026) —
  повторять не нужно, если не переезжаете на новую версию gmp.
- Признак болезни на машине: `expr 1 + 1` падает с rc=132, а в
  `journalctl`/`dmesg` — `traps: ... invalid opcode in libgmp.so.10`.
- **Не все BMI-инструкции в библиотеках — заражение.** libcrypto, libc,
  libmvec, libzstd содержат их легально: runtime-dispatch (ifunc,
  OPENSSL_ia32cap) выполняет их только на процессорах с поддержкой.
  Критерий — эмпирика: падает или нет. Аудит этой системы (239 .so):
  заражены были ровно gmp, mpfr, libffi — всё остальное честный dispatch.
  Скрипт грубой проверки: objdump -d + grep по мнемоникам
  blsr/blsi/blsmsk/andn/bextr/mulx/shlx/shrx/sarx/bzhi.
- Другие пакеты LFS/BLFS так себя не ведут: почти все используют generic
  `-march=x86-64`, а openssl/libjpeg-turbo имеют честный runtime-dispatch.
