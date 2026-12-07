///|
/// mooncomplex —— MoonBit 源码圈复杂度（Cyclomatic Complexity）分析器。
///
/// ## 什么是圈复杂度
///
/// 由 Thomas McCabe 于 1976 年提出，定义为**线性独立路径的数量**，
/// 实践中按「决策点计数 + 1」计算：
///
/// ```text
/// CC = 1 + (if / else if / for / while / foreach / guard 数量)
///        + (match 的 case 数量)
///        + (catch 分支数量)
///        + (&& 与 || 的数量)
/// ```
///
/// 它衡量「代码有多少条独立执行路径」，是业界通用的 CI 门禁指标：
/// ESLint `complexity`、Checkstyle `CyclomaticComplexity`、PMD、SonarQube、
/// Rust clippy `cognitive_complexity` 都有对应实现。
///
/// ## 与 cog_complex 的区别
///
/// [`pocket7878/cog_complex`](https://mooncakes.io/docs/pocket7878/cog_complex@0.1.0)
/// 做的是**认知复杂度**（Cognitive Complexity，衡量可读性，嵌套会加权）。
/// 它的文档明确写着：
///
/// > It is not a general complexity analyzer for time complexity, space complexity,
/// > or cyclomatic complexity.
///
/// 本项目做的是**圈复杂度**（衡量路径数量，嵌套不加权）。两者互补，不是竞争关系。
/// AST 遍历结构参考了 cog_complex（Apache-2.0），见 README 的「参考与致谢」。
///
/// ## 计数规则
///
/// | 语法 | 增量 | 说明 |
/// |---|---:|---|
/// | 函数入口 | +1 | 基础复杂度 |
/// | `if` | +1 | `else` 本身不加，`else if` 作为新的 `if` 加 1 |
/// | `guard` | +1 | MoonBit 的 `guard` 表达式 |
/// | `while` / `for` / `foreach` | +1 | 每层循环 |
/// | `match` 的每个 case | +1 | 与认知复杂度不同，case 逐个计数 |
/// | `catch` 的每个分支 | +1 | |
/// | `&&` / `\|\|` | +1 | 每个逻辑运算符 |
/// | `raise` / `return` / `break` / `continue` | 0 | 跳转不增加路径数 |

///|
using @syntax {
  type Argument,
  type Binder,
  type Case,
  type DeclBody,
  type Expr,
  type Func,
  type Impl,
  type LongIdent,
  type MapExprElem,
  type SpreadableElem,
  type StaticAssertion,
  type TypeName,
}

///|
/// 一个顶层函数或方法的圈复杂度结果。
#derive(Eq, Debug)
pub(all) struct FunctionComplexity {
  /// 函数名。方法报告为 `Type::method`。
  name : String
  /// 圈复杂度值，最小为 1。
  complexity : Int32
  /// 决策点明细，便于定位复杂度来源。
  decisions : DecisionCounts
}

///|
/// 各类决策点的计数明细。
///
/// 拆分计数而非只给总数，是为了让使用者能定位「复杂度来自哪里」——
/// 比如一个函数复杂度 15，其中 12 来自 match，说明应该拆分 match 而非循环。
#derive(Eq, Debug)
pub(all) struct DecisionCounts {
  /// `if` / `else if` 的数量
  branches : Int32
  /// `while` / `for` / `foreach` 的数量
  loops : Int32
  /// `match` / `lexscan` 的 case 总数
  match_cases : Int32
  /// `catch` 分支总数
  catch_cases : Int32
  /// `guard` 的数量
  guards : Int32
  /// `&&` 与 `||` 的总数
  logical_ops : Int32
}

///|
/// 空计数（全 0）。
pub fn DecisionCounts::empty() -> DecisionCounts {
  {
    branches: 0,
    loops: 0,
    match_cases: 0,
    catch_cases: 0,
    guards: 0,
    logical_ops: 0,
  }
}

///|
/// 只含一个分支的计数。
fn one_branch() -> DecisionCounts {
  { ..DecisionCounts::empty(), branches: 1, }
}

