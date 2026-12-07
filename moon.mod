// Learn more about moon.mod configuration:
// https://docs.moonbitlang.com/en/latest/toolchain/moon/module.html
//
// To add a dependency, run this command in your terminal:
//   moon add moonbitlang/x
//
// Or manually declare it in `import`, for example:
// import {
//   "moonbitlang/x@0.4.6",
// }

name = "WangYF0829/mooncomplex"

version = "0.1.0"

readme = "README.mbt.md"

repository = "https://github.com/WangYF0829/mooncomplex"

license = "Apache-2.0"

keywords = [
  "complexity",
  "cyclomatic",
  "metrics",
  "lint",
  "static-analysis",
  "code-quality",
]

// 库本身是纯计算，wasm / native / js 都能跑。
// 设为 native 是因为 CLI 需要文件系统（moonbitlang/x/fs），native 后端最完整。

preferred_target = "native"

description = "Cyclomatic complexity analyzer for MoonBit source code. Counts decision points per function with a breakdown by kind, for use as a CI quality gate."

import {
  "moonbitlang/parser@0.4.10",
  "moonbitlang/x@0.5.10",
}
