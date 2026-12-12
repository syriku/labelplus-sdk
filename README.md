# labelplus-sdk

`labelplus-sdk` 是基于 Rust 实现的跨平台 LabelPlus 项目读写与编辑核心库，对外提供两层原生绑定：

- **C / C++（Windows / Linux / macOS 通用）**：通过单头文件 [`include/labelplus_sdk.h`](include/labelplus_sdk.h) 暴露 COM 风格（`IUnknown` / `HRESULT` / UTF-8 `LpStrSlice`）ABI，同时支持 C++ 虚接口与纯 C `lpVtbl` 投影。
- **Swift / Objective-C（macOS 专用）**：通过 [`macos/`](macos/) 下的 Swift Package 与 XCFramework 构建脚本提供符合 Apple 平台惯例的 ARC / `NSError` / `Sendable` 封装（`LPProject`、`LPPage`、`LPLabel`、`LPError`）。

## 目录结构

```text
labelplus-sdk/
├── Cargo.toml                 # Rust 核心库配置（cdylib / staticlib / rlib）
├── Cargo.lock                 # 锁定的依赖版本
├── src/                       # Rust 核心实现与 FFI/COM 导出
├── tests/                     # 集成测试
├── include/
│   └── labelplus_sdk.h        # 跨平台 C / C++ 双投影公共头文件
├── macos/
│   ├── Package.swift          # SwiftPM 包定义（macOS 12+）
│   ├── Sources/LabelPlusSDK/  # Objective-C++ 封装与公共头文件
│   └── scripts/               # macOS XCFramework 构建脚本
├── LICENSE                    # BSD 2-Clause 许可证
└── THIRD_PARTY_LICENSES.md    # 第三方依赖许可证说明
```

---

## 1. 构建核心库（Rust）

### 环境要求

- Rust 工具链（需支持 **Rust Edition 2024**，即 **Rust 1.85+**）

### 构建与测试

```bash
# Release 构建（推荐用于外部集成）
cargo build --release

# Debug 构建
cargo build

# 运行测试
cargo test
```

`cargo build --release` 会在 `target/release/` 下同时产出动态库与静态库：

| 平台 | 动态库 | 导入库（仅 Windows） | 静态库 |
| --- | --- | --- | --- |
| Windows (MSVC) | `labelplus_sdk.dll` | `labelplus_sdk.dll.lib` | `labelplus_sdk.lib` |
| Linux | `liblabelplus_sdk.so` | — | `liblabelplus_sdk.a` |
| macOS | `liblabelplus_sdk.dylib` | — | `liblabelplus_sdk.a` |

---

## 2. C / C++ 集成指南（Windows / Linux / macOS 通用）

### 2.1 头文件与编译宏

将 `include/` 加入头文件搜索路径后引入：

```c
#include "labelplus_sdk.h"
```

需要注意以下编译配置：

1. **C++ / C 双投影切换**：
   - 在 C++ 编译器下，默认展开为继承自 `IUnknown` 的抽象类接口（`ILpProject`、`ILpPage`、`ILpLabel`、`ILpString`），可直接使用 `->` 调用方法。
   - 在 C 编译器下，或 C++ 中在 `#include "labelplus_sdk.h"` **之前** 定义 `#define CINTERFACE`，展开为 `lpVtbl` 结构体并提供 `ILpProject_*` / `ILpPage_*` / `ILpLabel_*` / `ILpString_*` 便捷宏。
2. **Windows 动态链接宏 `LP_SDK_SHARED`**：
   - 在 Windows 上链接 **DLL**（`labelplus_sdk.dll.lib`）时，**必须**定义 `LP_SDK_SHARED`（`/DLP_SDK_SHARED` 或 `-DLP_SDK_SHARED`），使导出函数带上 `__declspec(dllimport)`。
   - 在 Windows 上链接 **静态库**（`labelplus_sdk.lib`），或在 Linux / macOS 上使用动态库/静态库时，**不要**定义 `LP_SDK_SHARED`。
3. **与 Windows 系统头文件共存**：
   - 如需同时包含 `<windows.h>` 或 `<unknwn.h>`，请将其放在 `#include "labelplus_sdk.h"` **之前**。

### 2.2 命令行链接示例

#### Windows（MSVC）

```powershell
# 动态链接（运行时需将 labelplus_sdk.dll 放在可执行文件同目录或 PATH 中）
cl /EHsc /MD /std:c++17 /DLP_SDK_SHARED /Iinclude main.cpp ^
   target\release\labelplus_sdk.dll.lib

# 静态链接
cl /EHsc /MD /std:c++17 /Iinclude main.cpp ^
   target\release\labelplus_sdk.lib ^
   kernel32.lib ntdll.lib userenv.lib ws2_32.lib dbghelp.lib synchronization.lib
```

