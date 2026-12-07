///|
/// 黑盒测试：只通过公开 API 验证行为。
///
/// 运行：`moon test`
///
/// 私有函数（`count_control`、`logical_sequences` 等）的测试在
/// `mooncomplex_wbtest.mbt`（白盒测试）里。
///
/// ## 为什么处处写 `@mooncomplex.`
///
/// `moon check --deny-warn`（CI 用的严格模式）要求黑盒测试显式写包名，
/// 隐式导入会产生 `test_unqualified_package` 警告。

///|
/// 最简函数：只有一条路径，复杂度恒为 1。
test "空函数 复杂度为 1" {
  let r = @mooncomplex.analyze_source("fn f() -> Unit { () }")
  assert_eq(r.length(), 1)
  assert_eq(r[0].name, "f")
  assert_eq(r[0].complexity, 1)
  assert_eq(r[0].decisions.total(), 0)
}

///|
/// 单个 if：基础 1 + 分支 1 = 2。
test "单个 if" {
  let src =
    #|fn f(x : Int) -> Int {
    #|  if x > 0 { 1 } else { 2 }
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r.length(), 1)
  assert_eq(r[0].complexity, 2)
  assert_eq(r[0].decisions.branches, 1)
}

///|
/// if / else if / else：`else if` 是新的 if，else 本身不加。
///
/// 期望：基础 1 + if 1 + else if 1 = 3
test "if else if 链" {
  let src =
    #|fn f(x : Int) -> Int {
    #|  if x > 0 { 1 } else if x < 0 { 2 } else { 3 }
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].complexity, 3)
  assert_eq(r[0].decisions.branches, 2)
}

///|
/// 嵌套 if：圈复杂度**不**因嵌套加权（这是与认知复杂度的关键区别）。
///
/// 期望：基础 1 + 2 个 if = 3
test "嵌套 if 不加权" {
  let src =
    #|fn f(x : Int, y : Int) -> Int {
    #|  if x > 0 {
    #|    if y > 0 { 1 } else { 2 }
    #|  } else { 3 }
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].complexity, 3)
  assert_eq(r[0].decisions.branches, 2)
}

///|
/// 逻辑运算符 `&&`：每个 +1。
///
/// 期望：基础 1 + if 1 + && 1 = 3
test "if 条件含 &&" {
  let src =
    #|fn f(a : Bool, b : Bool) -> Int {
    #|  if a && b { 1 } else { 2 }
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].complexity, 3)
  assert_eq(r[0].decisions.logical_ops, 1)
}

///|
/// 链式逻辑运算符：`a && b && c` 有 2 个 `&&`。
///
/// 期望：基础 1 + if 1 + 2 个 && = 4
test "链式 && 逐个计数" {
  let src =
    #|fn f(a : Bool, b : Bool, c : Bool) -> Int {
    #|  if a && b && c { 1 } else { 2 }
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].complexity, 4)
  assert_eq(r[0].decisions.logical_ops, 2)
}

///|
/// 混合 `&&` 与 `||`：各自独立计数。
///
/// 期望：基础 1 + if 1 + && 1 + || 1 = 4
test "混合 && 与 ||" {
  let src =
    #|fn f(a : Bool, b : Bool, c : Bool) -> Int {
    #|  if a && b || c { 1 } else { 2 }
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].complexity, 4)
  assert_eq(r[0].decisions.logical_ops, 2)
}

///|
/// while 循环 +1。
test "while 循环" {
  let src =
    #|fn f(n : Int) -> Int {
    #|  let mut i = 0
    #|  while i < n { i = i + 1 }
    #|  i
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].complexity, 2)
  assert_eq(r[0].decisions.loops, 1)
}

///|
/// for 循环 +1。
test "for 循环" {
  let src =
    #|fn f(n : Int) -> Int {
    #|  let mut s = 0
    #|  for i = 0; i < n; i = i + 1 { s = s + i }
    #|  s
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].complexity, 2)
  assert_eq(r[0].decisions.loops, 1)
}

///|
/// for-in（foreach）循环 +1。
test "for-in 循环" {
  let src =
    #|fn f(xs : Array[Int]) -> Int {
    #|  let mut s = 0
    #|  for x in xs { s = s + x }
    #|  s
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].complexity, 2)
  assert_eq(r[0].decisions.loops, 1)
}

