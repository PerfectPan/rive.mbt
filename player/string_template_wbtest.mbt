///|
fn tpl_describe(
  text : String,
  open~ : String = "${",
  close~ : String = "}",
) -> String {
  let out = StringBuilder()
  for seg in parse_string_template(text, open, close) {
    match seg.kind {
      Literal => {
        out.write_char('<')
        out.write_string(seg.text)
        out.write_char('>')
        continue
      }
      Position => {
        out.write_string("[#")
        out.write_string(seg.index.to_string())
      }
      Next => {
        out.write_string("[+")
        out.write_string(seg.index.to_string())
      }
      Name => {
        out.write_char('[')
        out.write_string(seg.text)
      }
    }
    if seg.spec != "" {
      out.write_char(':')
      out.write_string(seg.spec)
    }
    out.write_char(']')
  }
  out.to_string()
}

///|
fn tpl_arg_number(name : String, value : Double) -> @rive.RivObject {
  rig_obj(176, [(481, @rive.Text(name)), (483, @rive.Float32(value))])
}

///|
fn tpl_arg_string(name : String, value : String) -> @rive.RivObject {
  rig_obj(157, [(481, @rive.Text(name)), (482, @rive.Text(value))])
}

///|
fn tpl_template(open : String, close : String) -> @rive.RivObject {
  rig_obj(177, [(485, @rive.Text(open)), (486, @rive.Text(close))])
}

///|
/// A view model with the string `message`, the number `score` and the string
/// `player`, in that order, then a string per `extra` entry.
fn tpl_vm(
  score : Double,
  player : String,
  message : String,
  extra~ : Array[(String, String)] = [],
) -> Array[@rive.RivObject] {
  let file : Array[@rive.RivObject] = [
    rig_obj(435, [(557, @rive.Text("VM"))]),
    rig_obj(443, [(557, @rive.Text("message"))]),
    rig_obj(431, [(557, @rive.Text("score"))]),
    rig_obj(443, [(557, @rive.Text("player"))]),
  ]
  for item in extra {
    let (name, _) = item
    file.push(rig_obj(443, [(557, @rive.Text(name))]))
  }
  file.push(rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]))
  file.push(
    rig_obj(442, [
      (5, @rive.Uint(0U)),
      (554, @rive.Uint(1U)),
      (575, @rive.Float32(score)),
    ]),
  )
  file.push(
    rig_obj(433, [
      (5, @rive.Uint(0U)),
      (554, @rive.Uint(2U)),
      (561, @rive.Text(player)),
    ]),
  )
  file.push(
    rig_obj(433, [
      (5, @rive.Uint(0U)),
      (554, @rive.Uint(0U)),
      (561, @rive.Text(message)),
    ]),
  )
  for i, item in extra {
    let (_, value) = item
    file.push(
      rig_obj(433, [
        (5, @rive.Uint(0U)),
        (554, @rive.Uint((3 + i).reinterpret_as_uint())),
        (561, @rive.Text(value)),
      ]),
    )
  }
  file
}

///|
/// An artboard whose string custom property `result` reads `message`
/// through converter `converter`.
fn tpl_board(converter : UInt32) -> Array[@rive.RivObject] {
  [
    wb_model_board("Main", 0U),
    rig_obj(2, [(5, @rive.Uint(0U))]),
    rig_obj(130, [
      (4, @rive.Text("result")),
      (5, @rive.Uint(1U)),
      (246, @rive.Text("-")),
    ]),
    wb_model_binding(b"\x00\x00", 0U, property=246U, converter~),
  ]
}

///|
fn tpl_play(file : Array[@rive.RivObject]) -> Player raise {
  let movie = load(invalid_encode(file))
  assert_eq(movie.boards[0].info.warnings, [])
  movie.play(board=0)
}

///|
fn tpl_warnings(file : Array[@rive.RivObject]) -> Array[String] raise {
  let movie = load(invalid_encode(file))
  movie.boards[0].info.warnings
}

///|
fn tpl_result(player : Player) -> String raise {
  match player.component_value("result", 246) {
    Some(@rive.Text(s)) => s
    _ => fail("result is not text")
  }
}

