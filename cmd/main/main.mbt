///|
/// mooncomplex CLI —— 分析 MoonBit 源码的圈复杂度。
///
/// ## 用法
///
/// ```bash
/// # 分析整个项目（默认当前目录）
/// moon run cmd/main
///
/// # 分析指定路径（目录或文件）
/// moon run cmd/main -- src
/// moon run cmd/main -- src/parser/token.mbt
///
/// # 只看超过阈值的函数（CI 门禁）
/// moon run cmd/main -- --threshold 10 src
///
/// # 输出 JSON（便于接入 CI）
/// moon run cmd/main -- --json src
///
/// # 按复杂度降序排列
/// moon run cmd/main -- --sort src
///
/// # 显示决策点明细
/// moon run cmd/main -- --verbose src
/// ```
///
/// ## 退出码
///
/// | 码 | 含义 |
/// |---|---|
/// | 0 | 成功，且没有函数超过阈值 |
/// | 1 | 有函数超过阈值（用于 CI 门禁） |
/// | 2 | 用法错误或文件读取失败 |

///|
/// 命令行选项。
struct Options {
  /// 待分析的路径
  path : String
  /// 复杂度阈值，超过则退出码 1。0 表示不设阈值。
  threshold : Int32
  /// 是否输出 JSON
  json : Bool
  /// 是否按复杂度降序排列
  sort : Bool
  /// 是否显示决策点明细
  verbose : Bool
}

///|
/// 默认选项。
fn default_options() -> Options {
  { path: ".", threshold: 0, json: false, sort: false, verbose: false, }
}

///|
/// 用法说明文本。
fn usage() -> String {
  "mooncomplex - MoonBit 圈复杂度分析器\n" +
  "\n" +
  "用法:\n" +
  "  moon run cmd/main -- [选项] [路径]\n" +
  "\n" +
  "选项:\n" +
  "  --threshold N   复杂度阈值，超过则退出码 1（默认不设）\n" +
  "  --json          输出 JSON 格式\n" +
  "  --sort          按复杂度降序排列\n" +
  "  --verbose       显示决策点明细\n" +
  "  -h, --help      显示本帮助\n" +
  "\n" +
  "路径可以是目录或文件，默认为当前目录。\n" +
  "\n" +
  "退出码: 0 = 通过, 1 = 有函数超阈值, 2 = 用法错误或读取失败"
}

///|
/// 单个文件的分析结果。
struct FileResult {
  path : String
  results : Array[@lib.FunctionComplexity]
}

///|
fn main {
  let args = @env.args()
  // 跳过可执行文件名
  let rest : Array[String] = []
  for i = 1; i < args.length(); i = i + 1 {
    rest.push(args[i])
  }
  match parse_args(rest) {
    None => {
      println(usage())
      @env.exit(2)
    }
    Some(opts) =>
      if opts.path == "--help" {
        println(usage())
      } else {
        run(opts) catch {
          _ => {
            println(
              "错误: 文件系统操作失败（路径不存在或无权限）",
            )
            @env.exit(2)
          }
        }
      }
  }
}

///|
/// 解析命令行参数。
///
/// 返回 `None` 表示用法错误（未知选项、缺参数值等）。
fn parse_args(args : Array[String]) -> Options? {
  let mut opts = default_options()
  let mut path_set = false
  let mut i = 0
  while i < args.length() {
    let arg = args[i]
    if arg == "--help" || arg == "-h" {
      return Some({ ..opts, path: "--help", })
    } else if arg == "--json" {
      opts = { ..opts, json: true, }
    } else if arg == "--sort" {
      opts = { ..opts, sort: true, }
    } else if arg == "--verbose" {
      opts = { ..opts, verbose: true, }
    } else if arg == "--threshold" {
      // 需要下一个参数作为阈值
      if i + 1 >= args.length() {
        println("错误: --threshold 需要一个数值参数")
        return None
      }
      match parse_int(args[i + 1]) {
        Some(n) => {
          opts = { ..opts, threshold: n, }
          i = i + 1
        }
        None => {
          println(
            "错误: --threshold 的参数不是合法整数: " + args[i + 1],
          )
          return None
        }
      }
    } else if arg.has_prefix("--") {
      println("错误: 未知选项 " + arg)
      return None
    } else {
      // 位置参数：路径
      if path_set {
        println("错误: 只能指定一个路径")
        return None
      }
      opts = { ..opts, path: arg, }
      path_set = true
    }
    i = i + 1
  }
  Some(opts)
}

///|
/// 解析整数，失败返回 `None`。
fn parse_int(s : String) -> Int32? {
  let mut result = 0
  let mut has_digit = false
  let mut negative = false
  let mut start = 0
  if s.length() > 0 && (s[0] == '-' || s[0] == '+') {
    negative = s[0] == '-'
    start = 1
  }
  for i = start; i < s.length(); i = i + 1 {
    let c = s[i]
    if c >= '0' && c <= '9' {
      result = result * 10 + (c.to_int() - 48)
      has_digit = true
    } else {
      return None
    }
  }
  if has_digit {
    Some(if negative { -result } else { result })
  } else {
    None
  }
}