///|
/// 嵌套循环：每层 +1，**不**因嵌套加权。
///
/// 期望：基础 1 + 2 层循环 = 3
test "嵌套循环 不加权" {
  let src =
    #|fn f(rows : Array[Array[Int]]) -> Int {
    #|  let mut s = 0
    #|  for row in rows {
    #|    for x in row { s = s + x }
    #|  }
    #|  s
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].complexity, 3)
  assert_eq(r[0].decisions.loops, 2)
}

///|
/// match 的每个 case +1（与认知复杂度不同，case 逐个计数）。
///
/// 3 个 case → 基础 1 + 3 = 4
test "match 逐 case 计数" {
  let src =
    #|fn f(x : Int) -> Int {
    #|  match x {
    #|    1 => 10
    #|    2 => 20
    #|    _ => 30
    #|  }
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].complexity, 4)
  assert_eq(r[0].decisions.match_cases, 3)
}

///|
/// match 的 case 体里的决策点也要计数。
///
/// 期望：基础 1 + 2 个 case + case 体里的 1 个 if = 4
test "match case 体内含 if" {
  let src =
    #|fn f(x : Int, y : Int) -> Int {
    #|  match x {
    #|    1 => if y > 0 { 1 } else { 2 }
    #|    _ => 0
    #|  }
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].complexity, 4)
  assert_eq(r[0].decisions.match_cases, 2)
  assert_eq(r[0].decisions.branches, 1)
}

///|
/// try / catch：每个 catch 分支 +1。
test "try catch" {
  let src =
    #|fn f() -> Int {
    #|  try {
    #|    1
    #|  } catch {
    #|    _ => 2
    #|  }
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].complexity, 2)
  assert_eq(r[0].decisions.catch_cases, 1)
}

///|
/// 多个 catch 分支逐个计数。
test "多个 catch 分支" {
  let src =
    #|fn f() -> Int {
    #|  try {
    #|    1
    #|  } catch {
    #|    _ => 2
    #|    _ => 3
    #|  }
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].decisions.catch_cases, 2)
}

///|
/// guard 表达式 +1。
test "guard 表达式" {
  let src =
    #|fn f(x : Int) -> Int {
    #|  guard x > 0 else { 0 }
    #|  x
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].decisions.guards, 1)
  assert_eq(r[0].complexity, 2)
}

///|
/// return / raise / break / continue 本身不加决策点。
test "跳转语句不增加复杂度" {
  let src =
    #|fn f(x : Int) -> Int {
    #|  if x > 0 { return 1 }
    #|  raise Error::Failure
    #|}
  let r = @mooncomplex.analyze_source(src)
  // 只有 if 贡献 1，跳转都不算
  assert_eq(r[0].complexity, 2)
  assert_eq(r[0].decisions.branches, 1)
}

///|
/// 多个顶层函数应分别报告。
test "多函数分别报告" {
  let src =
    #|fn a() -> Unit { () }
    #|fn b(x : Int) -> Int { if x > 0 { 1 } else { 2 } }
    #|fn c() -> Unit { () }
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r.length(), 3)
  assert_eq(r[0].name, "a")
  assert_eq(r[0].complexity, 1)
  assert_eq(r[1].name, "b")
  assert_eq(r[1].complexity, 2)
  assert_eq(r[2].name, "c")
  assert_eq(r[2].complexity, 1)
}

///|
/// 方法应报告为 `Type::method`。
///
/// 注意：`type Counter Int` 不是合法语法（`type` 用于别名/错误类型），
/// 要用 `struct` 声明才能被解析器接受。
test "方法名格式" {
  let src =
    #|struct Counter { n : Int }
    #|fn Counter::inc(self : Counter) -> Int {
    #|  if true { 1 } else { 2 }
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r.length(), 1)
  assert_eq(r[0].name, "Counter::inc")
  assert_eq(r[0].complexity, 2)
}

///|
/// 函数字面量内的决策点计入外层函数，但不增加基础值。
///
/// 期望：基础 1 + 字面量内的 if 1 = 2
test "函数字面量内的决策点" {
  let src =
    #|fn f() -> (Int) -> Int {
    #|  fn(x : Int) -> Int { if x > 0 { 1 } else { 2 } }
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].complexity, 2)
  assert_eq(r[0].decisions.branches, 1)
}

///|
/// 局部函数（let fn）内的决策点计入外层。
test "局部函数内的决策点" {
  let src =
    #|fn f() -> Int {
    #|  let g = fn(x : Int) -> Int { if x > 0 { 1 } else { 2 } }
    #|  g(1)
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].decisions.branches, 1)
}