///|
test "string template parsing mirrors the upstream parser" {
  assert_eq(
    tpl_describe("You got ${numerical_score} right"),
    "<You got >[numerical_score]< right>",
  )
  assert_eq(tpl_describe("${a:%.1f}"), "[a:%.1f]")
  assert_eq(tpl_describe("${a}${b}"), "[a][b]")
  assert_eq(tpl_describe("${_a1:x}"), "[_a1:x]")
  // An empty spec is no spec.
  assert_eq(tpl_describe("${a:}"), "[a]")
  assert_eq(tpl_describe(""), "")

  assert_eq(tpl_describe("${1} scored ${0:%.1f}"), "[#1]< scored >[#0:%.1f]")
  assert_eq(tpl_describe("${} and ${}"), "[+0]< and >[+1]")
  assert_eq(tpl_describe("${:%d}"), "[+0:%d]")
  assert_eq(tpl_describe("${01}"), "[#1]")
  // Only empty placeholders count towards ${}.
  assert_eq(tpl_describe("${} ${name} ${5} ${}"), "[+0]< >[name]< >[#5]< >[+1]")
  // Indexes too large for any argument saturate.
  assert_eq(tpl_describe("${99999999999}"), "[#999999999]")
  assert_eq(tpl_describe("${1a}"), "<${1a}>")
  assert_eq(tpl_describe("${-1}"), "<${-1}>")
  // With the same symbol on both sides an empty pair is a placeholder.
  assert_eq(tpl_describe("50%% off", open="%", close="%"), "<50>[+0]< off>")
  assert_eq(tpl_describe("50\\%% off", open="%", close="%"), "<50%% off>")

  assert_eq(tpl_describe("${a b}"), "<${a b}>")
  assert_eq(tpl_describe("${ }"), "<${ }>")
  assert_eq(tpl_describe("${a"), "<${a>")
  assert_eq(tpl_describe("${a:%d"), "<${a:%d>")
  assert_eq(tpl_describe("$a {b}"), "<$a {b}>")
  assert_eq(tpl_describe("${"), "<${>")
  assert_eq(tpl_describe("$"), "<$>")
  assert_eq(tpl_describe("costs $5"), "<costs $5>")
  // UTF-8 passes through untouched.
  assert_eq(tpl_describe("¡Hola ${nombre}! ✓"), "<¡Hola >[nombre]<! ✓>")

  assert_eq(tpl_describe("\\${a}"), "<${a}>")
  assert_eq(tpl_describe("\\\\${a}"), "<\\>[a]")
  assert_eq(tpl_describe("C:\\path\\"), "<C:\\path\\>")
  assert_eq(tpl_describe("\\n"), "<\\n>")
  // Only the whole opening delimiter is escaped.
  assert_eq(tpl_describe("\\$5"), "<\\$5>")

  assert_eq(
    tpl_describe("You got {score} right", open="{", close="}"),
    "<You got >[score]< right>",
  )
  assert_eq(tpl_describe("{a:%.1f}", open="{", close="}"), "[a:%.1f]")
  assert_eq(tpl_describe("\\{a}", open="{", close="}"), "<{a}>")
  assert_eq(tpl_describe("{{a}}", open="{", close="}"), "<{>[a]<}>")
  assert_eq(tpl_describe("{ a } {1}", open="{", close="}"), "<{ a } >[#1]")
  assert_eq(tpl_describe("${a}", open="{", close="}"), "<$>[a]")
  assert_eq(
    tpl_describe("{{a}} {{b:%d}}", open="{{", close="}}"),
    "[a]< >[b:%d]",
  )
  assert_eq(tpl_describe("{a}", open="{{", close="}}"), "<{a}>")
  assert_eq(tpl_describe("{{{a}}}", open="{{", close="}}"), "<{>[a]<}>")
  assert_eq(tpl_describe("\\{{a}}", open="{{", close="}}"), "<{{a}}>")
  assert_eq(
    tpl_describe("%a% of %b:.1f%", open="%", close="%"),
    "[a]< of >[b:.1f]",
  )
  assert_eq(tpl_describe("100% sure", open="%", close="%"), "<100% sure>")
  assert_eq(tpl_describe("\\%a%", open="%", close="%"), "<%a%>")
  // The spec ends at the first closing delimiter.
  assert_eq(tpl_describe("%a:%.1f%", open="%", close="%"), "[a]<.1f%>")
  assert_eq(tpl_describe("<a> & <b>", open="<", close=">"), "[a]< & >[b]")
  assert_eq(tpl_describe("[[a]]", open="[[", close="]]"), "[a]")
  assert_eq(tpl_describe("@@a@@", open="@@", close="@@"), "[a]")

  for
    delimiter in ["${", "{", "}}", "%", "<", "[[", "@@", "~~~~", "!", "`", "$"] {
    assert_true(is_valid_template_delimiter(delimiter))
  }
  for
    delimiter in [
      "", "a", "A", "1", "_", ":", "\\", " ", "\t", "{{{{{", "$a", "«",
    ] {
    assert_false(is_valid_template_delimiter(delimiter))
    // Nothing is a placeholder with an invalid delimiter.
    assert_eq(tpl_describe("${a} {a}", open=delimiter, close="}"), "<${a} {a}>")
    assert_eq(tpl_describe("${a} {a}", close=delimiter), "<${a} {a}>")
  }
  assert_eq(tpl_describe("", open="", close=""), "")

  // Every unterminated `${a:` used to search the rest of the text for a
  // closing delimiter, so a long run of them took quadratic time.
  let malformed = "${a:".repeat(20000)
  assert_eq(tpl_describe(malformed), "<" + malformed + ">")
  // A close after the run still ends the first placeholder. Both strings are
  // built piecewise: concatenating a literal that contains `${` is folded
  // into a JavaScript template string by the JS backend of this toolchain.
  let closed = StringBuilder()
  closed.write_string(malformed)
  closed.write_char('}')
  closed.write_string("${b}")
  let expected = StringBuilder()
  expected.write_string("[a:")
  expected.write_stringview(malformed[4:])
  expected.write_string("][b]")
  assert_eq(tpl_describe(closed.to_string()), expected.to_string())
}