///|
/// 只含一个循环的计数。
fn one_loop() -> DecisionCounts {
  { ..DecisionCounts::empty(), loops: 1, }
}

///|
/// 只含一个 match case 的计数。
fn one_match_case() -> DecisionCounts {
  { ..DecisionCounts::empty(), match_cases: 1, }
}

///|
/// 只含一个 catch 分支的计数。
fn one_catch_case() -> DecisionCounts {
  { ..DecisionCounts::empty(), catch_cases: 1, }
}

///|
/// 只含一个 guard 的计数。
fn one_guard() -> DecisionCounts {
  { ..DecisionCounts::empty(), guards: 1, }
}

///|
/// 只含一个逻辑运算符的计数。
fn one_logical_op() -> DecisionCounts {
  { ..DecisionCounts::empty(), logical_ops: 1, }
}

///|
/// 两个计数相加。
pub fn DecisionCounts::add(
  self : DecisionCounts,
  other : DecisionCounts,
) -> DecisionCounts {
  {
    branches: self.branches + other.branches,
    loops: self.loops + other.loops,
    match_cases: self.match_cases + other.match_cases,
    catch_cases: self.catch_cases + other.catch_cases,
    guards: self.guards + other.guards,
    logical_ops: self.logical_ops + other.logical_ops,
  }
}

///|
/// 决策点总数（不含基础值 1）。
pub fn DecisionCounts::total(self : DecisionCounts) -> Int32 {
  self.branches +
  self.loops +
  self.match_cases +
  self.catch_cases +
  self.guards +
  self.logical_ops
}

///|
/// 由决策点计数算出圈复杂度。
///
/// 基础值恒为 1（函数本身是一条路径）。
pub fn DecisionCounts::complexity(self : DecisionCounts) -> Int32 {
  1 + self.total()
}

///|
/// 解析 MoonBit 源码字符串，返回每个顶层函数/方法的圈复杂度。
///
/// ## 参数
/// - `source`：MoonBit 源码文本
///
/// ## 返回
/// 每个顶层函数一项。**源码有语法错误时返回空数组** —— 解析器给出的
/// 诊断信息会让 AST 不可靠，此时不做分析（与 cog_complex 的策略一致）。
///
/// ## 示例
/// ```moonbit nocheck
/// let results = analyze_source(
///   "fn f(x : Int) -> Int { if x > 0 { 1 } else { 2 } }",
/// )
/// // results[0].complexity == 2  （基础 1 + if 1）
/// ```
pub fn analyze_source(source : String) -> Array[FunctionComplexity] {
  let (items, reports) = @parser.parse_string(source, name="source")
  if reports.length() > 0 {
    // 语法错误：AST 不可靠，不分析
    return []
  }
  let results : Array[FunctionComplexity] = []
  items.each(fn(item) {
    match item {
      Impl::TopFuncDef(fun_decl~, decl_body~, ..) =>
        match decl_body {
          DeclBody::DeclBody(expr~) => {
            let name = function_name(fun_decl.type_name, fun_decl.name.name)
            let decisions = count_expr(expr)
            results.push({
              name,
              complexity: decisions.complexity(),
              decisions,
            })
          }
          // 无函数体的声明（`declare fn`）不计入
          _ => ()
        }
      _ => ()
    }
  })
  results
}

///|
/// 构造用于展示的函数名。方法报告为 `Type::method`。
fn function_name(type_name : TypeName?, name : String) -> String {
  match type_name {
    Some(tn) => long_ident_name(tn.name) + "::" + name
    None => name
  }
}

///|
/// 渲染 parser 的长标识符（点号连接）。
fn long_ident_name(name : LongIdent) -> String {
  match name {
    LongIdent::Ident(name~) => name
    LongIdent::Dot(pkg~, id~) => pkg + "." + id
  }
}

// ───────────────────────────── 表达式遍历 ─────────────────────────────

///|
/// 统计一个表达式子树中的全部决策点。
///
/// 这是遍历入口：先识别本身产生决策点的构造（控制流、逻辑运算符），
/// 其余的走子表达式递归。
pub fn count_expr(expr : Expr) -> DecisionCounts {
  count_control(expr)
}

