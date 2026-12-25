# 在 SQLite 和 DuckDB 上运行同一份测试

[English](README.en.md)

示例通过 MoonDB 的 `Driver` 接口接入 MoonSLT，可以切换 MoonDB 提供的 SQLite 和 DuckDB 驱动。固定版本的 DuckDB 上游用例覆盖建表、插入，以及返回两列并指定别名的 `UNION ALL` 查询。两个驱动均在 Windows 上跑通了原版用例。 [MoonDB](https://github.com/moonbitstack/moondb) · [上游用例](https://github.com/duckdb/duckdb/blob/08e34c447bae34eaee3723cac61f2878b6bdf787/test/sql/setops/test_union_subquery.test) · [上游 MIT 许可证](https://github.com/duckdb/duckdb/blob/08e34c447bae34eaee3723cac61f2878b6bdf787/LICENSE)

准备 MoonBit `1.0.0-rc1+3c0520448` 和 C 编译器，在 Git 仓库根目录通过 PowerShell 运行下列命令。先从 DuckDB v1.5.4 的官方 Windows x64 归档解出 `duckdb.dll`，将环境变量 `MOONDUCKDB_LIBRARY` 设为 DLL 的路径。 [DuckDB v1.5.4 下载](https://github.com/duckdb/duckdb/releases/tag/v1.5.4)

```powershell
curl.exe --fail --location --output upstream-union-subquery.test https://raw.githubusercontent.com/duckdb/duckdb/08e34c447bae34eaee3723cac61f2878b6bdf787/test/sql/setops/test_union_subquery.test
Get-FileHash -Algorithm SHA256 -LiteralPath upstream-union-subquery.test
$fixture = (Resolve-Path -LiteralPath upstream-union-subquery.test).Path
moon update
moon -C examples/moondb run . --target native -- sqlite $fixture
moon -C examples/moondb run . --target native -- duckdb $fixture
```

测试文件的 SHA-256 为 `b0fb534e15034e89eadf47077bc79f3490ff6940ef694753e6b8cff34ebbd3e8`。两个运行命令应各报告 3 条记录通过。如需验证失败路径，可以复制测试文件，将最后一行预期结果的第二列从 `2` 改成 `3`，再把副本传给命令。两个命令都会以状态码 `1` 退出，并指出 SQL 记录和不匹配的值。

MoonDB 的 CI 已经构建原生 SQLite 驱动，也会在原生 DuckDB 任务中下载共享库。如果要试接入 MoonDB，可以把这份用例与现有的驱动接口测试一起运行。 [MoonDB CI](https://github.com/moonbitstack/moondb/blob/master/.github/workflows/ci.yml)

这个示例覆盖返回至少一行的整数和文本结果。MoonDB 的 `Driver.query` 把列名放在每条结果行上，零行结果因此缺少列元数据，示例适配器在这种情况下会明确报错。MoonSLT 自带的 SQLite 命令行工具从预编译语句读取列元数据，支持零行结果。

## 验证 DuckDB 错误消息

上游的建表用例使用 `statement error` 检查报错，其中既有空的错误块，也有指定字面文本的错误块。DuckDB v1.5.4 上 4 条记录全部通过。 [上游建表用例](https://github.com/duckdb/duckdb/blob/08e34c447bae34eaee3723cac61f2878b6bdf787/test/sql/catalog/test_incorrect_table_creation.test)

```powershell
New-Item -ItemType Directory -Path _build -Force | Out-Null
curl.exe --fail --location --output _build/upstream-duckdb-incorrect-table-creation.test https://raw.githubusercontent.com/duckdb/duckdb/08e34c447bae34eaee3723cac61f2878b6bdf787/test/sql/catalog/test_incorrect_table_creation.test
Get-FileHash -Algorithm SHA256 -LiteralPath _build/upstream-duckdb-incorrect-table-creation.test
$fixture = (Resolve-Path -LiteralPath _build/upstream-duckdb-incorrect-table-creation.test).Path
moon -C examples/moondb run . --target native -- duckdb $fixture
```

测试文件的 SHA-256 为 `a32cde6683a61d0e19cdc3605c1e15108000231907e3e6865716b53efa4e349d`。

同一提交中的目录错误用例同时覆盖字面文本和正则表达式错误块，在 DuckDB v1.5.4 上 20 条记录全部通过。把上面的下载路径替换为 `test/sql/catalog/test_catalog_errors.test` 即可复现。该文件的 SHA-256 为 `6665ffdd5fb9bf558895a8c50bbf974eaeb027e607b24682d2d29006a6ca270d`。 [上游目录错误用例](https://github.com/duckdb/duckdb/blob/08e34c447bae34eaee3723cac61f2878b6bdf787/test/sql/catalog/test_catalog_errors.test)

## 验证 DuckDB 查询计划

使用 `--duckdb-results` 时，列数由查询头指定。适配器把标量值转换为文本来比较，DuckDB 的 `EXPLAIN` 输出也按两列文本处理。浮点值采用 MoonBit 的十进制字符串转换。在 DuckDB v1.5.4 上，上游过滤条件上提测试无需修改即可通过全部 22 条记录。 [DuckDB 结果验证](https://duckdb.org/docs/lts/dev/sqllogictest/result_verification) · [上游过滤条件上提用例](https://github.com/duckdb/duckdb/blob/08e34c447bae34eaee3723cac61f2878b6bdf787/test/optimizer/pullup_filters.test)

```powershell
New-Item -ItemType Directory -Path _build -Force | Out-Null
curl.exe --fail --location --output _build/upstream-duckdb-pullup-filters.test https://raw.githubusercontent.com/duckdb/duckdb/08e34c447bae34eaee3723cac61f2878b6bdf787/test/optimizer/pullup_filters.test
Get-FileHash -Algorithm SHA256 -LiteralPath _build/upstream-duckdb-pullup-filters.test
$fixture = (Resolve-Path -LiteralPath _build/upstream-duckdb-pullup-filters.test).Path
moon -C examples/moondb run . --target native -- duckdb --duckdb-results $fixture
```

测试文件的 SHA-256 为 `267e92c59df7051f4813564d7f54efe7fe024a00d0b70622a6845170bc16bbce`。

## 零行结果兼容性实验

MoonDB 的本地补丁增加了 `Driver.query_result`。SQLite 和 DuckDB 驱动在取得查询行的同一次执行中保留列名。MoonSLT 使用列名列表的长度校验查询头中的列数。

已核查 MoonDB `0.5.0`、moonsqlite `0.5.0` 和 moonduckdb `0.2.0` 的发布包。公开的 `query` 和 `query_stream` 接口仍通过结果行返回列名，因此零行查询缺少可供校验的列数。 [MoonDB 接口](https://mooncakes.io/docs/moonbitstack/moondb)

在 Windows 上，打过补丁的两个驱动都通过了未修改的 DuckDB 空表用例。把 `query I` 改成 `query II` 后，两个驱动都报告第 8 行预期两列但实际只有一列。前面的 UNION 用例也仍然通过。实验使用 MoonDB 的本地提交 `3d8599e`，上面的可运行示例仍使用已发布的依赖版本。 [空表用例](https://github.com/duckdb/duckdb/blob/08e34c447bae34eaee3723cac61f2878b6bdf787/test/sql/select/test_select_empty_table.test)
