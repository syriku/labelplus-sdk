# labelplus-sdk

用 Zig 实现的 LabelPlus 项目读写与编辑库。公共接口以 [labelplus_sdk.h](include/labelplus_sdk.h) 为准。
头文件基于 Rust 版 `1c04895`，包含 11 个 C 入口和 10 个 COM 风格接口。C 可用 `lpVtbl` 或头文件宏，
C++ 可直接调用虚方法。创建对象无需注册 COM 服务器。

## 构建

使用 Zig 0.17.1。构建依赖 [zig-com-sdk](https://github.com/syriku/zig-com-sdk)，
[build.zig.zon](build.zig.zon) 固定了提交和内容哈希。第一次构建需要取得该依赖。
有对应版本的本地源码时，可先运行 `zig fetch <本地目录>` 填充缓存。

```sh
zig build -Doptimize=ReleaseFast
zig build test
```

在 Windows 上面向 MSVC 构建 x64 版本可运行以下命令。目标架构也可换成 `x86` 或 `aarch64`。

```powershell
zig build -Dtarget=x86_64-windows-msvc -Doptimize=ReleaseFast
```

默认安装目录为 `zig-out`。头文件在 `include`，许可证在 `share/labelplus_sdk`。

| 平台 | 动态库 | 静态库 |
| --- | --- | --- |
| Windows | `bin/labelplus_sdk.dll` 与 `lib/labelplus_sdk.dll.lib` | `lib/labelplus_sdk.lib` |
| Linux | `lib/liblabelplus_sdk.so` | `lib/liblabelplus_sdk.a` |
| macOS | `lib/liblabelplus_sdk.dylib` | `lib/liblabelplus_sdk.a` |

Windows 动态链接时定义 `LP_SDK_SHARED` 并链接导入库。静态链接时不定义该宏，
MSVC 下链接 `labelplus_sdk.lib`、`kernel32.lib` 和 `ntdll.lib`。库使用平台 C 运行库分配和释放内存。
Win32 使用 `LP_CALL` 指定的 `__stdcall`，DLL 导出名保持为无修饰的 `lp_*` 名称。

## 项目格式

| 入口前缀 | 项目 JSON | TXT 导出规则 |
| --- | --- | --- |
| `lp_project_` | schema 1，省略版本时默认 1 | 已确认的标记使用校对文本，其余使用译文 |
| `lp_proofread_project_` | schema 2，保存项目名称、翻译层、校对层及来源关系 | 校对模式下导出未删除的校对标记，其余时间导出翻译层 |

两个入口均可导入 LabelPlus TXT。TXT 使用从 1 开始的类别编号和四位小数坐标。
完整编辑状态应保存在对应版本的 JSON 中。跨版本加载 JSON 返回 `LP_E_FORMAT`。

增强项目通过 `ILpProofreadProject` 末尾新增的 `get_name` 和 `set_name` 读写项目名称。
名称由调用方决定，保存在 schema 2 的顶层 `name` 字符串中。新建项目、导入 TXT 或加载缺少该字段的旧项目时，
名称默认为空字符串。TXT 不包含项目名称。普通项目和共用的 `ILpProjectBase` 保持原有 ABI。

增强项目调用 `enable_proofread_mode` 后，已有翻译句柄仍可读取，写入返回
`LP_E_PROOFREAD_MODE_ACTIVE`。重复启用会保留现有校对结果。有翻译来源的校对标记可删除和恢复，
新增校对标记删除后会从列表移除。

## 所有权与调用约定

- `LpStrSlice` 使用 UTF-8，长度按字节计算，允许内嵌零字节。长度为零时指针可为空。
- 每个成功返回的接口指针都持有一份引用，包括 `QueryInterface` 的结果。使用完后调用一次 `Release`。
  将指针交给另一个独立持有者时，应先调用 `AddRef`。
- `ILpString` 拥有不可变字节。通过 `as_ptr` 或 `as_bytes` 取得的视图只在该字符串存活时有效。
- 项目、页面和标记可分别释放。已取得的子对象在被移出列表后依然可用。校对来源按对象关联，保存时才转为索引。
- 同一项目的状态变更和快照受同一把锁保护。生成快照后会释放锁，再写磁盘。
- 普通项目的 `ILpProjectBase` 有独立虚表，请通过 `QueryInterface` 获取。增强项目直接继承该接口。

[纯 C 测试](tests/abi.c) 和 [C++ 示例](tests/cpp.cpp) 展示了接口查询、编辑和释放顺序。
迁移范围为原生库及头文件，Rust crate 接口和 Apple 平台封装的构建流程由各自的调用方管理。

## 验证

`zig build test` 运行 Zig 单元测试和使用公共头文件链接动态库的 C、C++ 测试。
只检查原生调用可运行 `zig build test-abi`。测试覆盖分配失败回滚、对象移除后的引用、并发编辑、
两版项目往返和错误码。

要与原版逐字节比较，可给 [compare.py](tests/compare.py) 传入同架构的两个动态库路径。
脚本使用 Python 3.9+ 标准库，比较返回码、TXT 和 JSON，并让两个库交叉读取导出文件。
比较 schema 2 时，脚本会在原版的预期输出中补上默认的空名称。
`--wide` 会加入随机坐标和舍入边界用例。

```powershell
python tests/compare.py --wide ..\labelplus-sdk\target\release\labelplus_sdk.dll zig-out\bin\labelplus_sdk.dll
```

## 许可证

项目使用 [BSD 2-Clause](LICENSE)。依赖许可见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。
