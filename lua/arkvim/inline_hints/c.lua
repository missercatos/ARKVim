-- arkvim/inline_hints/c.lua — C 标准库头文件 / 函数旁的内联提示
--
-- * #include <stdio.h> 之类在头文件后显示中文库说明
-- * 标准库函数调用（标识符后面跟 "("）显示 "[所属库] 功能说明"
-- * 跳过注释、字符串、字符字面量，以及 obj.foo()/p->foo() 这样的成员访问

local HEADERS = {
  ["assert.h"] = "断言",
  ["complex.h"] = "复数运算",
  ["ctype.h"] = "字符分类与转换",
  ["errno.h"] = "错误码",
  ["fenv.h"] = "浮点环境控制",
  ["float.h"] = "浮点类型范围限制",
  ["inttypes.h"] = "定宽整数格式化与转换",
  ["iso646.h"] = "替代逻辑运算符宏",
  ["limits.h"] = "整数类型范围限制",
  ["locale.h"] = "本地化",
  ["math.h"] = "数学函数",
  ["setjmp.h"] = "非局部跳转",
  ["signal.h"] = "信号处理",
  ["stdalign.h"] = "内存对齐宏",
  ["stdarg.h"] = "可变参数",
  ["stdatomic.h"] = "原子操作",
  ["stdbool.h"] = "布尔类型宏",
  ["stdckdint.h"] = "整数溢出检查（C23）",
  ["stddef.h"] = "常用类型与宏",
  ["stdint.h"] = "定宽整数类型",
  ["stdio.h"] = "标准输入输出",
  ["stdlib.h"] = "通用工具（内存/转换/随机/退出）",
  ["stdnoreturn.h"] = "不返回函数宏",
  ["string.h"] = "字符串与内存操作",
  ["tgmath.h"] = "泛型数学宏",
  ["threads.h"] = "线程与同步",
  ["time.h"] = "日期与时间",
  ["uchar.h"] = "Unicode 字符",
  ["wchar.h"] = "宽字符与宽 I/O",
  ["wctype.h"] = "宽字符分类与转换",
}

local FUNCS = {}

---@param header string
---@param list table<string, string>
local function add(header, list)
  for name, desc in pairs(list) do
    FUNCS[name] = { header = header, desc = desc }
  end
end

add("stdio.h", {
  printf = "格式化输出到标准输出",
  fprintf = "格式化输出到指定文件流",
  sprintf = "格式化输出到字符串",
  snprintf = "格式化输出到字符串（限制长度）",
  vprintf = "用 va_list 格式化输出到标准输出",
  vfprintf = "用 va_list 格式化输出到文件流",
  vsprintf = "用 va_list 格式化输出到字符串",
  vsnprintf = "用 va_list 格式化输出到字符串（限制长度）",
  scanf = "从标准输入格式化读取",
  fscanf = "从文件流格式化读取",
  sscanf = "从字符串格式化读取",
  vscanf = "用 va_list 从标准输入格式化读取",
  vfscanf = "用 va_list 从文件流格式化读取",
  vsscanf = "用 va_list 从字符串格式化读取",
  fopen = "打开文件",
  freopen = "重新打开文件/重定向流",
  fclose = "关闭文件流",
  fflush = "刷新文件流缓冲区",
  fread = "从文件流读取数据块",
  fwrite = "向文件流写入数据块",
  fgetc = "读取一个字符",
  getc = "读取一个字符",
  getchar = "从标准输入读取一个字符",
  fgets = "读取一行到缓冲区",
  fputc = "写入一个字符",
  putc = "写入一个字符",
  putchar = "向标准输出写入一个字符",
  fputs = "写入字符串到文件流",
  puts = "输出字符串到标准输出并换行",
  ungetc = "将字符退回流中",
  fseek = "移动文件读写位置",
  ftell = "获取当前文件读写位置",
  rewind = "将文件位置重置到开头",
  fgetpos = "保存当前文件位置",
  fsetpos = "恢复保存的文件位置",
  feof = "检查文件流是否到达文件尾",
  ferror = "检查文件流是否发生错误",
  clearerr = "清除文件流的错误/EOF 标志",
  perror = "输出错误信息到标准错误",
  remove = "删除文件",
  rename = "重命名文件",
  tmpfile = "创建临时文件",
  tmpnam = "生成临时文件名",
  setbuf = "设置文件流缓冲区",
  setvbuf = "设置文件流缓冲模式与缓冲区",
})