#### Linux（GCC / Clang）

```bash
# 动态链接
g++ -std=c++17 -Iinclude main.cpp \
    -Ltarget/release -llabelplus_sdk \
    -Wl,-rpath,'$ORIGIN' -o app

# 静态链接
g++ -std=c++17 -Iinclude main.cpp \
    target/release/liblabelplus_sdk.a \
    -lpthread -ldl -lm -o app
```

#### macOS（Clang）

```bash
# 动态链接
clang++ -std=c++17 -Iinclude main.cpp \
    -Ltarget/release -llabelplus_sdk \
    -Wl,-rpath,@executable_path -o app

# 静态链接
clang++ -std=c++17 -Iinclude main.cpp \
    target/release/liblabelplus_sdk.a -o app
```

> **提示**：不同平台或 Rust 版本在静态链接时所需的系统库可能略有差异，可在目标平台上运行以下命令查看精确列表：
> ```bash
> cargo rustc --lib --release -- --print native-static-libs
> ```

### 2.3 CMake 配置示例

以动态链接为例（假设 `LABELPLUS_SDK_DIR` 指向本仓库根目录）：

```cmake
set(LABELPLUS_SDK_DIR "${CMAKE_SOURCE_DIR}/third_party/labelplus-sdk")

add_library(labelplus_sdk SHARED IMPORTED GLOBAL)
set_target_properties(labelplus_sdk PROPERTIES
    INTERFACE_INCLUDE_DIRECTORIES "${LABELPLUS_SDK_DIR}/include"
)

if(WIN32)
    set_target_properties(labelplus_sdk PROPERTIES
        IMPORTED_LOCATION "${LABELPLUS_SDK_DIR}/target/release/labelplus_sdk.dll"
        IMPORTED_IMPLIB   "${LABELPLUS_SDK_DIR}/target/release/labelplus_sdk.dll.lib"
        INTERFACE_COMPILE_DEFINITIONS "LP_SDK_SHARED"
    )
elseif(APPLE)
    set_target_properties(labelplus_sdk PROPERTIES
        IMPORTED_LOCATION "${LABELPLUS_SDK_DIR}/target/release/liblabelplus_sdk.dylib"
    )
else()
    set_target_properties(labelplus_sdk PROPERTIES
        IMPORTED_LOCATION "${LABELPLUS_SDK_DIR}/target/release/liblabelplus_sdk.so"
    )
endif()

target_link_libraries(my_app PRIVATE labelplus_sdk)
```

如果改为静态链接，将 `SHARED` 改为 `STATIC`、移除 `LP_SDK_SHARED` 与 `IMPORTED_IMPLIB`，将 `IMPORTED_LOCATION` 指向 `labelplus_sdk.lib` / `liblabelplus_sdk.a`，并在 `INTERFACE_LINK_LIBRARIES` 中补齐对应平台的系统库即可。

### 2.4 C++ 最小示例

```cpp
#include <cstdio>
#include <cstring>
#include <string>
#include "labelplus_sdk.h"

static LpStrSlice to_slice(const char *s) {
    return LpStrSlice{ reinterpret_cast<const uint8_t *>(s), std::strlen(s) };
}

int main() {
    ILpProject *project = nullptr;
    if (FAILED(lp_project_create(&project))) {
        return 1;
    }

    ILpPage *page = nullptr;
    if (SUCCEEDED(project->add_page(to_slice("01.jpg"), &page))) {
        ILpLabel *label = nullptr;
        if (SUCCEEDED(page->add_label(0.25, 0.5, 0, to_slice("Hello"), &label))) {
            label->Release();
        }
        page->Release();
    }

    ILpString *exported = nullptr;
    if (SUCCEEDED(project->export_lp_text(&exported))) {
        const uint8_t *ptr = nullptr;
        size_t len = 0;
        if (SUCCEEDED(exported->as_bytes(&ptr, &len))) {
            std::string text(reinterpret_cast<const char *>(ptr), len);
            std::printf("%s\n", text.c_str());
        }
        exported->Release();
    }

    project->Release();
    return 0;
}
```

### 2.5 纯 C 最小示例