///|
/// 处理本身产生决策点的控制流构造。
fn count_control(expr : Expr) -> DecisionCounts {
  match expr {
    // if：cond 里的逻辑运算符 + 本身 +1 + 两个分支
    Expr::If(cond~, ifso~, ifnot~, loc~) => {
      ignore(loc)
      count_logical(cond)
      .add(one_branch())
      .add(count_expr(ifso))
      .add(count_optional_expr(ifnot))
    }
    // guard：cond 里的逻辑运算符 + 本身 +1
    Expr::Guard(cond~, otherwise~, body~, exclamation~, guard_loc~, loc~) => {
      ignore(exclamation)
      ignore(guard_loc)
      ignore(loc)
      count_logical(cond)
      .add(one_guard())
      .add(count_optional_expr(otherwise))
      .add(count_expr(body))
    }
    // while：条件里的逻辑运算符 + 本身 +1
    Expr::While(loop_cond~, loop_body~, while_else~, label~, loc~) => {
      ignore(label)
      ignore(loc)
      count_logical(loop_cond)
      .add(one_loop())
      .add(count_expr(loop_body))
      .add(count_optional_expr(while_else))
    }
    // for：条件里的逻辑运算符 + 本身 +1
    Expr::For(
      binders~,
      condition~,
      continue_block~,
      body~,
      for_else~,
      where_clause~,
      label~,
      loc~,
    ) => {
      ignore(label)
      ignore(where_clause)
      ignore(loc)
      count_binder_exprs(binders)
      .add(count_optional_logical(condition))
      .add(count_binder_exprs(continue_block))
      .add(one_loop())
      .add(count_expr(body))
      .add(count_optional_expr(for_else))
    }
    // foreach：本身 +1（被遍历的表达式可能含决策点）
    Expr::ForEach(
      patterns~,
      expr=iterated,
      init~,
      continue_block~,
      body~,
      else_block~,
      where_clause~,
      label~,
      loc~,
    ) => {
      ignore(patterns)
      ignore(label)
      ignore(where_clause)
      ignore(loc)
      count_expr(iterated)
      .add(count_binder_exprs(init))
      .add(count_binder_exprs(continue_block))
      .add(one_loop())
      .add(count_expr(body))
      .add(count_optional_expr(else_block))
    }
    // match：每个 case +1（与认知复杂度不同，case 逐个计数）
    Expr::Match(expr=matched, cases~, match_loc~, loc~) => {
      ignore(match_loc)
      ignore(loc)
      count_expr(matched).add(count_cases(cases))
    }
    // lexscan：同样每个 case +1
    Expr::LexScan(streaming~, strategy~, expr=scanned, match_loc~, cases~, loc~) => {
      ignore(streaming)
      ignore(strategy)
      ignore(match_loc)
      ignore(loc)
      count_expr(scanned).add(count_lex_scan_cases(cases))
    }
    // try：body + 每个 catch 分支 +1
    Expr::Try(
      body~,
      catch_~,
      try_else~,
      has_try~,
      try_loc~,
      catch_loc~,
      else_loc~,
      loc~,
    ) => {
      ignore(has_try)
      ignore(try_loc)
      ignore(catch_loc)
      ignore(else_loc)
      ignore(loc)
      count_expr(body)
      .add(count_catch_cases(catch_))
      .add(count_optional_cases(try_else))
    }
    _ => count_binding(expr)
  }
}