add("stdlib.h", {
  malloc = "分配堆内存块",
  calloc = "分配并清零数组内存",
  realloc = "重新调整已分配内存大小",
  free = "释放堆内存",
  aligned_alloc = "分配指定对齐方式的内存",
  abort = "异常终止程序",
  exit = "正常退出程序",
  _Exit = "立即终止程序（不清理）",
  atexit = "注册退出前调用的函数",
  at_quick_exit = "注册快速退出前调用的函数",
  quick_exit = "快速退出程序",
  getenv = "获取环境变量",
  system = "执行系统命令",
  atoi = "字符串转 int",
  atol = "字符串转 long",
  atoll = "字符串转 long long",
  atof = "字符串转 double",
  strtol = "字符串转 long（可指定进制）",
  strtoll = "字符串转 long long（可指定进制）",
  strtoul = "字符串转 unsigned long（可指定进制）",
  strtoull = "字符串转 unsigned long long（可指定进制）",
  strtof = "字符串转 float",
  strtod = "字符串转 double",
  strtold = "字符串转 long double",
  rand = "生成伪随机数",
  srand = "设置随机数种子",
  qsort = "快速排序",
  bsearch = "二分查找",
  abs = "整数绝对值",
  labs = "long 绝对值",
  llabs = "long long 绝对值",
  div = "整数除法及余数",
  ldiv = "long 除法及余数",
  lldiv = "long long 除法及余数",
  mblen = "计算多字节字符长度",
  mbtowc = "多字节字符转宽字符",
  wctomb = "宽字符转多字节字符",
  mbstowcs = "多字节字符串转宽字符串",
  wcstombs = "宽字符串转多字节字符串",
})

add("string.h", {
  memcpy = "复制内存块（不重叠）",
  memmove = "复制内存块（可重叠）",
  memset = "填充内存块",
  memcmp = "比较内存块",
  memchr = "在内存块中查找字节",
  strcpy = "复制字符串",
  strncpy = "复制字符串（限制长度）",
  strcat = "拼接字符串",
  strncat = "拼接字符串（限制长度）",
  strcmp = "比较字符串",
  strncmp = "比较字符串（限制长度）",
  strcoll = "按当前区域比较字符串",
  strxfrm = "转换字符串以适应当前区域比较",
  strchr = "查找字符首次出现位置",
  strrchr = "查找字符最后一次出现位置",
  strstr = "查找子串",
  strtok = "按分隔符切分字符串",
  strlen = "计算字符串长度",
  strerror = "错误码转错误信息字符串",
  strspn = "计算前缀中属于字符集的长度",
  strcspn = "计算前缀中不属于字符集的长度",
  strpbrk = "查找任意字符首次出现位置",
  strdup = "复制字符串到堆内存（C23/POSIX）",
})

add("math.h", {
  sin = "正弦",
  cos = "余弦",
  tan = "正切",
  asin = "反正弦",
  acos = "反余弦",
  atan = "反正切",
  atan2 = "两参数反正切（象限）",
  sinh = "双曲正弦",
  cosh = "双曲余弦",
  tanh = "双曲正切",
  asinh = "反双曲正弦",
  acosh = "反双曲余弦",
  atanh = "反双曲正切",
  exp = "e 的幂",
  exp2 = "2 的幂",
  expm1 = "e^x - 1（x 很小时更精确）",
  log = "自然对数",
  log10 = "常用对数（底 10）",
  log2 = "以 2 为底对数",
  log1p = "ln(1+x)（x 很小时更精确）",
  pow = "幂运算",
  sqrt = "平方根",
  cbrt = "立方根",
  hypot = "直角边求斜边 √(x²+y²)",
  ceil = "向上取整",
  floor = "向下取整",
  trunc = "向零取整",
  round = "四舍五入取整",
  lround = "四舍五入取整为 long",
  llround = "四舍五入取整为 long long",
  nearbyint = "舍入到整数（按当前舍入模式）",
  rint = "舍入到整数（按当前舍入模式）",
  lrint = "舍入为 long",
  llrint = "舍入为 long long",
  fmod = "浮点取余",
  remainder = "IEEE 余数",
  remquo = "余数及商低位",
  copysign = "复制符号位",
  fabs = "浮点绝对值",
  fma = "融合乘加 a*b+c",
  fmax = "两浮点数较大值",
  fmin = "两浮点数较小值",
  fdim = "两数正差 max(x-y,0)",
  nan = "生成 NaN",
  nextafter = "相邻可表示浮点数",
  nexttoward = "朝指定方向的下一个浮点数",
  isnan = "判断是否为 NaN",
  isinf = "判断是否为无穷大",
  isfinite = "判断是否为有限值",
  isnormal = "判断是否为规格化数",
  signbit = "判断浮点数符号",
  fpclassify = "分类浮点数类型",
  frexp = "将浮点数分解为尾数和指数",
  ldexp = "尾数和指数合成为浮点数",
  modf = "拆分整数部分和小数部分",
  scalbn = "浮点数乘以 2 的幂",
  ilogb = "提取浮点数二进制指数",
  logb = "提取浮点数对数指数",
  tgamma = "伽马函数 Γ(x)",
  lgamma = "伽马函数对数 ln|Γ(x)|",
  erf = "误差函数",
  erfc = "互补误差函数 1-erf(x)",
})