```c
#include <stdio.h>
#include <string.h>
#include "labelplus_sdk.h"

static LpStrSlice to_slice(const char *s) {
    LpStrSlice slice;
    slice.ptr = (const uint8_t *)s;
    slice.len = strlen(s);
    return slice;
}

int main(void) {
    ILpProject *project = NULL;
    if (FAILED(lp_project_create(&project))) {
        return 1;
    }

    ILpPage *page = NULL;
    if (SUCCEEDED(ILpProject_add_page(project, to_slice("01.jpg"), &page))) {
        ILpLabel *label = NULL;
        if (SUCCEEDED(ILpPage_add_label(page, 0.25, 0.5, 0, to_slice("Hello"), &label))) {
            ILpLabel_Release(label);
        }
        ILpPage_Release(page);
    }

    ILpString *exported = NULL;
    if (SUCCEEDED(ILpProject_export_lp_text(project, &exported))) {
        const uint8_t *ptr = NULL;
        size_t len = 0;
        if (SUCCEEDED(ILpString_as_bytes(exported, &ptr, &len))) {
            printf("%.*s\n", (int)len, (const char *)ptr);
        }
        ILpString_Release(exported);
    }

    ILpProject_Release(project);
    return 0;
}
```

### 2.6 ABI 与生命周期约定

- **字符串编码**：所有传入的 `LpStrSlice` 均须为有效 UTF-8 字节序列，按 `len` 界定长度，不要求以 `'\0'` 结尾；返回的 `ILpString` 同样为 UTF-8 字节视图（需通过 `byte_len` / `as_ptr` / `as_bytes` 读取）。
- **引用计数管理**：所有通过输出参数返回的 `ILpProject*`、`ILpPage*`、`ILpLabel*`、`ILpString*` 均遵循 COM 引用计数语义，调用方负责在不再使用时调用 `Release()`（C++ 中建议配合 RAII 智能指针包装）。
- **错误处理**：所有可失败接口返回 `HRESULT`，使用 `SUCCEEDED(hr)` / `FAILED(hr)` 判断结果。除标准错误码（`S_OK`、`E_INVALIDARG`、`E_BOUNDS`、`E_NOT_FOUND`、`E_POINTER`、`E_FAIL`、`E_NOINTERFACE`）外，SDK 定义了：
  - `LP_E_FORMAT`（`0x80041001`）：LabelPlus 文本或 JSON 格式非法
  - `LP_E_IO`（`0x80041002`）：文件读写 I/O 错误

### 2.7 校对项目名称

通过 `lp_proofread_project_create` 创建的校对项目可在翻译和校对模式下读写名称。
C++ 使用 `ILpProofreadProject::get_name` 和 `set_name`，C 使用
`ILpProofreadProject_get_name` 和 `ILpProofreadProject_set_name`。
名称保留空白和内嵌零字节，传入空字符串即可清空。改名不会影响之前取得的 `ILpString`。

名称保存在 schema 2 JSON 的顶层 `name` 字符串中。新建项目、导入 TXT 或读取缺少该字段的旧版
schema 2 项目时，名称默认为空字符串。TXT 和 schema 1 JSON 均不保存项目名称。

这两个方法追加在 `ILpProofreadProject` 虚表末尾，IID 沿用原值。
调用新方法时需配套更新运行库。普通项目 `ILpProject` 和共用接口 `ILpProjectBase` 的 ABI 保持不变。

---

## 3. Swift / Objective-C 集成指南（macOS 专用）

macOS 封装层位于 [`macos/`](macos/)，将底层 COM 接口包装为原生 Foundation 对象（`LPProject`、`LPPage`、`LPLabel`），支持 ARC 自动内存管理、标准 `NSError` 桥接和 Swift `Sendable`。

### 环境要求

- **macOS 12.0+**
- **Xcode / Command Line Tools**（Swift 5.9+，`xcodebuild`、`lipo`、`clang++`）
- **Rust 工具链**（Rust 1.85+）
  - 构建通用二进制（Apple Silicon + Intel）时需提前安装双架构 target：
    ```bash
    rustup target add aarch64-apple-darwin x86_64-apple-darwin
    ```

### 3.1 方式一：通过 Swift Package Manager 集成（推荐）

[`macos/Package.swift`](macos/Package.swift) 对外暴露两个产品：

- `LabelPlusSDK`（默认静态库产品）
- `LabelPlusSDKDynamic`（动态库产品）

#### 步骤 1：构建底层 Rust XCFramework

```bash
# 方式 A：构建通用架构（arm64 + x86_64）
./macos/scripts/build-rust-xcframework.sh

# 方式 B：仅构建当前本机架构（开发调试更快）
./macos/scripts/build-rust-xcframework.sh --host-only
```

脚本会生成 `macos/Artifacts/LabelPlusSDKCore.xcframework`。当该目录存在时，`macos/Package.swift` 会自动以 `.binaryTarget` 方式链接它（不使用 `unsafeFlags`，兼容作为依赖被其他 SwiftPM 包引用）。