///|
test "string template parsing stops at the segment limit" {
  let segments = parse_string_template("{}".repeat(5000), "{", "}")
  // 4096 placeholders, then the rest of the text as one literal.
  assert_eq(segments.length(), MAX_TEMPLATE_SEGMENTS + 1)
  assert_true(segments[0].kind is Next)
  assert_eq(
    segments[MAX_TEMPLATE_SEGMENTS - 1].index,
    MAX_TEMPLATE_SEGMENTS - 1,
  )
  let rest = segments[MAX_TEMPLATE_SEGMENTS]
  assert_true(rest.kind is Literal)
  assert_eq(rest.text, "{}".repeat(5000 - MAX_TEMPLATE_SEGMENTS))
}

///|
test "string template number formatting mirrors printf on 32-bit floats" {
  let format = format_template_number
  assert_eq(format(7.0, ""), "7")
  assert_eq(format(0.5, ""), "0.5")
  assert_eq(format(-12.25, ""), "-12.25")
  assert_eq(format(1.0 / 3.0, ""), "0.333333")
  assert_eq(format(0.0, ""), "0")
  assert_eq(format(-0.0, ""), "0")
  assert_eq(format(-0.0000001, ""), "0")
  assert_eq(format(1234567.0, ""), "1234567")

  assert_eq(format(3.14159, "%.2f"), "3.14")
  assert_eq(format(3.14159, ".2f"), "3.14")
  assert_eq(format(3.0, "%.0f"), "3")
  assert_eq(format(3.5, "%6.2f"), "  3.50")
  assert_eq(format(3.5, "%-6.1f"), "3.5   ")
  assert_eq(format(3.5, "%+.1f"), "+3.5")
  assert_eq(format(3.5, "% .1f"), " 3.5")
  assert_eq(format(3.5, "%07.2f"), "0003.50")
  assert_eq(format(2.0, "%#.0f"), "2.")
  assert_eq(format(1500000.0, "%e"), "1.500000e+06")
  assert_eq(format(1500000.0, "%.2E"), "1.50E+06")
  assert_eq(format(0.0001, "%g"), "0.0001")
  assert_eq(format(2.5, "%F"), "2.500000")

  // Integers round rather than truncate.
  assert_eq(format(2.5, "%d"), "3")
  assert_eq(format(2.4, "%i"), "2")
  assert_eq(format(-2.5, "%d"), "-3")
  assert_eq(format(42.0, "%05d"), "00042")
  assert_eq(format(42.0, "%-5d"), "42   ")
  assert_eq(format(42.0, "%+d"), "+42")
  assert_eq(format(7.0, "%.3d"), "007")
  assert_eq(format(255.0, "%x"), "ff")
  assert_eq(format(255.0, "%X"), "FF")
  assert_eq(format(255.0, "%#x"), "0xff")
  assert_eq(format(255.0, "%o"), "377")
  assert_eq(format(255.0, "%u"), "255")
  // Unsigned conversions don't wrap negatives around.
  assert_eq(format(-5.0, "%u"), "0")
  assert_eq(format(-5.0, "%x"), "0")
  // Out of range values clamp instead of overflowing.
  assert_eq(format(1.0e30, "%d"), "9000000000000000000")
  assert_eq(format(-1.0e30, "%d"), "-9000000000000000000")

  assert_eq(format(1234567.0, "%,d"), "1,234,567")
  assert_eq(format(-1234.0, "%,d"), "-1,234")
  assert_eq(format(999.0, "%,d"), "999")
  assert_eq(format(1234567.5, "%,.1f"), "1,234,567.5")
  assert_eq(format(1234.0, "%,+d"), "+1,234")
  // Width is applied after the separators, with spaces.
  assert_eq(format(1234.0, "%,8d"), "   1,234")
  assert_eq(format(1234.0, "%,-8d"), "1,234   ")
  assert_eq(format(1234.0, "%,3d"), "1,234")

  // Invalid specs use the default format.
  for
    spec in [
      "%s", "%n", "%p", "%c", "%", "%5", "%dd", "%ld", "%lld", "%*d", "%100d", "%.100f",
      "%#d", "%#u", "%,x", "%,e", "%0,d", "abc", "%%",
    ] {
    assert_eq(format(7.5, spec), "7.5", msg=spec)
  }

  let nan = 0.0 / 0.0
  let inf = 1.0 / 0.0
  assert_eq(format(nan, ""), "nan")
  assert_eq(format(-nan, "%d"), "nan")
  assert_eq(format(inf, "%.1f"), "inf")
  assert_eq(format(-inf, "%,d"), "-inf")
}