///|
/// 处理绑定与局部函数构造。
fn count_binding(expr : Expr) -> DecisionCounts {
  match expr {
    Expr::Let(pattern~, expr=bound, body~, loc~) => {
      ignore(pattern)
      ignore(loc)
      count_expr(bound).add(count_expr(body))
    }
    Expr::LetMut(binder~, ty~, expr=bound, body~, loc~) => {
      ignore(binder)
      ignore(ty)
      ignore(loc)
      count_expr(bound).add(count_expr(body))
    }
    Expr::LetFn(name~, func~, body~, loc~) => {
      ignore(name)
      ignore(loc)
      count_func(func).add(count_expr(body))
    }
    // let and：互递归的局部函数绑定组
    Expr::LetAnd(bindings~, body~, loc~) => {
      ignore(loc)
      let mut acc = DecisionCounts::empty()
      bindings.each(fn(b) { acc = acc.add(count_func(b.2)) })
      acc.add(count_expr(body))
    }
    Expr::Function(func~, loc~) => {
      ignore(loc)
      count_func(func)
    }
    // Sequence 有 exprs + last_expr 两个列表
    Expr::Sequence(exprs~, last_expr~, loc~) => {
      ignore(loc)
      count_exprs(exprs).add(count_expr(last_expr))
    }
    _ => count_jump(expr)
  }
}

///|
/// 处理跳转与赋值构造（跳转本身不增加决策点）。
fn count_jump(expr : Expr) -> DecisionCounts {
  match expr {
    Expr::Return(return_value~, loc~) => {
      ignore(loc)
      count_optional_expr(return_value)
    }
    Expr::Raise(err_value~, loc~) => {
      ignore(loc)
      count_expr(err_value)
    }
    Expr::Break(..) => DecisionCounts::empty()
    Expr::Continue(..) => DecisionCounts::empty()
    // Assign(var_, expr, augmented_by, loc)
    Expr::Assign(var_~, expr=target, augmented_by~, loc~) => {
      ignore(var_)
      ignore(augmented_by)
      ignore(loc)
      count_expr(target)
    }
    // Mutate(record, accessor, field, augmented_by, loc)
    Expr::Mutate(record~, accessor~, field~, augmented_by~, loc~) => {
      ignore(accessor)
      ignore(augmented_by)
      ignore(loc)
      count_expr(record).add(count_expr(field))
    }
    // defer e1; e2 —— 两个表达式都要遍历
    Expr::Defer(expr=body, body=rest, loc~) => {
      ignore(loc)
      count_expr(body).add(count_expr(rest))
    }
    Expr::ErrDefer(expr=body, body=rest, loc~) => {
      ignore(loc)
      count_expr(body).add(count_expr(rest))
    }
    _ => count_collection(expr)
  }
}

///|
/// 处理容器类构造（数组、记录、元组、map 等）。
fn count_collection(expr : Expr) -> DecisionCounts {
  match expr {
    Expr::Array(exprs~, is_iter~, loc~) => {
      ignore(is_iter)
      ignore(loc)
      count_exprs(exprs)
    }
    Expr::ArraySpread(elems~, is_iter~, loc~) => {
      ignore(is_iter)
      ignore(loc)
      count_spreadable_elems(elems)
    }
    Expr::ListComprehension(kind~, guard_~, body~, is_iter~, loc~) => {
      ignore(is_iter)
      ignore(loc)
      count_list_comprehension_kind(kind)
      .add(count_optional_logical(guard_))
      .add(count_expr(body))
    }
    Expr::ArrayGet(array~, index~, loc~) => {
      ignore(loc)
      count_expr(array).add(count_expr(index))
    }
    Expr::ArrayGetSlice(array~, start_index~, end_index~, index_loc~, loc~) => {
      ignore(index_loc)
      ignore(loc)
      count_expr(array)
      .add(count_optional_expr(start_index))
      .add(count_optional_expr(end_index))
    }
    Expr::ArraySet(array~, index~, value~, loc~) => {
      ignore(loc)
      count_expr(array).add(count_expr(index)).add(count_expr(value))
    }
    Expr::ArrayAugmentedSet(op~, array~, index~, value~, loc~) => {
      ignore(op)
      ignore(loc)
      count_expr(array).add(count_expr(index)).add(count_expr(value))
    }
    Expr::Tuple(exprs~, loc~) => {
      ignore(loc)
      count_exprs(exprs)
    }
    Expr::Record(type_name~, fields~, trailing~, loc~) => {
      ignore(type_name)
      ignore(trailing)
      ignore(loc)
      count_fields(fields)
    }
    Expr::RecordUpdate(type_name~, record~, fields~, loc~) => {
      ignore(type_name)
      ignore(loc)
      count_expr(record).add(count_fields(fields))
    }
    Expr::Map(elems~, loc~) => {
      ignore(loc)
      count_map_elems(elems)
    }
    Expr::Group(expr=inner, group~, loc~) => {
      ignore(group)
      ignore(loc)
      count_expr(inner)
    }
    Expr::LabelledBlock(label~, body~, loc~) => {
      ignore(label)
      ignore(loc)
      count_expr(body)
    }
    // StaticAssert(asserts, body)
    Expr::StaticAssert(asserts~, body~) =>
      count_static_assertions(asserts).add(count_expr(body))
    // ProofAssert / ProofLet 是规约证明语法，不产生运行时路径
    Expr::ProofAssert(expr=inner, loc~) => {
      ignore(loc)
      count_expr(inner)
    }
    Expr::ProofLet(expr=inner, loc~, ..) => {
      ignore(loc)
      count_expr(inner)
    }
    _ => count_wrapper(expr)
  }
}