///|
/// 函数调用实参里的决策点也要计数。
///
/// 期望：基础 1 + 实参里的 if 1 = 2
test "调用实参内的决策点" {
  let src =
    #|fn f(g : (Int) -> Int) -> Int {
    #|  g(if true { 1 } else { 2 })
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].decisions.branches, 1)
}

///|
/// 数组字面量里的决策点。
test "数组字面量内的决策点" {
  let src =
    #|fn f() -> Array[Int] {
    #|  [if true { 1 } else { 2 }, 3]
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].decisions.branches, 1)
}

///|
/// 记录字面量里的决策点。
test "记录字面量内的决策点" {
  let src =
    #|struct P { x : Int }
    #|fn f() -> P {
    #|  { x: if true { 1 } else { 2 } }
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].decisions.branches, 1)
}

///|
/// 语法错误的源码应返回空数组（AST 不可靠，不分析）。
test "语法错误返回空" {
  let r = @mooncomplex.analyze_source("fn f( { }")
  assert_eq(r.length(), 0)
}

///|
/// 空源码返回空数组。
test "空源码" {
  let r = @mooncomplex.analyze_source("")
  assert_eq(r.length(), 0)
}

///|
/// 只有类型定义没有函数，返回空数组。
test "只有类型定义" {
  let src =
    #|struct P { x : Int }
    #|enum E { A | B }
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r.length(), 0)
}

///|
/// 顶层 let 不算函数。
test "顶层 let 不计入" {
  let src = "let x = if true { 1 } else { 2 }"
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r.length(), 0)
}

///|
/// 决策点明细之和应等于 complexity - 1。
///
/// 这是内部一致性的关键不变量。
test "明细之和等于复杂度减一" {
  let src =
    #|fn f(xs : Array[Int], a : Bool, b : Bool) -> Int {
    #|  let mut s = 0
    #|  for x in xs {
    #|    if a && b { s = s + x }
    #|  }
    #|  match s {
    #|    0 => 0
    #|    _ => 1
    #|  }
    #|}
  let r = @mooncomplex.analyze_source(src)
  let d = r[0].decisions
  assert_eq(d.total(), r[0].complexity - 1)
  assert_eq(d.loops, 1)
  assert_eq(d.branches, 1)
  assert_eq(d.logical_ops, 1)
  assert_eq(d.match_cases, 2)
}

///|
/// 复杂度恒不小于 1。
test "复杂度下界为 1" {
  let r = @mooncomplex.analyze_source("fn f() -> Unit { () }")
  assert_true(r[0].complexity >= 1)
}

///|
/// 计数相加满足结合律与单位元。
test "DecisionCounts 代数性质" {
  let a = { ..@mooncomplex.DecisionCounts::empty(), branches: 1, loops: 2, }
  let b = { ..@mooncomplex.DecisionCounts::empty(), match_cases: 3, }
  let e = @mooncomplex.DecisionCounts::empty()
  // 单位元
  assert_eq(a.add(e), a)
  assert_eq(e.add(a), a)
  // 交换律
  assert_eq(a.add(b), b.add(a))
  // 结合律
  let c = { ..@mooncomplex.DecisionCounts::empty(), guards: 5, }
  assert_eq(a.add(b).add(c), a.add(b.add(c)))
}

///|
/// 复杂度计算：基础值恒为 1。
test "DecisionCounts 复杂度计算" {
  assert_eq(@mooncomplex.DecisionCounts::empty().complexity(), 1)
  let d = { ..@mooncomplex.DecisionCounts::empty(), branches: 3, loops: 2, }
  assert_eq(d.total(), 5)
  assert_eq(d.complexity(), 6)
}

///|
/// 真实场景：综合运用多种控制流。
///
/// 期望：基础 1 + if 1 + && 1 + for-in 1 + match 3 个 case = 7
test "综合场景" {
  let src =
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
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].complexity, 7)
  assert_eq(r[0].decisions.branches, 1)
  assert_eq(r[0].decisions.logical_ops, 1)
  assert_eq(r[0].decisions.loops, 1)
  assert_eq(r[0].decisions.match_cases, 3)
}

///|
/// 字符串插值里的决策点。
test "字符串插值内的决策点" {
  let src =
    #|fn f(x : Int) -> String {
    #|  "value: \{if x > 0 { 1 } else { 2 }}"
    #|}
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r[0].decisions.branches, 1)
}

///|
/// 非函数声明（`declare fn`）不计入。
test "declare fn 不计入" {
  let src = "declare fn f(x : Int) -> Int"
  let r = @mooncomplex.analyze_source(src)
  assert_eq(r.length(), 0)
}