///|
test "to string fixed decimals round like printf and keep a negative zero" {
  // printf rounds the exact binary value, halfway to even.
  assert_eq(format_fixed_decimals_f32(-92.5, 0), "-92")
  assert_eq(format_fixed_decimals_f32(2.5, 0), "2")
  assert_eq(format_fixed_decimals_f32(3.5, 0), "4")
  assert_eq(format_fixed_decimals_f32(-0.4, 0), "-0")
  assert_eq(format_fixed_decimals_f32(-0.0, 6), "-0.000000")
  assert_eq(format_fixed_decimals_f32(0.1, 6), "0.100000")
  assert_eq(format_fixed_decimals_f32(1.0e20, 2), "100000002004087734272.00")
  // The template's `%d` still rounds halfway away from zero.
  assert_eq(format_template_number(-2.5, "%d"), "-3")
}

///|
// Mirrors upstream "string template arguments follow their view model
// properties" on the same record layout as assets/string_template.riv.
test "string template arguments follow their view model properties" {
  let file : Array[@rive.RivObject] = [
    tpl_template("{", "}"),
    tpl_arg_number("numerical_score", 0.0),
    wb_model_binding(b"\x00\x01", 0U, property=483U),
    tpl_arg_string("player", ""),
    wb_model_binding(b"\x00\x02", 0U, property=482U),
    ..tpl_vm(7.0, "Ana", "{player} got {0:%d} right"),
    ..tpl_board(0U),
  ]
  let player = tpl_play(file)
  assert_eq(tpl_result(player), "Ana got 7 right")
  player.vm_set_number("score", 8.6)
  player.advance(0.0)
  assert_eq(tpl_result(player), "Ana got 9 right")
  player.vm_set_string("player", "Bo")
  player.advance(0.0)
  assert_eq(tpl_result(player), "Bo got 9 right")
  // The template comes from the view model too.
  player.vm_set_string("message", "{1} has {} points")
  player.advance(0.0)
  assert_eq(tpl_result(player), "Bo has 8.6 points")

  // Another player of the same file keeps the authored instance values.
  let peer = tpl_play(file)
  assert_eq(tpl_result(peer), "Ana got 7 right")
  assert_eq(tpl_result(player), "Bo has 8.6 points")
}

///|
test "a template written after an earlier artboard keeps its arguments and binds" {
  // The model comes first, then an artboard that uses nothing of it, then
  // the template with its argument and bind, then the artboard that uses them.
  let file : Array[@rive.RivObject] = [
    ..tpl_vm(0.0, "abc", "hello {value}"),
    rig_obj(1, [
      (4, @rive.Text("Other")),
      (7, @rive.Float32(10.0)),
      (8, @rive.Float32(10.0)),
    ]),
    tpl_template("{", "}"),
    tpl_arg_string("value", "literal"),
    wb_model_binding(b"\x00\x02", 0U, property=482U),
    ..tpl_board(0U),
  ]
  let movie = load(invalid_encode(file))
  assert_eq(movie.boards.length(), 2)
  assert_eq(movie.boards[1].info.warnings, [])
  let player = movie.play(board=1)
  assert_eq(tpl_result(player), "hello abc")
  player.vm_set_string("player", "updated")
  player.advance(0.0)
  assert_eq(tpl_result(player), "hello updated")
}

///|
test "placeholders resolve by name, position and order and honor delimiters" {
  let args : Array[@rive.RivObject] = [
    tpl_arg_number("score", 7.25),
    tpl_arg_string("player", "Ana"),
  ]
  let file : Array[@rive.RivObject] = [
    tpl_template("{", "}"),
    ..args,
    ..tpl_vm(0.0, "", "{player} scored {0:%.1f} {1} {} {missing} {5}"),
    ..tpl_board(0U),
  ]
  let player = tpl_play(file)
  // `{}` takes the next argument, and placeholders without an argument
  // write nothing.
  assert_eq(tpl_result(player), "Ana scored 7.2 Ana 7.25  ")
  // A spec on a string argument is ignored, and so is a backslash that
  // escapes nothing.
  player.vm_set_string("message", "\\{player} {player:%5d}! C:\\path \\\\ {0}")
  player.advance(0.0)
  assert_eq(tpl_result(player), "{player} Ana! C:\\path \\ 7.25")

  let percent : Array[@rive.RivObject] = [
    tpl_template("%", "%"),
    ..args,
    // A spec stops at the first delimiter, so it cannot start with one.
    ..tpl_vm(0.0, "", "\\%player% %0:d% %1% %a:.1f%"),
    ..tpl_board(0U),
  ]
  assert_eq(tpl_result(tpl_play(percent)), "%player% 7 Ana ")
}