///|
/// 处理包装类构造（字段访问、方法调用、约束、管道等）。
fn count_wrapper(expr : Expr) -> DecisionCounts {
  match expr {
    Expr::Field(record~, accessor~, loc~) => {
      ignore(accessor)
      ignore(loc)
      count_expr(record)
    }
    Expr::DotApply(self~, method_name~, args~, return_self~, loc~) => {
      ignore(method_name)
      ignore(return_self)
      ignore(loc)
      count_expr(self).add(count_arguments(args))
    }
    // Method(type_name, method_name, loc) —— 静态方法引用，无参数表达式
    Expr::Method(type_name~, method_name~, loc~) => {
      ignore(type_name)
      ignore(method_name)
      ignore(loc)
      DecisionCounts::empty()
    }
    Expr::Apply(func~, args~, loc~) => {
      ignore(loc)
      count_expr(func).add(count_arguments(args))
    }
    Expr::Constraint(expr=inner, ty~, loc~) => {
      ignore(ty)
      ignore(loc)
      count_expr(inner)
    }
    Expr::As(expr=inner, trait_~, loc~) => {
      ignore(trait_)
      ignore(loc)
      count_expr(inner)
    }
    Expr::Is(expr=inner, pat~, loc~) => {
      ignore(pat)
      ignore(loc)
      count_expr(inner)
    }
    // RegexMatch(expr, pat, bindings, loc)
    Expr::RegexMatch(expr=inner, pat~, bindings~, loc~) => {
      ignore(pat)
      ignore(bindings)
      ignore(loc)
      count_expr(inner)
    }
    Expr::Pipe(lhs~, rhs~, loc~) => {
      ignore(loc)
      count_expr(lhs).add(count_expr(rhs))
    }
    Expr::RevPipe(lhs~, rhs~, loc~) => {
      ignore(loc)
      count_expr(lhs).add(count_expr(rhs))
    }
    // try? / try! —— body 仍需遍历
    Expr::TryOperator(body~, kind~, try_loc~, loc~) => {
      ignore(kind)
      ignore(try_loc)
      ignore(loc)
      count_expr(body)
    }
    // Quantifier 是规约证明语法
    Expr::Quantifier(body~, loc~, ..) => {
      ignore(loc)
      count_expr(body)
    }
    Expr::Implies(lhs~, rhs~, loc~) => {
      ignore(loc)
      count_expr(lhs).add(count_expr(rhs))
    }
    // TemplateWriting(expr, template, is_conditional, loc)
    Expr::TemplateWriting(expr=inner, template~, is_conditional~, loc~) => {
      ignore(is_conditional)
      ignore(loc)
      count_expr(inner).add(count_expr(template))
    }
    _ => count_operator(expr)
  }
}

