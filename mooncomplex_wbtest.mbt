///|
/// 白盒测试：验证包内私有函数与自检行为。
///
/// 运行：`moon test`

///|
/// 计数构造器应只含指定的一项。
test "计数构造器" {
  assert_eq(one_branch().branches, 1)
  assert_eq(one_branch().total(), 1)
  assert_eq(one_loop().loops, 1)
  assert_eq(one_match_case().match_cases, 1)
  assert_eq(one_catch_case().catch_cases, 1)
  assert_eq(one_guard().guards, 1)
  assert_eq(one_logical_op().logical_ops, 1)
  // 每种构造器只影响自己的字段
  assert_eq(one_branch().loops, 0)
  assert_eq(one_loop().branches, 0)
}

///|
/// `long_ident_name` 应正确渲染带包名的标识符。
test "长标识符渲染" {
  match @syntax.LongIdent::Ident(name="foo") {
    n => assert_eq(long_ident_name(n), "foo")
  }
}

///|
/// 逻辑运算符序列：`a && b || c` 应计 2。
test "逻辑序列计数" {
  let src =
    #|fn f(a : Bool, b : Bool, c : Bool) -> Bool {
    #|  a && b || c
    #|}
  let (items, _) = @parser.parse_string(src, name="t")
  items.each(i => {
    match i {
      @syntax.Impl::TopFuncDef(decl_body~, ..) =>
        match decl_body {
          @syntax.DeclBody::DeclBody(expr~) =>
            assert_eq(count_logical(expr).logical_ops, 2)
          _ => ()
        }
      _ => ()
    }
  })
}

///|
/// 逻辑运算符的操作数里若还有逻辑运算符，也要计数。
///
/// `x && (y || z)` 应计 2。
test "逻辑运算符嵌套在操作数里" {
  let src =
    #|fn f(x : Bool, y : Bool, z : Bool) -> Bool {
    #|  x && (y || z)
    #|}
  let (items, _) = @parser.parse_string(src, name="t")
  items.each(i => {
    match i {
      @syntax.Impl::TopFuncDef(decl_body~, ..) =>
        match decl_body {
          @syntax.DeclBody::DeclBody(expr~) =>
            assert_eq(count_logical(expr).logical_ops, 2)
          _ => ()
        }
      _ => ()
    }
  })
}

///|
/// 非逻辑运算符的操作数内部若有控制流，仍要计数。
///
/// `(if a { 1 } else { 2 }) == 1` —— 比较运算符的左操作数里有 if。
test "非逻辑运算符操作数内的控制流" {
  let src =
    #|fn f(a : Bool) -> Bool {
    #|  (if a { 1 } else { 2 }) == 1
    #|}
  let (items, _) = @parser.parse_string(src, name="t")
  items.each(i => {
    match i {
      @syntax.Impl::TopFuncDef(decl_body~, ..) =>
        match decl_body {
          @syntax.DeclBody::DeclBody(expr~) =>
            assert_eq(count_expr(expr).branches, 1)
          _ => ()
        }
      _ => ()
    }
  })
}

///|
/// `count_source_snippet` 对无法解析的片段应保守返回空计数。
test "片段解析失败返回空" {
  let d = count_source_snippet("这不是合法代码 @@@")
  assert_eq(d.total(), 0)
}

///|
/// `count_source_snippet` 能处理裸表达式（包装成函数体后解析）。
test "片段包装后可解析" {
  let d = count_source_snippet("if true { 1 } else { 2 }")
  assert_eq(d.branches, 1)
}

///|
/// 自检：分析一段综合样本，验证多种语法共存时的计数。
///
/// 这同时验证了实现能处理包含多种 Expr 变体的真实代码。
test "自检 综合样本" {
  let src =
    #|struct Config {
    #|  name : String
    #|  limit : Int
    #|}
    #|enum Mode {
    #|  Fast
    #|  Slow
    #|  Custom(Int)
    #|}
    #|
    #|fn process(cfg : Config, mode : Mode, xs : Array[Int]) -> Int {
    #|  let mut total = 0
    #|  for x in xs {
    #|    if x > cfg.limit && x > 0 {
    #|      total = total + x
    #|    } else if x < 0 {
    #|      total = total - 1
    #|    }
    #|  }
    #|  match mode {
    #|    Fast => total
    #|    Slow => total * 2
    #|    Custom(n) => total + n
    #|  }
    #|}
    #|
    #|fn safe_div(a : Int, b : Int) -> Int raise Error {
    #|  if b == 0 { raise Error::DivisionByZero }
    #|  a / b
    #|}
  let results = analyze_source(src)
  // 两个函数
  assert_eq(results.length(), 2)
  // process: 1 + for 1 + if 1 + && 1 + else-if 1 + match 3 = 8
  let p = results[0]
  assert_eq(p.name, "process")
  assert_eq(p.decisions.loops, 1)
  assert_eq(p.decisions.branches, 2)
  assert_eq(p.decisions.logical_ops, 1)
  assert_eq(p.decisions.match_cases, 3)
  assert_eq(p.complexity, 8)
  // safe_div: 1 + if 1 = 2
  let s = results[1]
  assert_eq(s.name, "safe_div")
  assert_eq(s.complexity, 2)
  // 不变量：明细之和 = 复杂度 - 1
  for r in results {
    assert_eq(r.decisions.total(), r.complexity - 1)
  }
}

///|
/// 源码含语法错误时整体返回空（保守策略）。
///
/// 这是刻意的设计：解析器给出的诊断会让 AST 不可靠，
/// 此时分析结果不可信，返回空数组而非可能错误的复杂度值。
test "语法错误整体返回空" {
  let src =
    #|fn good(x : Int) -> Int { if x > 0 { 1 } else { 2 } }
    #|struct Bad { a : Int, b : Int }
  let results = analyze_source(src)
  assert_eq(results.length(), 0)
}

///|
/// 不变量：任何函数的复杂度都等于明细之和加 1。
test "不变量 复杂度等于明细加一" {
  let src =
    #|fn complex_fn(xs : Array[Int], a : Bool, b : Bool) -> Int {
    #|  let mut s = 0
    #|  for x in xs {
    #|    if a && b { s = s + x }
    #|    while s > 100 { s = s - 1 }
    #|  }
    #|  guard s > 0 else { 0 }
    #|  match s {
    #|    0 => 0
    #|    1 => 1
    #|    _ => s
    #|  }
    #|}
  let r = analyze_source(src)
  let d = r[0].decisions
  assert_eq(d.total(), r[0].complexity - 1)
  assert_eq(d.loops, 2)
  assert_eq(d.branches, 1)
  assert_eq(d.logical_ops, 1)
  assert_eq(d.guards, 1)
  assert_eq(d.match_cases, 3)
  // 1 + 2 + 1 + 1 + 1 + 3 = 9
  assert_eq(r[0].complexity, 9)
}