///|
test "binds that only write to the source keep the authored argument values" {
  // Bit 0 without bit 1 is ToSource: DataBind::update never writes them.
  for flags in [1U, 5U, 9U, 13U] {
    let file : Array[@rive.RivObject] = [
      tpl_template("{", "}"),
      tpl_arg_number("x", 3.0),
      wb_model_binding(b"\x00\x01", flags, property=483U),
      tpl_arg_string("u", "Text"),
      wb_model_binding(b"\x00\x02", flags, property=482U),
      ..tpl_vm(8.25, "Lee", "{x}{0}{}/{} {u}"),
      ..tpl_board(0U),
    ]
    let player = tpl_play(file)
    assert_eq(tpl_result(player), "333/Text Text", msg=flags.to_string())
    player.vm_set_number("score", 9.375)
    player.vm_set_string("player", "x")
    player.vm_set_string("message", "{x} and {u} {1} [x]")
    player.advance(0.0)
    assert_eq(tpl_result(player), "3 and Text Text [x]", msg=flags.to_string())
  }
}

///|
test "once binds capture per player and are captured again after a rebind" {
  let file : Array[@rive.RivObject] = [
    tpl_template("{", "}"),
    tpl_arg_number("x", 0.0),
    wb_model_binding(b"\x00\x01", 4U, property=483U),
    tpl_arg_string("u", ""),
    wb_model_binding(b"\x00\x02", 4U, property=482U),
    ..tpl_vm(8.25, "Lee", "{x}{0}{}/{} {u}"),
    ..tpl_board(0U),
  ]
  let player = tpl_play(file)
  assert_eq(tpl_result(player), "8.258.258.25/Lee Lee")
  player.vm_set_number("score", 9.375)
  player.vm_set_string("player", "x")
  // The captured arguments stay; the rest of the template still follows.
  player.vm_set_string("message", "{x} and {u} {1} [x]")
  player.advance(0.0)
  assert_eq(tpl_result(player), "8.25 and Lee Lee [x]")
  player.vm_set_string("message", "again {u} {x:.2f} {0} {u}")
  player.advance(0.0)
  assert_eq(tpl_result(player), "again Lee 8.25 8.25 Lee")

  // Each player captures for itself, from its own instance.
  let peer = tpl_play(file)
  player.vm_set_number("score", -92.5)
  player.advance(0.0)
  assert_eq(tpl_result(peer), "8.258.258.25/Lee Lee")

  // A rebind captures again, from the new instance when it is first read.
  player.reset_view_model(blank=true)
  assert_eq(tpl_result(player), "")
  player.vm_set_string("message", "{x}|{u}|{1}")
  player.advance(0.0)
  // A blank instance holds 0 and empty text; the captures follow it.
  assert_eq(tpl_result(player), "0||")
  player.vm_set_number("score", 5.0)
  player.advance(0.0)
  assert_eq(tpl_result(player), "0||")
  player.reset_view_model()
  assert_eq(tpl_result(player), "8.258.258.25/Lee Lee")
}

///|
test "one converter used by two binds captures separately for each" {
  let file : Array[@rive.RivObject] = [
    tpl_template("{", "}"),
    tpl_arg_string("u", ""),
    wb_model_binding(b"\x00\x02", 4U, property=482U),
    ..tpl_vm(0.0, "one", "{u}"),
    wb_model_board("Main", 0U),
    rig_obj(2, [(5, @rive.Uint(0U))]),
    rig_obj(130, [
      (4, @rive.Text("result")),
      (5, @rive.Uint(1U)),
      (246, @rive.Text("-")),
    ]),
    wb_model_binding(b"\x00\x00", 0U, property=246U, converter=0U),
    rig_obj(130, [
      (4, @rive.Text("copy")),
      (5, @rive.Uint(1U)),
      (246, @rive.Text("-")),
    ]),
    wb_model_binding(b"\x00\x00", 0U, property=246U, converter=0U),
  ]
  let player = tpl_play(file)
  assert_eq(tpl_result(player), "one")
  match player.component_value("copy", 246) {
    Some(@rive.Text(s)) => assert_eq(s, "one")
    _ => fail("copy is not text")
  }
  // One entry per board binding, although both use the same template slot.
  let sites = player.frame.template_once
    .keys()
    .map(fn(key) { key.0 })
    .to_array()
  sites.sort()
  assert_eq(sites, [0, 1])
}