add("time.h", {
  time = "获取当前时间戳",
  difftime = "计算两个时间之差（秒）",
  mktime = "分解时间转时间戳",
  gmtime = "时间戳转 UTC 分解时间",
  localtime = "时间戳转本地分解时间",
  strftime = "按格式输出时间字符串",
  asctime = "分解时间转字符串",
  ctime = "时间戳转字符串",
  clock = "获取程序 CPU 时间",
  timespec_get = "获取指定时钟时间",
})

add("ctype.h", {
  isalnum = "是否为字母或数字",
  isalpha = "是否为字母",
  isblank = "是否为空白字符（空格/制表）",
  iscntrl = "是否为控制字符",
  isdigit = "是否为数字字符",
  isgraph = "是否为可显示非空白字符",
  islower = "是否为小写字母",
  isprint = "是否为可打印字符",
  ispunct = "是否为标点字符",
  isspace = "是否为空白字符",
  isupper = "是否为大写字母",
  isxdigit = "是否为十六进制数字字符",
  tolower = "字母转小写",
  toupper = "字母转大写",
})

add("stdarg.h", {
  va_start = "初始化可变参数列表",
  va_arg = "读取下一个可变参数",
  va_end = "结束可变参数访问",
  va_copy = "复制可变参数列表",
})

add("assert.h", {
  assert = "断言条件；失败则中止",
  static_assert = "编译期断言（C11 宏）",
})

add("setjmp.h", {
  setjmp = "保存当前调用环境",
  longjmp = "跳回已保存的调用环境",
})

add("signal.h", {
  signal = "注册信号处理函数",
  raise = "向当前进程发送信号",
})

add("locale.h", {
  setlocale = "设置/查询本地化环境",
  localeconv = "获取本地化格式信息",
})

add("stddef.h", {
  offsetof = "计算结构体成员偏移量",
})

add("inttypes.h", {
  imaxabs = "intmax_t 绝对值",
  imaxdiv = "intmax_t 除法及余数",
  strtoimax = "字符串转 intmax_t",
  strtoumax = "字符串转 uintmax_t",
  wcstoimax = "宽字符串转 intmax_t",
  wcstoumax = "宽字符串转 uintmax_t",
})

