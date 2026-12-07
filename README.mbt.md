# mooncomplex

MoonBit 源码**圈复杂度（Cyclomatic Complexity）**分析器。把复杂度纳入 CI 门禁。

```bash
moon add WangYF0829/mooncomplex
```

## 为什么做这个

圈复杂度是业界标准的 CI 质量门禁指标，几乎所有主流语言都有对应工具：

| 语言 | 工具 | 规则 |
|---|---|---|
| JavaScript | ESLint | `complexity` |
| Java | Checkstyle / PMD | `CyclomaticComplexity` |
| C# / 多语言 | SonarQube | 核心指标之一 |
| Rust | clippy | `cognitive_complexity` |
| **MoonBit** | — | **此前空白** |

MoonBit 生态已有两个相关但不同的工具：

| 包 | 做什么 | 与本项目关系 |
|---|---|---|
| [`pocket7878/cog_complex`](https://mooncakes.io/docs/pocket7878/cog_complex@0.1.0) | **认知复杂度**（衡量可读性，嵌套加权） | 互补。其文档明确声明 *"It is not a general complexity analyzer for time complexity, space complexity, or cyclomatic complexity."* |
| `Krinph/mooncloc` | 代码行数 / 注释 / 空行统计 | 互补（行数 vs 复杂度） |

**本项目补的是圈复杂度**——衡量「有多少条独立执行路径」，与认知复杂度是两套不同的度量。

## 计数规则

由 Thomas McCabe 于 1976 年提出，实践上按「决策点 + 1」计算：

| 语法 | 增量 | 说明 |
|---|---:|---|
| 函数入口 | +1 | 基础复杂度 |
| `if` / `else if` | +1 | `else` 本身不加 |
| `guard` | +1 | |
| `while` / `for` / `for-in` | +1 | 每层循环 |
| `match` / `lexscan` 的**每个 case** | +1 | 与认知复杂度不同，case 逐个计数 |
| `catch` 的每个分支 | +1 | |
| `&&` / `\|\|` **逐个** | +1 | `a && b && c` 计 2 |
| **嵌套** | **0** | **不加权** —— 这是与认知复杂度的关键区别 |
| `return` / `raise` / `break` / `continue` | 0 | 跳转不增加路径数 |

### 两个关键特性

**1. 嵌套不加权。** 认知复杂度对嵌套加权（`if` 里套 `if` 分数更高），圈复杂度不加权——它数的是路径数量，不是阅读难度。

```moonbit nocheck
///|
fn nested(x : Int32, y : Int32) -> Int32 {
  if x > 0 {
    if y > 0 {
      1
    } else {
      2
    } // 嵌套
  } else {
    3
  }
}
// 圈复杂度 = 3（基础 1 + 2 个 if），与是否嵌套无关
```

**2. match 逐 case 计数。** 认知复杂度通常给整个 `match` 算 1 分，圈复杂度按 case 逐个算：

```moonbit nocheck
match x {
  1 => 10
  2 => 20
  _ => 30
}
// 圈复杂度 = 4（基础 1 + 3 个 case）
```

## 快速开始

### 作为库使用

```moonbit nocheck
///|
import {
  "WangYF0829/mooncomplex" @lib,
}

///|
fn main {
  let source =
    #|fn process(xs : Array[Int], flag : Bool) -> Int {
    #|  if xs.length() == 0 && flag { return 0 }
    #|  let mut total = 0
    #|  for x in xs { total = total + x }
    #|  match total {
    #|    0 => -1
    #|    1 => 1
    #|    _ => total
    #|  }
    #|}
  let results = @lib.analyze_source(source)
  for r in results {
    println(r.name + ": " + r.complexity.to_string())
    // 决策点明细：定位复杂度来源
    println("  branches=" + r.decisions.branches.to_string())
    println("  loops=" + r.decisions.loops.to_string())
    println("  match_cases=" + r.decisions.match_cases.to_string())
    println("  logical_ops=" + r.decisions.logical_ops.to_string())
  }
  // 输出：process: 7
  //   branches=1 loops=1 match_cases=3 logical_ops=1
}
```

### 作为 CLI 使用

```bash
# 分析当前项目
moon run cmd/main

# 分析指定路径
moon run cmd/main -- src
moon run cmd/main -- src/parser/token.mbt

# 按复杂度降序 + 显示明细
moon run cmd/main -- --sort --verbose .

# CI 门禁：超过 10 则失败
moon run cmd/main -- --threshold 10 .

# JSON 输出（便于接入其他工具）
moon run cmd/main -- --json .
```

**退出码**：`0` 通过 / `1` 有函数超阈值 / `2` 用法错误或读取失败

## API

### `analyze_source(source : String) -> Array[FunctionComplexity]`

解析源码，返回每个顶层函数/方法的圈复杂度。

**源码有语法错误时返回空数组** —— 解析器诊断会让 AST 不可靠，此时分析结果不可信。这是有意的保守策略（与 `cog_complex` 一致）。副作用是文件里任何一处语法错误会导致整个文件不报告。

### `FunctionComplexity`

```moonbit nocheck
///|
pub(all) struct FunctionComplexity {
  name : String // 方法报告为 Type::method
  complexity : Int32 // 圈复杂度，最小为 1
  decisions : DecisionCounts // 决策点明细
}
```

### `DecisionCounts`

```moonbit nocheck
///|
pub(all) struct DecisionCounts {
  branches : Int32 // if / else if
  loops : Int32 // while / for / for-in
  match_cases : Int32 // match / lexscan 的 case
  catch_cases : Int32 // catch 分支
  guards : Int32 // guard
  logical_ops : Int32 // && 与 ||
}
```

| 方法 | 说明 |
|---|---|
| `DecisionCounts::empty()` | 全 0 计数 |
| `add(other)` | 相加 |
| `total()` | 决策点总数（不含基础值） |
| `complexity()` | `1 + total()` |

**不变量**：`decisions.total() == complexity - 1` 恒成立。

## 为什么给明细而非只给总数

拆分计数能定位「复杂度来自哪里」，从而给出正确的重构方向：

```text
./mooncomplex.mbt:count_collection  18
      branches=0 loops=0 match=17 catch=0 guard=0 logical=0
```

这个函数复杂度 18，其中 **17 来自 match 分支**——说明应该把大 `match` 拆成子函数，而不是去优化循环。如果只给总数 18，使用者不知道该改什么。

## CI 接入

```yaml
- name: Complexity gate
  run: moon run cmd/main -- --threshold 15 .
```

想只对新增代码检查，可以先用 `--json` 输出再配合 `jq` 处理。

## 能力边界（明确不做）

- ❌ **不做认知复杂度** —— `cog_complex` 已实现，本项目与之互补
- ❌ **不做 Halstead 度量 / 可维护性指数** —— 后续可扩展
- ❌ **不做代码行数统计** —— `mooncloc` 已实现
- ❌ **不修改源码** —— 只分析，不提供自动重构
- ❌ **不做跨文件调用图分析** —— 只看单个函数的内部结构

## 依赖与风险

依赖 [`moonbitlang/parser`](https://mooncakes.io/docs/moonbitlang/parser@0.4.10)（官方 AST 解析器）。

⚠️ **该依赖官方标注 "highly experimental and unstable"**。它的 AST 在版本间会变动（例如 v0.3.4 → v0.4.10 改了十几处字段名与类型形态）。因此：

- `moon.mod` 中**精确 pin** 版本（`moonbitlang/parser@0.4.10`）
- 升级 parser 前请跑一遍测试（45 个测试覆盖了 62 个 `Expr` 变体）
- CI 有一个跟随 latest 的 job 用于预警 API 变动

## 测试

```bash
moon test          # 45 个测试
moon check --deny-warn
moon fmt --check
```

- `mooncomplex_test.mbt` —— 黑盒测试，只用公开 API
- `mooncomplex_wbtest.mbt` —— 白盒测试，覆盖私有遍历函数与不变量

测试覆盖：四种单元格类型、嵌套不加权、match 逐 case、链式逻辑运算符、逻辑运算符嵌套在操作数里、字符串插值里的决策点、语法错误处理、复杂度不变量。

## 参考与致谢

- **AST 遍历结构**参考了 [`pocket7878/cog_complex`](https://github.com/pocket7878/cog_complex_mbt)（Apache-2.0）。本项目独立实现圈复杂度计数规则，遍历分组的思路（控制流 / 绑定 / 跳转 / 容器 / 包装 / 运算符）受其启发。
- **算法依据**：Thomas J. McCabe, *"A Complexity Measure"*, IEEE TSE 1976.
- **规则对照**：ESLint `complexity` 规则、Checkstyle `CyclomaticComplexity`、PMD `CyclomaticComplexity`。

## 许可证

Apache-2.0