///|
test "argument converters run before the template" {
  // score * 3 through an operation, and score as text through a converter
  // that rounds and removes trailing zeros.
  let file : Array[@rive.RivObject] = [
    rig_obj(500, [(681, @rive.Float32(3.0)), (682, @rive.Uint(2U))]),
    rig_obj(490, [(764, @rive.Uint(3U))]),
    tpl_template("{", "}"),
    tpl_arg_number("x", 0.0),
    wb_model_binding(b"\x00\x01", 0U, property=483U, converter=0U),
    tpl_arg_string("u", ""),
    wb_model_binding(b"\x00\x01", 0U, property=482U, converter=1U),
    ..tpl_vm(8.25, "", "{x} {u}"),
    ..tpl_board(2U),
  ]
  let player = tpl_play(file)
  assert_eq(tpl_result(player), "24.75 8")
  player.vm_set_number("score", -92.5)
  player.advance(0.0)
  assert_eq(tpl_result(player), "-277.5 -92")
}

///|
test "a template inside a converter group expands between the other items" {
  // 0 trims both ends, 1 is the template, 2 removes zeros, 3 runs them in
  // that order.
  let file : Array[@rive.RivObject] = [
    rig_obj(532, [(746, @rive.Uint(3U))]),
    tpl_template("{", "}"),
    tpl_arg_string("u", ""),
    wb_model_binding(b"\x00\x02", 0U, property=482U),
    rig_obj(531, []),
    rig_obj(499, []),
    rig_obj(498, [(679, @rive.Uint(0U))]),
    rig_obj(498, [(679, @rive.Uint(1U))]),
    rig_obj(498, [(679, @rive.Uint(2U))]),
    ..tpl_vm(0.0, "7.50", "  {u}  "),
    ..tpl_board(3U),
  ]
  let player = tpl_play(file)
  assert_eq(tpl_result(player), "7.5")
  let converters = player.vm_store.catalog.converters
  assert_true(converters[3].reaches_template)
  assert_false(converters[0].reaches_template)
  assert_false(converters[3].template_unsupported)
}

///|
test "a bind whose converter leads back to its template runs without one" {
  // 0: the template, 1: a second template, 2: a group holding both.
  let file : Array[@rive.RivObject] = [
    tpl_template("{", "}"),
    tpl_arg_number("x", 0.0),
    wb_model_binding(b"\x00\x01", 0U, property=483U, converter=2U),
    tpl_template("<", ">"),
    tpl_arg_number("y", 0.0),
    wb_model_binding(b"\x00\x01", 0U, property=483U, converter=0U),
    rig_obj(499, []),
    rig_obj(498, [(679, @rive.Uint(0U))]),
    rig_obj(498, [(679, @rive.Uint(1U))]),
    ..tpl_vm(8.25, "", "{x}"),
    ..tpl_board(0U),
  ]
  let player = tpl_play(file)
  let converters = player.vm_store.catalog.converters
  // Both binds lead back to the template they sit on, so neither converts.
  assert_eq(converters[0].template.unwrap().binds[0].converter_id, -1)
  assert_eq(converters[1].template.unwrap().binds[0].converter_id, -1)
  assert_true(converters[2].reaches_template)
  assert_eq(tpl_result(player), "8.25")
}

///|
test "a template chain reports a missing or unsupported converter" {
  let message : Array[@rive.RivObject] = [
    ..tpl_vm(0.0, "abc", "{value}"),
    ..tpl_board(0U),
  ]
  // The argument's bind names a converter that does not exist.
  let missing : Array[@rive.RivObject] = [
    tpl_template("{", "}"),
    tpl_arg_string("value", "lit"),
    wb_model_binding(b"\x00\x02", 0U, property=482U, converter=110U),
    ..message,
  ]
  assert_eq(tpl_warnings(missing), ["DataConverter"])
  // A scripted converter is not supported, directly or inside a group.
  let scripted : Array[@rive.RivObject] = [
    tpl_template("{", "}"),
    tpl_arg_string("value", "lit"),
    wb_model_binding(b"\x00\x02", 0U, property=482U, converter=1U),
    rig_obj(629, []),
    ..message,
  ]
  assert_eq(tpl_warnings(scripted), ["DataConverter"])
  let grouped : Array[@rive.RivObject] = [
    rig_obj(499, []),
    rig_obj(498, [(679, @rive.Uint(1U))]),
    tpl_template("{", "}"),
    tpl_arg_string("value", "lit"),
    wb_model_binding(b"\x00\x02", 0U, property=482U, converter=2U),
    rig_obj(629, []),
    ..message,
  ]
  assert_eq(tpl_warnings(grouped), ["DataConverter"])
  // The value still falls back to what the bind reads.
  let scripted_player = load(invalid_encode(scripted)).play(board=0)
  assert_eq(tpl_result(scripted_player), "abc")

  // Supported converters around a template, and a cycle that only drops the
  // converter, are not defects.
  let ordinary : Array[@rive.RivObject] = [
    rig_obj(499, []),
    rig_obj(498, [(679, @rive.Uint(1U))]),
    tpl_template("{", "}"),
    tpl_arg_string("value", "lit"),
    wb_model_binding(b"\x00\x02", 0U, property=482U),
    rig_obj(532, []),
    ..message,
  ]
  assert_eq(tpl_warnings(ordinary), [])
  assert_eq(tpl_result(load(invalid_encode(ordinary)).play(board=0)), "abc")
  let cyclic : Array[@rive.RivObject] = [
    tpl_template("{", "}"),
    tpl_arg_string("value", "lit"),
    wb_model_binding(b"\x00\x02", 0U, property=482U, converter=1U),
    rig_obj(499, []),
    rig_obj(498, [(679, @rive.Uint(0U))]),
    ..message,
  ]
  assert_eq(tpl_warnings(cyclic), [])
}

