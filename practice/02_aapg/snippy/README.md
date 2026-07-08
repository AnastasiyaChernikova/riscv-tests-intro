# Использование llvm-snippy вместо AAPG

## Краткое содержание

В этом разделе описан запуск тестовой программы, сгенерированной `llvm-snippy`, в окружении практического занятия `02_aapg`.

Общая идея остается такой же, как в основном flow с AAPG:

1. сгенерировать случайную RISC-V программу;
2. получить ELF-образ для запуска на эталонной модели Spike;
3. получить raw binary для загрузки в RTL testbench;
4. запустить программу на Spike и на RTL-модели MIRISCV;
5. сравнить трассы выполнения.

Отличие от AAPG состоит в том, что AAPG генерирует полноценный bare-metal тест, а `llvm-snippy` в этом flow генерирует функцию `SnippyFunction`. Поэтому вокруг нее добавляется небольшая ассемблерная обертка.

## Общая схема

Финальная программа имеет следующий вид:

```text
_start @ 0x80000000
    set sp = __stack_top
    call SnippyFunction
    write 1 to tohost @ 0x80100000
    loop forever
```

RTL testbench считает тест завершенным, когда видит запись значения `1` по адресу `0x80100000`. Поэтому символ `tohost` в финальном ELF должен находиться ровно по этому адресу.

Для запуска используются два файла, полученные из одного финального образа:

```text
out/linked.elf  -> для Spike
out/program.bin -> для RTL testbench
```

Важно запускать Spike именно на `out/linked.elf`, а не на промежуточном `out/snippy.elf`. В `out/linked.elf` уже есть стартовая обертка, вызов `SnippyFunction`, запись в `tohost` и финальный memory layout.

## Используемые файлы

В директории `build/snippy` используются следующие пользовательские файлы:

```text
crt_snippy.S
snippy.yaml
snippy_miriscv.ld
```

Смотреть содержимое нужно в этих файлах:

* `crt_snippy.S` — минимальная ассемблерная обертка: `_start`, установка `sp`, вызов `SnippyFunction`, запись в `tohost`;
* `snippy.yaml` — конфигурация `llvm-snippy`: секции, ISA, `entry-point`, `last-instr`, histogram;
* `snippy_miriscv.ld` — linker script для финальной линковки wrapper-кода и ELF, сгенерированного Snippy.

После запуска `llvm-snippy` в директории `out` появляются:

```text
out/snippy.elf
out/snippy.elf.ld
```

После финальной линковки и экспорта в той же директории `out` появляются:

```text
out/linked.elf
out/program.bin
```

Примерная структура директории:

```text
practice/02_aapg/
├── snippy/
│   ├── crt_snippy.S
│   ├── snippy.yaml
│   ├── snippy_miriscv.ld
│   └── out/
│       ├── snippy.elf
│       ├── snippy.elf.ld
│       ├── linked.elf
│       └── program.bin
```

## Ассемблерная обертка

Ассемблерная обертка находится в файле:

```text
build/snippy/crt_snippy.S
```

Она делает только минимально необходимые действия:

* определяет точку входа `_start`;
* устанавливает `sp` в значение символа `__stack_top`;
* вызывает `SnippyFunction`;
* после возврата записывает `1` в `tohost`;
* уходит в бесконечный цикл.

В обертке не должно быть CSR-инструкций, `ecall`, `ebreak`, настройки `mtvec`, чтения `mhartid` и другой machine-mode инициализации. В рамках этой практики MIRISCV не должен исполнять CSR-инструкции.

## Конфигурация Snippy

Конфигурация генератора находится в файле:

```text
build/snippy/snippy.yaml
```

В этом файле задаются:

* секция кода Snippy;
* секция данных Snippy;
* секция стека;
* ISA: `rv32im`;
* имя генерируемой функции: `SnippyFunction`;
* последняя инструкция: `RET`;
* histogram инструкций.

Критичные настройки:

```text
entry-point: SnippyFunction
last-instr: RET
```

`entry-point` должен совпадать с именем функции, которую вызывает wrapper из `crt_snippy.S`.

`last-instr: RET` нужен для того, чтобы после выполнения сгенерированного теста управление вернулось в `crt_snippy.S`, где выполняется запись в `tohost`. Если Snippy завершит тест через `EBREAK`, testbench не увидит штатное завершение.

Текущий layout из `snippy.yaml`:

```text
text  : 0x80001000..0x80081000
stack : 0x80081000..0x80087000
data  : 0x80091000..0x80097000
```

Адрес `0x80000000` оставлен для `_start` из `crt_snippy.S`.

Адрес `0x80100000` оставлен для `tohost`.

## Linker script

Linker script для финальной линковки находится в файле:

```text
build/snippy/snippy_miriscv.ld
```

Он описывает только то, что относится к wrapper-коду:

* `ENTRY(_start)`;
* размещение `.text.init` с `_start` по адресу `0x80000000`;
* символ `__stack_top`;
* размещение `.tohost` по адресу `0x80100000`.

Все секции, которые относятся к коду и данным Snippy, подключаются через linker script, сгенерированный самим Snippy. В файле `snippy_miriscv.ld` должна быть строка:

```ld
INCLUDE ./out/snippy.elf.ld
```

Подключаемый файл:

```text
out/snippy.elf.ld
```

Этот файл не нужно писать вручную. Он создается при запуске `llvm-snippy` и затем переименовывается в фиксированное имя `out/snippy.elf.ld`, чтобы `snippy_miriscv.ld` мог стабильно подключать его через `INCLUDE ./out/snippy.elf.ld`.

## Подготовка директории

Команды ниже предполагают, что работа идет из директории:

```bash
cd riscv-tests-intro/practice/02_aapg/build
```

Создадим директорию для Snippy:

```bash
mkdir -p snippy/out
```

Перейдем в нее:

```bash
cd snippy
```

В этой директории должны лежать:

```text
crt_snippy.S
snippy.yaml
snippy_miriscv.ld
```

## Генерация тестовой программы

Запустим `llvm-snippy`:

```bash
llvm-snippy \
  -o out/snippy.elf \
  snippy.yaml
```

После этого должны появиться:

```text
out/snippy.elf
out/snippy.elf.ld
```

`out/snippy.elf` — ELF файл со сгенерированной функцией `SnippyFunction`.

`out/snippy.elf.ld` — linker script с секциями, которые сгенерировал Snippy. Он имеет фиксированное имя, чтобы его можно было подключать из `snippy_miriscv.ld` как `INCLUDE ./out/snippy.elf.ld`.

## Финальная линковка

Теперь нужно слинковать:

* `crt_snippy.S`;
* `out/snippy.elf`;
* `snippy_miriscv.ld`;
* `out/snippy.elf.ld`, который подключается из `snippy_miriscv.ld`.

Команда:

```bash
riscv32-unknown-elf-gcc \
  -march=rv32im \
  -mabi=ilp32 \
  -nostdlib \
  -nostartfiles \
  -static \
  -mno-relax \
  -Wl,--no-relax \
  -T snippy_miriscv.ld \
  crt_snippy.S \
  out/snippy.elf \
  -o out/linked.elf
```

Опции `-nostdlib` и `-nostartfiles` нужны потому, что программа является bare-metal тестом. Стандартная библиотека и стандартный startup code здесь не используются.

Опции `-mno-relax` и `-Wl,--no-relax` делают линковку более предсказуемой и согласуются с использованием `.option norelax` в `crt_snippy.S`.

## Проверка расположения символов

После линковки проверим адреса важных символов:

```bash
riscv32-unknown-elf-nm \
  -n out/linked.elf | grep -E "_start|SnippyFunction|__stack_top|tohost|fromhost"
```

Ожидаемый результат:

```text
80000000 T _start
80000010 t write_tohost
80001000 T SnippyFunction
80087000 A __stack_top
80100000 D tohost
80100040 D fromhost
```

Критично проверить, что:

* `_start` находится по адресу `0x80000000`;
* `SnippyFunction` находится в области кода Snippy;
* `__stack_top` совпадает с верхней границей stack-region;
* `tohost` находится ровно по адресу `0x80100000`.

Если `tohost` находится по другому адресу, RTL testbench не сможет определить завершение программы.

## Экспорт в binary

RTL testbench загружает не ELF, а raw binary. Поэтому после финальной линковки необходимо экспортировать `out/linked.elf` в `out/program.bin`.

```bash
riscv32-unknown-elf-objcopy \
  -O binary \
  out/linked.elf \
  out/program.bin
```

Именно этот файл передается testbench через аргумент `+bin`.

## Запуск эталонной модели Spike

Вернемся в директорию `build`:

```bash
cd ..
```

Создадим директорию для Spike-лога:

```bash
mkdir -p out/spike
```

Запустим Spike на финальном ELF:

```bash
spike \
  --isa=rv32im_zicsr \
  -l out/linked.elf \
  &> ../out/spike/iss_log.log
```

Здесь используется именно `out/linked.elf`, а не `out/snippy.elf`.

`out/snippy.elf` содержит только сгенерированную Snippy часть. В нем нет полноценной точки входа `_start`, нет записи в `tohost` и нет финального memory layout, который используется RTL testbench.

## Запуск RTL-симуляции

Если RTL testbench уже был собран по инструкции практического занятия 02, можно сразу запускать симуляцию из директории `build`:

```bash
../out/verilator/Vmiriscv_tb_top \
  +bin=out/program.bin \
  +timeout_in_cycles=100000 \
  +ibex_tracer_file_base=../out/verilator/rtl_log \
  rtl_log \
  +dump=../out/verilator/run.vcd \
  +signature_addr=80100000 \
  &> ../out/verilator/run.log
```

Адрес, по которому testbench ожидает запись значения `1`.

Запись в `tohost` выполняется в `crt_snippy.S` после возврата из `SnippyFunction`.

## Полная последовательность команд

Минимальная последовательность команд, если RTL testbench уже собран:

```bash
cd riscv-tests-intro/practice/02_aapg/build

mkdir -p snippy/out
cd snippy

llvm-snippy \
  -o out/snippy.elf \
  snippy.yaml

riscv32-unknown-elf-gcc \
  -march=rv32im \
  -mabi=ilp32 \
  -nostdlib \
  -nostartfiles \
  -static \
  -mno-relax \
  -Wl,--no-relax \
  -T snippy_miriscv.ld \
  crt_snippy.S \
  out/snippy.elf \
  -o out/linked.elf

riscv32-unknown-elf-nm \
  -n out/linked.elf | grep -E "_start|SnippyFunction|__stack_top|tohost|fromhost"

riscv32-unknown-elf-objcopy \
  -O binary \
  out/linked.elf \
  out/program.bin

spike \
  --isa=rv32im_zicsr \
  -l =out/linked.elf \
  &> ../out/spike/iss_log.log

../out/verilator/Vmiriscv_tb_top \
  +bin=out/program.bin \
  +timeout_in_cycles=100000 \
  +ibex_tracer_file_base=../out/verilator/rtl_log \
  rtl_log \
  +dump=../out/verilator/run.vcd \
  +signature_addr=80100000 \
  &> ../out/verilator/run.log
```