add("wchar.h", {
  wcslen = "计算宽字符串长度",
  wcscpy = "复制宽字符串",
  wcsncpy = "复制宽字符串（限制长度）",
  wcscat = "拼接宽字符串",
  wcsncat = "拼接宽字符串（限制长度）",
  wcscmp = "比较宽字符串",
  wcsncmp = "比较宽字符串（限制长度）",
  wcsstr = "查找宽子串",
  wcschr = "查找宽字符首次出现位置",
  wcsrchr = "查找宽字符最后一次出现位置",
  wcstok = "按分隔符切分宽字符串",
  wcscoll = "按当前区域比较宽字符串",
  wcsxfrm = "转换宽字符串以适应当前区域比较",
  wcsftime = "按格式输出宽字符时间字符串",
  wcstol = "宽字符串转 long",
  wcstoll = "宽字符串转 long long",
  wcstoul = "宽字符串转 unsigned long",
  wcstoull = "宽字符串转 unsigned long long",
  wcstof = "宽字符串转 float",
  wcstod = "宽字符串转 double",
  wcstold = "宽字符串转 long double",
  wmemcpy = "复制宽字符内存块",
  wmemmove = "复制宽字符内存块（可重叠）",
  wmemset = "填充宽字符内存块",
  wmemcmp = "比较宽字符内存块",
  wmemchr = "在宽字符内存块中查找字符",
  wprintf = "格式化输出宽字符到标准输出",
  fwprintf = "格式化输出宽字符到文件流",
  swprintf = "格式化输出宽字符到宽字符串",
  wscanf = "从标准输入格式化读取宽字符",
  fwscanf = "从文件流格式化读取宽字符",
  swscanf = "从宽字符串格式化读取宽字符",
  fgetwc = "读取一个宽字符",
  fputwc = "写入一个宽字符",
  fgetws = "读取一行宽字符到缓冲区",
  fputws = "写入宽字符串到文件流",
  getwc = "读取一个宽字符",
  putwc = "写入一个宽字符",
  getwchar = "从标准输入读取一个宽字符",
  putwchar = "向标准输出写入一个宽字符",
  ungetwc = "将宽字符退回流中",
  fwide = "设置/查询流的宽字符方向",
  btowc = "单字节字符转宽字符",
  wctob = "宽字符转单字节字符",
  mbrtowc = "多字节字符转宽字符（带状态）",
  wcrtomb = "宽字符转多字节字符（带状态）",
  mbsrtowcs = "多字节字符串转宽字符串（可重启）",
  wcsrtombs = "宽字符串转多字节字符串（可重启）",
})

add("wctype.h", {
  iswalpha = "宽字符是否为字母",
  iswdigit = "宽字符是否为数字",
  iswspace = "宽字符是否为空白",
  iswupper = "宽字符是否为大写字母",
  iswlower = "宽字符是否为小写字母",
  iswalnum = "宽字符是否为字母或数字",
  iswpunct = "宽字符是否为标点",
  iswprint = "宽字符是否可打印",
  iswgraph = "宽字符是否为可显示非空白字符",
  iswcntrl = "宽字符是否为控制字符",
  iswblank = "宽字符是否为空白字符",
  iswxdigit = "宽字符是否为十六进制数字",
  towlower = "宽字符转小写",
  towupper = "宽字符转大写",
  wctype = "获取宽字符分类规则",
  iswctype = "按分类规则判断宽字符",
  towctrans = "按转换规则转换宽字符",
  wctrans = "获取宽字符转换规则",
})

add("complex.h", {
  cabs = "复数模",
  cacos = "复数反余弦",
  casin = "复数反正弦",
  catan = "复数反正切",
  ccos = "复数余弦",
  csin = "复数正弦",
  ctan = "复数正切",
  cacosh = "复数反双曲余弦",
  casinh = "复数反双曲正弦",
  catanh = "复数反双曲正切",
  ccosh = "复数双曲余弦",
  csinh = "复数双曲正弦",
  ctanh = "复数双曲正切",
  cexp = "复数指数",
  clog = "复数自然对数",
  cpow = "复数幂",
  csqrt = "复数平方根",
  carg = "复数辐角",
  cimag = "复数虚部",
  conj = "复共轭",
  cproj = "复数投影到黎曼球",
  creal = "复数实部",
})

add("fenv.h", {
  feclearexcept = "清除浮点异常标志",
  fegetexceptflag = "获取浮点异常标志",
  feraiseexcept = "触发浮点异常",
  fesetexceptflag = "恢复浮点异常标志",
  fetestexcept = "测试浮点异常标志",
  fegetround = "获取浮点舍入模式",
  fesetround = "设置浮点舍入模式",
  fegetenv = "保存浮点环境",
  feholdexcept = "保存浮点环境并屏蔽异常",
  fesetenv = "恢复浮点环境",
  feupdateenv = "恢复浮点环境并保留异常",
})

add("uchar.h", {
  mbrtoc16 = "多字节字符转 UTF-16 字符",
  c16rtomb = "UTF-16 字符转多字节",
  mbrtoc32 = "多字节字符转 UTF-32 字符",
  c32rtomb = "UTF-32 字符转多字节",
})