///|
test "arguments without a template and missing sources are skipped" {
  let file : Array[@rive.RivObject] = [
    // Arguments that follow no template, or another kind of converter, are
    // discarded without affecting the rest of the file.
    tpl_arg_string("a", "dropped"),
    rig_obj(490, [(764, @rive.Uint(3U))]),
    tpl_arg_string("b", "dropped"),
    wb_model_binding(b"\x00\x02", 0U, property=482U),
    tpl_template("{", "}"),
    tpl_arg_string("u", "Text"),
    // Property 9 does not exist: the argument keeps its own value.
    wb_model_binding(b"\x00\x09", 0U, property=482U),
    ..tpl_vm(8.25, "Lee", "{u} {} {0}"),
    ..tpl_board(1U),
  ]
  let player = tpl_play(file)
  let converters = player.vm_store.catalog.converters
  assert_eq(converters.length(), 2)
  assert_true(converters[0].template is None)
  assert_eq(converters[1].template.unwrap().binds.length(), 1)
  assert_eq(tpl_result(player), "Text Text Text")
  player.vm_set_string("player", "changed")
  player.advance(0.0)
  assert_eq(tpl_result(player), "Text Text Text")
}

///|
test "only string input is a template and an invalid delimiter is literal text" {
  let catalog = extract_vm_catalog(
    [
      tpl_template("{", "}"),
      tpl_arg_string("u", "Text"),
      ..tpl_vm(0.0, "", "{u}"),
    ],
  )
  let store = VmStore::new(catalog)
  let root = store.instantiate_default(0)
  let context : Array[Int32] = [root]
  match apply_converter(store, context, 0, Number(3.0), 0, 0) {
    Text(s) => assert_eq(s, "")
    _ => fail("a number input did not expand to empty text")
  }
  match apply_converter(store, context, 0, Text("{u} {}"), 0, 0) {
    Text(s) => assert_eq(s, "Text Text")
    _ => fail("a string input did not expand")
  }
  let blank = extract_vm_catalog(
    [
      tpl_template("", ""),
      tpl_arg_string("u", "Text"),
      ..tpl_vm(0.0, "", "{u}"),
    ],
  )
  let blank_store = VmStore::new(blank)
  let blank_root = blank_store.instantiate_default(0)
  match apply_converter(blank_store, [blank_root], 0, Text("{u} {}"), 0, 0) {
    Text(s) => assert_eq(s, "{u} {}")
    _ => fail("an invalid delimiter did not keep the text")
  }
}

///|
test "template output, segments and nested work stay bounded" {
  // A string longer than the output cap is cut on a whole character.
  let dolphins = "🐬".repeat(40000)
  let long : Array[@rive.RivObject] = [
    tpl_template("{", "}"),
    tpl_arg_string("u", ""),
    wb_model_binding(b"\x00\x02", 0U, property=482U),
    ..tpl_vm(0.0, "", "{}"),
    ..tpl_board(0U),
  ]
  let player = tpl_play(long)
  for
    (text, expected) in [
      (dolphins, "🐬".repeat(32768)),
      ("a" + dolphins, "a" + "🐬".repeat(32767)),
    ] {
    player.vm_set_string("player", text)
    player.advance(0.0)
    assert_eq(tpl_result(player), expected)
  }

  // Past the segment limit the rest of the template is written as it reads.
  let wide : Array[@rive.RivObject] = [
    tpl_template("{", "}"),
    tpl_arg_string("u", "a"),
    ..tpl_vm(0.0, "", "{}".repeat(5000)),
    ..tpl_board(0U),
  ]
  assert_eq(tpl_result(tpl_play(wide)), "a" + "{}".repeat(904))

  // Two arguments at each of four levels expand all sixteen leaves.
  assert_eq(tpl_result(tpl_play(tpl_fan_out(2))), "!".repeat(16))
  // Thirty would be 30^4 evaluations: the budget of one evaluation stops
  // early, and reading the frame again gives the same text.
  let fan = tpl_play(tpl_fan_out(30))
  let result = tpl_result(fan)
  assert_true(result.length() < 400)
  assert_eq(tpl_result(fan), result)
}