///|
/// 处理运算符与叶子节点。
///
/// 逻辑运算符 `&&` / `||` 每个 +1 —— 这是圈复杂度的标准规则
/// （每个逻辑运算符都引入一个额外的决策点）。
fn count_operator(expr : Expr) -> DecisionCounts {
  match expr {
    Expr::Infix(op~, lhs~, rhs~, loc~) => {
      ignore(loc)
      let op_name = long_ident_name(op.name)
      let base = if op_name == "&&" || op_name == "||" {
        one_logical_op()
      } else {
        DecisionCounts::empty()
      }
      // 关键：左右操作数要继续递归，且内部若还有逻辑运算符也要计数
      base.add(logical_sequences(lhs)).add(logical_sequences(rhs))
    }
    Expr::Unary(op~, expr=inner, loc~) => {
      ignore(op)
      ignore(loc)
      count_expr(inner)
    }
    // 字符串插值里的表达式可能含决策点
    Expr::Interp(elems~, loc~) => {
      ignore(loc)
      count_interp_elems(elems)
    }
    Expr::BytesInterp(elems~, loc~) => {
      ignore(loc)
      count_interp_elems(elems)
    }
    Expr::MultilineString(elems~, loc~) => {
      ignore(loc)
      count_multiline_string_elems(elems)
    }
    // Constr(constr, loc) —— 构造器调用的参数可能含决策点
    Expr::Constr(constr~, loc~) => {
      ignore(loc)
      count_constr(constr)
    }
    // 其余都是叶子节点：常量、标识符、Hole、Unit 等
    _ => DecisionCounts::empty()
  }
}

///|
/// 统计条件表达式中的逻辑运算符。
///
/// 条件位置（`if` / `while` / `for` / `guard`）需要专门处理：
/// `a && b || c` 这种链式逻辑运算符要按出现次数计数，
/// 而非只给整个条件算 1。
fn count_logical(expr : Expr) -> DecisionCounts {
  logical_sequences(expr)
}

///|
/// 递归统计表达式中的逻辑运算符序列。
///
/// 对 `a && b && c` 计数为 2（两个 `&&`）。
fn logical_sequences(expr : Expr) -> DecisionCounts {
  match expr {
    Expr::Infix(op~, lhs~, rhs~, loc~) => {
      ignore(loc)
      let op_name = long_ident_name(op.name)
      if op_name == "&&" || op_name == "||" {
        one_logical_op().add(logical_sequences(lhs)).add(logical_sequences(rhs))
      } else {
        // 非逻辑运算符：操作数内部可能还有控制流或逻辑运算符
        count_expr(expr)
      }
    }
    _ => count_expr(expr)
  }
}

///|
/// 统计可选表达式的决策点。
fn count_optional_expr(expr : Expr?) -> DecisionCounts {
  match expr {
    Some(e) => count_expr(e)
    None => DecisionCounts::empty()
  }
}

///|
/// 统计可选条件表达式中的逻辑运算符。
fn count_optional_logical(expr : Expr?) -> DecisionCounts {
  match expr {
    Some(e) => count_logical(e)
    None => DecisionCounts::empty()
  }
}

///|
/// 统计表达式列表。
fn count_exprs(exprs : @list.List[Expr]) -> DecisionCounts {
  let mut acc = DecisionCounts::empty()
  exprs.each(fn(e) { acc = acc.add(count_expr(e)) })
  acc
}

///|
/// 统计 `for` / `foreach` 绑定列表中的表达式。
fn count_binder_exprs(binders : @list.List[(Binder, Expr)]) -> DecisionCounts {
  let mut acc = DecisionCounts::empty()
  binders.each(fn(b) { acc = acc.add(count_expr(b.1)) })
  acc
}

///|
/// 统计 match 的 case 列表：每个 case +1，并递归 case 体。
fn count_cases(cases : @list.List[Case]) -> DecisionCounts {
  let mut acc = DecisionCounts::empty()
  cases.each(fn(c) {
    acc = acc
      .add(one_match_case())
      .add(count_optional_expr(c.guard_))
      .add(count_expr(c.body))
  })
  acc
}