add("threads.h", {
  thrd_create = "创建线程",
  thrd_join = "等待线程结束",
  thrd_exit = "退出当前线程",
  thrd_current = "获取当前线程 ID",
  thrd_equal = "比较线程 ID",
  thrd_sleep = "线程休眠",
  thrd_yield = "让出 CPU",
  mtx_init = "初始化互斥锁",
  mtx_destroy = "销毁互斥锁",
  mtx_lock = "加锁",
  mtx_trylock = "尝试加锁",
  mtx_timedlock = "限时加锁",
  mtx_unlock = "解锁",
  cnd_init = "初始化条件变量",
  cnd_destroy = "销毁条件变量",
  cnd_signal = "唤醒一个等待线程",
  cnd_broadcast = "唤醒所有等待线程",
  cnd_wait = "等待条件变量",
  cnd_timedwait = "限时等待条件变量",
  tss_create = "创建线程局部存储键",
  tss_get = "获取线程局部存储值",
  tss_set = "设置线程局部存储值",
  tss_delete = "删除线程局部存储键",
})

add("stdatomic.h", {
  atomic_init = "初始化原子对象",
  atomic_load = "原子读取",
  atomic_store = "原子写入",
  atomic_exchange = "原子交换",
  atomic_compare_exchange_strong = "原子比较并交换（强）",
  atomic_compare_exchange_weak = "原子比较并交换（弱）",
  atomic_fetch_add = "原子加并返回旧值",
  atomic_fetch_sub = "原子减并返回旧值",
  atomic_fetch_or = "原子按位或并返回旧值",
  atomic_fetch_xor = "原子按位异或并返回旧值",
  atomic_fetch_and = "原子按位与并返回旧值",
  atomic_flag_test_and_set = "原子测试并设置标志",
  atomic_flag_clear = "原子清除标志",
  atomic_thread_fence = "线程内存屏障",
  atomic_signal_fence = "信号内存屏障",
})

add("stdckdint.h", {
  ckd_add = "带溢出检查的加法",
  ckd_sub = "带溢出检查的减法",
  ckd_mul = "带溢出检查的乘法",
})

local M = {}

local function is_ident_start(c)
  return (c >= "A" and c <= "Z") or (c >= "a" and c <= "z") or c == "_"
end

local function is_ident_char(c)
  return is_ident_start(c) or (c >= "0" and c <= "9")
end

---@param ctx { buf: integer, from: integer, to: integer, lines: string[] }
function M.scan(ctx)
  local out = {}
  local lines = vim.api.nvim_buf_get_lines(ctx.buf, 0, ctx.to, false)
  local in_block = false
  for lnum, line in ipairs(lines) do
    local emit = lnum >= ctx.from
    local n = #line
    local handled_include = false
    if not in_block then
      local include_pattern = '^%s*#%s*include%s*[<"]([^>"]+)[>"]'
      local header = line:match(include_pattern)
      if header then
        local _, last = line:find('#%s*include%s*[<"]([^>"]+)[>"]')
        if emit and last and HEADERS[header] then
          out[#out + 1] = { lnum = lnum, col = last, text = HEADERS[header] }
        end
        handled_include = true
      end
    end
    if not handled_include then
      local i = 1
      while i <= n do
        if in_block then
          local _, e = line:find("*/", i, true)
          if not e then
            break
          end
          in_block = false
          i = e + 1
        else
          local c = line:sub(i, i)
          local c2 = line:sub(i, i + 1)
          if c2 == "//" then
            break
          elseif c2 == "/*" then
            in_block = true
            i = i + 2
          elseif c == '"' or c == "'" then
            local quote = c
            i = i + 1
            while i <= n do
              local ch = line:sub(i, i)
              if ch == "\\" then
                i = i + 2
              elseif ch == quote then
                i = i + 1
                break
              else
                i = i + 1
              end
            end
          elseif is_ident_start(c) then
            local start = i
            local j = i + 1
            while j <= n and is_ident_char(line:sub(j, j)) do
              j = j + 1
            end
            if emit then
              local name = line:sub(start, j - 1)
              local info = FUNCS[name]
              if info then
                local k = j
                while k <= n and line:sub(k, k):match("%s") do
                  k = k + 1
                end
                local p = start - 1
                while p >= 1 and line:sub(p, p):match("%s") do
                  p = p - 1
                end
                local pc = p >= 1 and line:sub(p, p) or ""
                local is_member = pc == "."
                  or (pc == ">" and p >= 2 and line:sub(p - 1, p - 1) == "-")
                if line:sub(k, k) == "(" and not is_member then
                  out[#out + 1] = {
                    lnum = lnum,
                    col = j - 1,
                    text = "[" .. info.header .. "] " .. info.desc,
                  }
                end
              end
            end
            i = j
          else
            i = i + 1
          end
        end
      end
    end
  end
  return out
end

return M