///|
/// Four levels of templates over a leaf that writes "!". A template's text is
/// its own input, so each level has `width` arguments that read a source full
/// of placeholders through the level below.
fn tpl_fan_out(width : Int32) -> Array[@rive.RivObject] {
  let placeholders = "{}".repeat(width)
  let chain : Array[@rive.RivObject] = [
    tpl_template("{", "}"),
    tpl_arg_string("w", "!"),
  ]
  let sources : Array[Bytes] = [
    b"\x00\x03", b"\x00\x04", b"\x00\x05", b"\x00\x02",
  ]
  for level in 1..<5 {
    chain.push(tpl_template("{", "}"))
    for _ in 0..<width {
      chain.push(tpl_arg_string("a", ""))
      chain.push(
        wb_model_binding(
          sources[level - 1],
          0U,
          property=482U,
          converter=(level - 1).reinterpret_as_uint(),
        ),
      )
    }
  }
  [
    ..chain,
    ..tpl_vm(0.0, placeholders, placeholders, extra=[
      ("s1", "{w}"),
      ("s2", placeholders),
      ("s3", placeholders),
    ]),
    ..tpl_board(4U),
  ]
}

///|
fn tpl_expand(
  store : VmStore,
  context : Array[Int32],
  conv_id : Int32,
  text : String,
) -> String raise {
  match apply_converter(store, context, conv_id, Text(text), 0, 0) {
    Text(s) => s
    _ => fail("converter \{conv_id} did not return text")
  }
}

///|
test "callers without instance state share one budget across the chain" {
  // 0 writes its argument, "{}", for the input "<>"; 1 has sixty-one
  // arguments that read `player` through 0; 2 runs 1 twice.
  let heavy : Array[@rive.RivObject] = [
    tpl_template("<", ">"),
    tpl_arg_string("x", "{}"),
    tpl_template("{", "}"),
  ]
  let text = "{}".repeat(61)
  for _ in 0..<61 {
    heavy.push(tpl_arg_string("a", ""))
    heavy.push(wb_model_binding(b"\x00\x02", 0U, property=482U, converter=0U))
  }
  let grouped : Array[@rive.RivObject] = [
    ..heavy,
    rig_obj(499, []),
    rig_obj(498, [(679, @rive.Uint(1U))]),
    rig_obj(498, [(679, @rive.Uint(1U))]),
    ..tpl_vm(0.0, "<>", ""),
  ]
  let store = VmStore::new(extract_vm_catalog(grouped))
  let context : Array[Int32] = [store.instantiate_default(0)]
  // Alone the template fits the budget.
  assert_eq(tpl_expand(store, context, 1, text), text)
  // Twice in one chain it does not, so the second run stops early instead of
  // starting a budget of its own.
  let twice = tpl_expand(store, context, 2, text)
  assert_true(twice.has_prefix("{}"))
  assert_true(twice.length() < text.length())

  // A small chain without instance state expands every member of its group.
  let small : Array[@rive.RivObject] = [
    tpl_template("{", "}"),
    tpl_arg_string("u", "X"),
    rig_obj(499, []),
    rig_obj(498, [(679, @rive.Uint(0U))]),
    rig_obj(498, [(679, @rive.Uint(0U))]),
    ..tpl_vm(0.0, "", ""),
  ]
  let small_store = VmStore::new(extract_vm_catalog(small))
  let small_context : Array[Int32] = [small_store.instantiate_default(0)]
  assert_eq(tpl_expand(small_store, small_context, 1, "a{u}b"), "aXb")
}

///|
test "reading a frame does not change captured template state" {
  let file : Array[@rive.RivObject] = [
    tpl_template("{", "}"),
    tpl_arg_string("u", ""),
    wb_model_binding(b"\x00\x02", 4U, property=482U),
    ..tpl_vm(0.0, "once", "{u} {}"),
    ..tpl_board(0U),
  ]
  let player = tpl_play(file)
  assert_eq(tpl_result(player), "once once")
  let captured = player.frame.template_once.keys().to_array()
  assert_eq(captured.length(), 1)
  player.vm_set_string("player", "later")
  for _ in 0..<3 {
    player.advance(0.0)
    assert_eq(tpl_result(player), "once once")
    assert_eq(player.frame.template_once.keys().to_array(), captured)
  }
}