> **开发期快捷回退**：如果尚未生成 `LabelPlusSDKCore.xcframework`，仅执行 `cargo build --release`（或 `cargo build`）后，`Package.swift` 会自动回退查找 `target/release/liblabelplus_sdk.a`（其次 `target/debug/`，也可通过环境变量 `LABELPLUS_SDK_LIB_DIR` 指定目录）。注意回退分支依赖 SwiftPM 的 `unsafeFlags`，因此对外作为包依赖使用时请先生成 `LabelPlusSDKCore.xcframework`。

#### 步骤 2：添加到 SwiftPM 或 Xcode 工程

- **在 `Package.swift` 中引入本地路径 / Submodule**：
  ```swift
  dependencies: [
      .package(path: "third_party/labelplus-sdk/macos"),
  ],
  targets: [
      .executableTarget(
          name: "MyMacApp",
          dependencies: [
              // SwiftPM 按本地路径末级目录名识别 package 名称（此处为 "macos"）
              .product(name: "LabelPlusSDK", package: "macos"),
          ]
      ),
  ]
  ```
- **在 Xcode 工程中引入**：选择 **File → Add Package Dependencies... → Add Local...**，选中 `labelplus-sdk/macos` 目录，并勾选 `LabelPlusSDK`（或 `LabelPlusSDKDynamic`）。

### 3.2 方式二：构建独立 `LabelPlusSDK.xcframework`

如果希望直接将预编译动态框架嵌入 Xcode 工程（适用于纯 Objective-C / Swift 应用或 CI 产物分发）：

```bash
# 构建通用架构 LabelPlusSDK.xcframework（若核心库不存在会自动先构建）
./macos/scripts/build-macos-framework.sh

# 可选参数：
# --host-only  仅构建当前本机架构
# --skip-rust  复用已有的 macos/Artifacts/LabelPlusSDKCore.xcframework
```

产物输出在 `macos/Artifacts/LabelPlusSDK.xcframework`。在 Xcode 中将其拖入目标的 **General → Frameworks, Libraries, and Embedded Content**，并将 Embed 模式设为 **Embed & Sign**。

### 3.3 Swift 使用示例

校对项目使用 `LPProofreadProject`，可通过 `project.name` 读取名称，调用 `try project.setName("第一卷")` 修改名称。
下例展示普通项目的编辑流程。

```swift
import Foundation
import LabelPlusSDK

do {
    let project = LPProject()
    try project.setComment("Sample project")

    let page = try project.addPage(named: "01.jpg")
    let label = try page.addLabel(x: 0.25, y: 0.5, categoryIndex: 0, translation: "Hello")
    try label.setProofreadText("Hello (proofread)")
    try label.setProofreadConfirmed(true)

    let lpText = try project.exportLPText()
    print(lpText)

    // 从文件导入 / 保存 JSON
    // let imported = try LPProject(lpFileAtPath: "/path/to/translation.txt")
    // try imported.saveJSONFile(toPath: "/path/to/project.lpproj.json")
} catch let error as LPError {
    let hresult = error.errorUserInfo[LPErrorHResultKey] as? Int32
    print("LabelPlusSDK error: \(error.code.rawValue), HRESULT: \(String(describing: hresult))")
} catch {
    print("Unexpected error: \(error)")
}
```

### 3.4 Objective-C 使用示例

```objc
#import <Foundation/Foundation.h>
#import <LabelPlusSDK/LabelPlusSDK.h>

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSError *error = nil;
        LPProject *project = [[LPProject alloc] init];
        [project setComment:@"Sample project" error:&error];

        LPPage *page = [project addPageWithName:@"01.jpg" error:&error];
        if (!page) {
            NSLog(@"Failed to add page: %@ (HRESULT=%@)",
                  error.localizedDescription,
                  error.userInfo[LPErrorHResultKey]);
            return 1;
        }

        LPLabel *label = [page addLabelWithX:0.25
                                           y:0.5
                               categoryIndex:0
                                 translation:@"Hello"
                                       error:&error];
        if (label) {
            [label setProofreadText:@"Hello (proofread)" error:&error];
            [label setProofreadConfirmed:YES error:&error];
        }

        NSString *lpText = [project exportLPTextAndReturnError:&error];
        if (lpText) {
            NSLog(@"%@", lpText);
        }
    }
    return 0;
}
```

> **说明**：macOS 封装层内部自动维护底层 COM 对象的 `AddRef` / `Release`，Swift 与 Objective-C（ARC）调用方无需手动释放；所有失败错误统一通过 `LPErrorDomain`（`LPErrorCode` 枚举）返回，并在 `userInfo[LPErrorHResultKey]` 中附带原始 `HRESULT`。

---

## 4. 许可证

- 本项目基于 **BSD 2-Clause License** 发布，详见 [`LICENSE`](LICENSE)。
- 第三方开源依赖清单及完整许可证文本见 [`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md)。以二进制形式分发本库产物时，请一并附带该声明文件。