///|
/// 统计可选的 case 列表（`try ... else`）。
fn count_optional_cases(cases : @list.List[Case]?) -> DecisionCounts {
  match cases {
    Some(cs) => count_cases(cs)
    None => DecisionCounts::empty()
  }
}

///|
/// 统计 catch 分支：每个分支 +1。
fn count_catch_cases(cases : @list.List[Case]) -> DecisionCounts {
  let mut acc = DecisionCounts::empty()
  cases.each(fn(c) { acc = acc.add(one_catch_case()).add(count_expr(c.body)) })
  acc
}

///|
/// 统计 lexscan 的 case 列表：每个 case +1。
fn count_lex_scan_cases(
  cases : @list.List[@syntax.LexScanCase],
) -> DecisionCounts {
  let mut acc = DecisionCounts::empty()
  cases.each(fn(c) { acc = acc.add(one_match_case()).add(count_expr(c.body)) })
  acc
}

///|
/// 统计函数参数与函数体（用于函数字面量、局部函数）。
///
/// 注意：函数字面量**不**增加外层函数的圈复杂度基础值，
/// 只递归其内部——它是外层路径的一部分。
fn count_func(func : Func) -> DecisionCounts {
  let mut acc = DecisionCounts::empty()
  func.parameters.each(fn(p) { acc = acc.add(count_parameter(p)) })
  // Func.body 直接是 Expr（不是 FuncBody 包装）
  acc.add(count_expr(func.body))
}

///|
/// 统计单个函数参数（含默认值表达式）。
///
/// 只有 `Optional` 的 `default~` 是表达式，其余只有 binder 与类型标注。
fn count_parameter(param : @syntax.Parameter) -> DecisionCounts {
  match param {
    @syntax.Parameter::Optional(default~, ..) => count_expr(default)
    _ => DecisionCounts::empty()
  }
}

///|
/// 统计函数调用实参。
///
/// `Argument` 是结构体（`value` + `kind`），直接取 `value` 即可。
fn count_arguments(args : @list.List[Argument]) -> DecisionCounts {
  let mut acc = DecisionCounts::empty()
  args.each(fn(a) { acc = acc.add(count_expr(a.value)) })
  acc
}

///|
/// 统计记录字段。
///
/// `FieldDef` 是结构体（`label` / `expr` / `is_pun` / `loc`），直接取 `expr`。
fn count_fields(fields : @list.List[@syntax.FieldDef]) -> DecisionCounts {
  let mut acc = DecisionCounts::empty()
  fields.each(fn(f) { acc = acc.add(count_expr(f.expr)) })
  acc
}

///|
/// 统计 map 元素。
///
/// `MapExprElem` 是结构体（`key` / `expr` / `key_loc` / `loc`）。
/// `key` 是 `Constant`（字面量），不含决策点，所以只遍历 `expr`。
fn count_map_elems(elems : @list.List[MapExprElem]) -> DecisionCounts {
  let mut acc = DecisionCounts::empty()
  elems.each(fn(e) { acc = acc.add(count_expr(e.expr)) })
  acc
}

///|
/// 统计可展开元素（数组展开语法）。
fn count_spreadable_elems(elems : @list.List[SpreadableElem]) -> DecisionCounts {
  let mut acc = DecisionCounts::empty()
  elems.each(fn(e) {
    match e {
      SpreadableElem::Regular(expr) => acc = acc.add(count_expr(expr))
      SpreadableElem::Spread(expr~, ..) => acc = acc.add(count_expr(expr))
    }
  })
  acc
}

///|
/// 统计字符串插值元素。
///
/// `InterpElem` 有三种：
/// - `Literal` —— 纯文本，无决策点
/// - `Expr` —— 已解析的表达式，直接遍历
/// - `Source` —— **只存源码字符串**（`@tokens.InterpSource`），
///   需要二次解析才能得到 AST
///
/// 忽略 `Source` 会漏掉 `"\{if x > 0 { 1 } else { 2 } }"` 这类插值里的决策点，
/// 所以这里对 `Source` 做二次解析。
fn count_interp_elems(elems : @list.List[@syntax.InterpElem]) -> DecisionCounts {
  let mut acc = DecisionCounts::empty()
  elems.each(fn(e) {
    match e {
      @syntax.InterpElem::Expr(expr~, ..) => acc = acc.add(count_expr(expr))
      @syntax.InterpElem::Source(src) =>
        acc = acc.add(count_source_snippet(src.source))
      _ => ()
    }
  })
  acc
}

