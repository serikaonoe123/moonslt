# MoonSLT

[English](README.en.md)

MoonSLT 是用 MoonBit 编写的 SQLLogicTest 运行器。它读取测试文件，执行 SQL，并比较实际结果与预期结果。根包提供解析和比较功能，可以接入调用方提供的数据库适配器。仓库自带 SQLite 命令行工具，每个测试文件都在独立的内存数据库中运行。

## 快速开始

准备 MoonBit `1.0.0-rc1+3c0520448` 和 C 编译器。

### 从 Mooncakes 安装

下载示例文件 `basic.slt` 到当前目录，然后安装并运行命令行工具。 [示例文件](https://raw.githubusercontent.com/serikaonoe123/moonslt/a3f91bed9a7222c355a5cd47a486afe07d5360bc/examples/basic.slt) · [Mooncakes 发布页](https://mooncakes.io/docs/serikaonoe123/moonslt)

```sh
moon install serikaonoe123/moonslt/cmd/moonslt --bin ./bin
./bin/moonslt basic.slt
```

Windows PowerShell 中用 `.\bin\moonslt.exe basic.slt` 运行。成功时会输出 `basic.slt: 5 records passed`。

### 从源码运行

克隆仓库后，在项目根目录运行 SQLite 示例。

```sh
git clone https://github.com/serikaonoe123/moonslt.git
cd moonslt
moon run cmd/moonslt --target native -- examples/basic.slt
```

示例会运行 5 条测试记录，其中包含对 SQL `NULL` 和空字符串的区分。把示例最后一行的预期计数改成 `2`，就能看到命令输出文件名、查询行号和不匹配的值。退出码 `0` 表示通过，`1` 表示测试格式有误或结果不符，`2` 表示命令或输入错误。

可以传入多个文件或目录批量运行。对于目录，工具会递归查找 `.slt` 和 `.test` 文件。每个文件使用独立的 SQLite 数据库。

```sh
moon run cmd/moonslt --target native -- examples/basic.slt examples/real.slt
moon run cmd/moonslt --target native -- examples/
```

批量运行会继续处理后续输入，最后汇总通过的文件数、失败的文件数和输入错误数。存在输入错误时优先返回 `2`。输入均有效但有测试失败时返回 `1`。`--legacy-sum-overflow-line` 需要指定单个测试文件及其中的查询行号。

从源码运行时，可用 `moon run cmd/moonslt --target native -- --help` 查看帮助。将 `--` 放在文件列表之前，并用引号包住以连字符开头的文件名，例如 `moon run cmd/moonslt --target native -- -- '-case.slt'`。

### JSON 报告

从源码运行时，在文件列表或其他选项前加上 `--format json`，标准输出会收到一份 JSON 报告，退出码与文本模式相同。

```sh
moon run cmd/moonslt --target native -- --format json examples/basic.slt
```

报告的 `schema_version` 为 `1`，`summary` 包含 `passed`、`failed` 和 `input_errors` 三项计数。`files` 中的每一项都包含 `path` 和 `status`。状态为 `passed` 时附有 `records_passed`，为 `failed` 时附有 `line` 和 `message`，为 `input_error` 时附有 `message`。命令行参数无效时，诊断信息会写入标准错误。

MoonDB 示例使用同一个适配器，在 SQLite 和 DuckDB 上运行同一份 DuckDB 上游测试文件。[跨数据库示例](examples/moondb/README.md)

## 在 MoonBit 项目中使用

在现有项目中执行 `moon add serikaonoe123/moonslt`，然后在使用它的包的 `moon.pkg` 中加入 `"serikaonoe123/moonslt" @slt`。调用 `@slt.run` 时，`execute` 用于执行语句，`query` 返回列数及各行的值。即使查询返回零行，也要提供实际列数。

仓库中的最小示例依赖已发布的 `0.1.1`。它用一个仅处理 `SELECT 42` 的回调演示如何返回查询结果，运行后输出 `Adapter verified 1 record`。 [示例代码](examples/registry-adapter/main.mbt)

```sh
moon -C examples/registry-adapter run . --target native
```

## 支持的测试语法

- `statement ok` 要求 SQL 执行成功，`statement error` 要求执行报错。可以在后者的 `----` 块中写出错误消息必须包含的原文，换行也参与匹配。省略错误块或将其留空时，接受任意 SQL 错误。 [DuckDB 错误验证](https://www.duckdb.org/docs/1.4/dev/sqllogictest/result_verification#error-verification)
- 错误块中的 `<REGEX>:` 和 `<!REGEX>:` 分别要求整条错误消息匹配或不匹配正则表达式。点号可匹配换行。表达式采用 MoonBit 语法，例如用 `[[:digit:]]` 匹配数字。 [MoonBit 正则语法](https://mooncakes.io/docs/moonbitlang/core/string)
- 同样的标记也适用于单个查询预期值，包括制表符分隔行中的单个字段。匹配使用按要求排序后转换为文本的单元格值。带同一标签的查询比较实际结果。 [DuckDB 结果验证](https://duckdb.org/docs/2.0/dev/sqllogictest/result_verification#regex)
- `query` 支持整数列 `I`、文本列 `T` 和实数列 `R`。默认在 `----` 之后按行顺序逐个写出值，每个值占一行。
- `I` 列按有符号 64 位整数输出。像 `AVG()` 这样的实数结果向零截断。文本会先跳过开头的 ASCII 空白，再读取可带正负号的十进制整数前缀，没有数字前缀时输出 `0`。两种转换都会把超出范围的值限制在边界值。`NaN` 会触发比较错误。
- `T` 列可以将整数转换为十进制文本，与原版 SQLite 测试集一致。
- `R` 列先把整数转换为 binary64，再统一输出三位小数。恰好位于中点时向远离零的方向舍入。绝对值达到 `1e13` 时，按 SQLite 3.49.1 的 16 位有效数字规则舍入，保留完整的定点输出。 [实数示例](examples/real.slt) · [SQLite printf](https://www.sqlite.org/printf.html)
- 启用 `tab_separated=true` 后，可以逐值换行，也可以每行写一条结果并用制表符分隔字段。某个结果块中出现制表符时，整个块都按后一种格式解析。 [DuckDB 结果布局](https://duckdb.org/docs/lts/dev/sqllogictest/result_verification#row-wise-vs-value-wise-result-ordering)
- 支持 `nosort`、`rowsort` 和 `valuesort`。预期值应按最终比较顺序书写。
- `NULL` 表示 SQL 的空值，`(empty)` 表示空字符串。
- 结果块可以写成 `N values hashing to <md5>`。MoonSLT 统计转换后的值，并按排序后的比较顺序逐值写成 UTF-8 行来计算摘要。`hash-threshold N` 适用于之后的查询，值的数量超过 `N` 时使用摘要，阈值为零时使用逐值结果。文件没有设置阈值时，按各结果块声明的格式比较。

各条记录之间用空行分隔。`skipif <engine>` 或 `onlyif <engine>` 紧贴在记录前面，所有条件都允许运行时才执行。数据库引擎名不区分大小写。SQLite 命令行工具提供 `sqlite`，库调用方可以通过可选参数 `engine` 指定引擎。

指令行支持在空白之后用 `#` 添加行尾注释。SQL 和预期结果中的 `#` 会按原样保留。

可以在查询的排序方式之后添加标签。同一文件中具有相同标签的查询必须得到相同的结果摘要。带标签的查询被跳过时，可以用它声明的预期结果建立摘要。执行到生效的 `halt` 会结束当前文件。命令行统计的是已执行的语句和查询。 [SQLLogicTest 原版实现](https://github.com/gregrahn/sqllogictest/blob/c93ac416f05635ff5cc490009add936d9753d01d/src/sqllogictest.c) · [SQLite 适配器依赖](https://mooncakes.io/docs/moonbit-community/sqlite3)

## 测试与持续集成

```sh
moon test --target native --deny-warn
```

根包的单元测试也可以在 JS 后端运行。项目采用 [MIT 许可证](LICENSE)。

GitHub Actions 在 Windows 和 Linux x64 上检查格式，并运行 Native、JS、Wasm 和 Wasm-GC 测试。CI 还会解开 Mooncakes 候选归档，从解包目录构建原生命令行工具并运行两个 SQLite 示例。本地可以使用 PowerShell 7 和指定的 MoonBit 工具链，在 Git 仓库根目录执行 `pwsh -File scripts/check-package.ps1` 复现归档检查。 [CI 运行记录](https://github.com/serikaonoe123/moonslt/actions/workflows/ci.yml)

CI 还会从 Mooncakes 安装已发布的 `0.1.1`，验证命令行参数行为，并运行两个 SQLite 示例和独立的库调用示例。在仓库根目录运行 `pwsh -File scripts/check-registry.ps1` 可复现。

语料回归会先校验每个测试文件及 DuckDB 发布归档的 SHA-256。在 Git 仓库根目录运行 `moon build cmd/moonslt --target native --release`，再执行 `pwsh -File scripts/check-corpus.ps1` 即可复现。

## 复现原版 SQLite 语料测试

原版 `select1.test` 的 1,031 条记录全部通过，其中包含 909 条 MD5 断言。下列命令下载固定提交中的测试文件。 [测试文件](https://github.com/gregrahn/sqllogictest/blob/c93ac416f05635ff5cc490009add936d9753d01d/test/select1.test) · [语料许可证](https://github.com/gregrahn/sqllogictest/blob/c93ac416f05635ff5cc490009add936d9753d01d/COPYRIGHT.md) · [MoonBit MD5 依赖](https://mooncakes.io/docs/gmlewis/md5)

```powershell
New-Item -ItemType Directory -Path _build -Force | Out-Null
curl.exe --fail --location --output _build/original-select1.test https://raw.githubusercontent.com/gregrahn/sqllogictest/c93ac416f05635ff5cc490009add936d9753d01d/test/select1.test
Get-FileHash -Algorithm SHA256 -LiteralPath _build/original-select1.test
moon run cmd/moonslt --target native -- _build/original-select1.test
```

文件的 SHA-256 为 `e93b83d64d06f78aee0e690455b6c604e86ad9a339f77d927a782cefb6b0e1d5`。

同一 SQLite 命令通过了 `select1.test` 至 `select5.test` 共 10,706 条记录，其中 `select3.test` 包含 3,320 条带标签的查询。`REPLACE` 和 `DROP VIEW` 两份语法验证用例也已通过，覆盖条件控制的 `halt` 和多条查询共享标签。 [SELECT 用例](https://github.com/gregrahn/sqllogictest/tree/c93ac416f05635ff5cc490009add936d9753d01d/test) · [语法验证用例](https://github.com/gregrahn/sqllogictest/tree/c93ac416f05635ff5cc490009add936d9753d01d/test/evidence)

CI 在 Windows 和 Linux 上运行同一提交中的 `in2.test`、`slt_good_4.test`、`slt_good_13.test` 和 `slt_good_129.test`，覆盖指令行尾注释，共检查 5,069 条记录。`REPLACE` 和 `DROP VIEW` 用例也纳入了这项回归。 [原版语料](https://github.com/gregrahn/sqllogictest/tree/c93ac416f05635ff5cc490009add936d9753d01d/test)

原版聚合用例第 480 行的 `SUM()` 会溢出，用例却预期得到空结果。原版 SQLite 运行器在 `sqlite3_step()` 返回错误时停止收集行。MoonSLT 默认报告 `integer overflow`。 [聚合用例](https://github.com/gregrahn/sqllogictest/blob/c93ac416f05635ff5cc490009add936d9753d01d/test/evidence/slt_lang_aggfunc.test) · [原版 SQLite 运行器](https://github.com/gregrahn/sqllogictest/blob/c93ac416f05635ff5cc490009add936d9753d01d/src/slt_sqlite.c)

如需按原来的预期验证文件中全部 80 条记录，可以用下列命令指定受影响的 `query R` 头部行号，直接运行原版文件。

```powershell
New-Item -ItemType Directory -Path _build -Force | Out-Null
curl.exe --fail --location --output _build/original-slt_lang_aggfunc.test https://raw.githubusercontent.com/gregrahn/sqllogictest/c93ac416f05635ff5cc490009add936d9753d01d/test/evidence/slt_lang_aggfunc.test
Get-FileHash -Algorithm SHA256 -LiteralPath _build/original-slt_lang_aggfunc.test
moon run cmd/moonslt --target native -- --legacy-sum-overflow-line 480 _build/original-slt_lang_aggfunc.test
```

文件的 SHA-256 为 `2a9d602e33c76766cba21d2f9a0e6ffda286f76445950ab187b544276c37abc9`。兼容选项仅适用于对普通表列执行 `SELECT SUM(column) FROM table`、预期为内联空 `R` 结果，且 SQLite 在返回任何行之前报告 `integer overflow` 的情形。其他查询错误仍会导致测试失败。