///|
/// 执行分析并输出结果。
fn run(opts : Options) -> Unit raise @fs.IOError {
  let files = collect_files(opts.path)
  if files.length() == 0 {
    println("错误: 没有找到 .mbt 文件: " + opts.path)
    @env.exit(2)
  }
  // 逐文件分析
  let all : Array[FileResult] = []
  for path in files {
    let source = @fs.read_file_to_string(path) catch {
      _ => {
        println("警告: 无法读取 " + path)
        continue
      }
    }
    all.push({ path, results: @lib.analyze_source(source), })
  }
  // 汇总
  let mut total_funcs = 0
  let mut max_cc = 0
  let mut over = 0
  for f in all {
    for r in f.results {
      total_funcs = total_funcs + 1
      if r.complexity > max_cc {
        max_cc = r.complexity
      }
      if opts.threshold > 0 && r.complexity > opts.threshold {
        over = over + 1
      }
    }
  }
  if opts.json {
    print_json(all, opts, total_funcs, max_cc, over)
  } else {
    print_text(all, opts, total_funcs, max_cc, over)
  }
  // 门禁：超阈值则退出码 1
  if opts.threshold > 0 && over > 0 {
    @env.exit(1)
  }
}

///|
/// 文本格式输出。
fn print_text(
  all : Array[FileResult],
  opts : Options,
  total_funcs : Int32,
  max_cc : Int32,
  over : Int32,
) -> Unit {
  // 收集所有函数，用于排序
  let rows : Array[(String, @lib.FunctionComplexity)] = []
  for f in all {
    for r in f.results {
      rows.push((f.path, r))
    }
  }
  if opts.sort {
    rows.sort_by(fn(a, b) { b.1.complexity - a.1.complexity })
  }
  for row in rows {
    let (path, r) = row
    if opts.threshold > 0 && r.complexity <= opts.threshold {
      // 低于阈值的不显示（配合 --threshold 用作门禁）
      continue
    }
    let mark = if opts.threshold > 0 && r.complexity > opts.threshold {
      "!"
    } else {
      " "
    }
    println(mark + " " + path + ":" + r.name + "  " + r.complexity.to_string())
    if opts.verbose {
      let d = r.decisions
      println(
        "      branches=" +
        d.branches.to_string() +
        " loops=" +
        d.loops.to_string() +
        " match=" +
        d.match_cases.to_string() +
        " catch=" +
        d.catch_cases.to_string() +
        " guard=" +
        d.guards.to_string() +
        " logical=" +
        d.logical_ops.to_string(),
      )
    }
  }
  println("")
  println(
    "函数总数: " +
    total_funcs.to_string() +
    "  最高复杂度: " +
    max_cc.to_string(),
  )
  if opts.threshold > 0 {
    println(
      "阈值: " + opts.threshold.to_string() + "  超标: " + over.to_string(),
    )
  }
}

///|
/// JSON 格式输出，便于接入 CI 做结构化处理。
fn print_json(
  all : Array[FileResult],
  opts : Options,
  total_funcs : Int32,
  max_cc : Int32,
  over : Int32,
) -> Unit {
  let sb = StringBuilder()
  sb.write_string("{\n  \"functions\": [\n")
  let mut first = true
  for f in all {
    for r in f.results {
      if !first {
        sb.write_string(",\n")
      }
      first = false
      let d = r.decisions
      sb.write_string("    {")
      sb.write_string("\"path\": \"" + json_escape(f.path) + "\", ")
      sb.write_string("\"name\": \"" + json_escape(r.name) + "\", ")
      sb.write_string("\"complexity\": " + r.complexity.to_string() + ", ")
      sb.write_string("\"decisions\": {")
      sb.write_string("\"branches\": " + d.branches.to_string() + ", ")
      sb.write_string("\"loops\": " + d.loops.to_string() + ", ")
      sb.write_string("\"match_cases\": " + d.match_cases.to_string() + ", ")
      sb.write_string("\"catch_cases\": " + d.catch_cases.to_string() + ", ")
      sb.write_string("\"guards\": " + d.guards.to_string() + ", ")
      sb.write_string("\"logical_ops\": " + d.logical_ops.to_string())
      sb.write_string("}}")
    }
  }
  sb.write_string("\n  ],\n  \"summary\": {")
  sb.write_string("\"total_functions\": " + total_funcs.to_string() + ", ")
  sb.write_string("\"max_complexity\": " + max_cc.to_string() + ", ")
  sb.write_string("\"threshold\": " + opts.threshold.to_string() + ", ")
  sb.write_string("\"over_threshold\": " + over.to_string())
  sb.write_string("}\n}")
  println(sb.to_string())
}

///|
/// JSON 字符串转义。
fn json_escape(s : String) -> String {
  let sb = StringBuilder()
  for c in s {
    match c {
      '"' => sb.write_string("\\\"")
      '\\' => sb.write_string("\\\\")
      '\n' => sb.write_string("\\n")
      '\r' => sb.write_string("\\r")
      '\t' => sb.write_string("\\t")
      _ => sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
/// 收集指定路径下的所有 `.mbt` 文件。
///
/// 跳过隐藏目录与构建产物（`_build` / `target` / `node_modules`）。
/// 若路径是文件则直接返回该文件。
fn collect_files(path : String) -> Array[String] raise @fs.IOError {
  let result : Array[String] = []
  if @fs.is_file(path) {
    if path.has_suffix(".mbt") {
      result.push(path)
    }
    return result
  }
  if !@fs.is_dir(path) {
    return result
  }
  walk_dir(path, result)
  result
}

///|
/// 递归遍历目录收集 `.mbt` 文件。
fn walk_dir(dir : String, out : Array[String]) -> Unit raise @fs.IOError {
  let entries = @fs.read_dir(dir)
  for entry in entries {
    let name = entry.to_string()
    // 跳过隐藏目录与构建产物
    if name.has_prefix(".") ||
      name == "_build" ||
      name == "target" ||
      name == "node_modules" {
      continue
    }
    let full = dir + "/" + name
    if @fs.is_dir(full) {
      walk_dir(full, out)
    } else if name.has_suffix(".mbt") {
      out.push(full)
    }
  }
}