///|
/// 统计一段源码片段里的决策点（用于字符串插值的 `Source` 元素）。
///
/// `InterpSource` 只保存源码文本而非 AST，需要重新解析。但
/// `@parser.parse_string` 只接受**顶层声明**，不接受裸表达式
/// （`if x > 0 { 1 } else { 2 }` 会报 "Unexpected token `if`"），
/// 所以这里把片段包成一个函数体再解析。
///
/// 解析失败时返回空计数 —— 保守策略，避免因解析失败产生错误的高复杂度值。
fn count_source_snippet(source : String) -> DecisionCounts {
  // 包成函数，让片段成为合法的顶层声明
  let wrapped = "fn __interp__() -> Unit { " + source + " }"
  let (items, reports) = @parser.parse_string(wrapped, name="interp")
  if reports.length() > 0 {
    return DecisionCounts::empty()
  }
  let mut acc = DecisionCounts::empty()
  items.each(fn(item) {
    match item {
      Impl::TopFuncDef(decl_body~, ..) =>
        match decl_body {
          DeclBody::DeclBody(expr~) => acc = acc.add(count_expr(expr))
          _ => ()
        }
      _ => ()
    }
  })
  acc
}

///|
/// 统计多行字符串元素。
///
/// `MultilineStringElem::Interp` 内嵌的是 `InterpElem` 列表，需递归。
fn count_multiline_string_elems(
  elems : @list.List[@syntax.MultilineStringElem],
) -> DecisionCounts {
  let mut acc = DecisionCounts::empty()
  elems.each(fn(e) {
    match e {
      @syntax.MultilineStringElem::Interp(inner) =>
        acc = acc.add(count_interp_elems(inner))
      _ => ()
    }
  })
  acc
}

///|
/// 统计构造器调用的参数。
///
/// `ConstructorExtraInfo` 只描述构造器限定名（`TypeName` / `Package` 等），
/// **不含参数表达式** —— 构造器调用的实参在 `Expr::Constr` 之外已由
/// `Expr::Apply` 覆盖。所以这里不产生决策点。
fn count_constr(constr : @syntax.Constructor) -> DecisionCounts {
  ignore(constr)
  DecisionCounts::empty()
}

///|
/// 统计静态断言。
///
/// `StaticAssertion` 是结构体（`ty` / `trait_` / `loc` / `msg`），
/// 只含类型与 trait 约束，不含表达式，因此不产生决策点。
fn count_static_assertions(
  asserts : @list.List[StaticAssertion],
) -> DecisionCounts {
  ignore(asserts)
  DecisionCounts::empty()
}

///|
/// 统计列表推导的迭代子句。
///
/// `ListComprehensionKind` 只有 `Foreach` 与 `For` 两种（都会产生新路径，按循环计）。
/// `if` 过滤子句不在 kind 里，而是由 `Expr::ListComprehension` 的 `guard_` 字段
/// 单独承载 —— 那里已经按分支计。
fn count_list_comprehension_kind(
  kind : @syntax.ListComprehensionKind,
) -> DecisionCounts {
  match kind {
    @syntax.ListComprehensionKind::Foreach(
      patterns~,
      expr~,
      init~,
      continue_block~,
    ) => {
      ignore(patterns)
      one_loop()
      .add(count_expr(expr))
      .add(count_binder_exprs(init))
      .add(count_binder_exprs(continue_block))
    }
    @syntax.ListComprehensionKind::For(
      binders~,
      condition~,
      continue_block~,
      ..
    ) =>
      one_loop()
      .add(count_binder_exprs(binders))
      .add(count_optional_logical(condition))
      .add(count_binder_exprs(continue_block))
  }
}
