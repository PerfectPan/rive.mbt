///|
priv struct NumberSpec {
  mut left_align : Bool
  mut plus : Bool
  mut space : Bool
  mut zero_pad : Bool
  mut alternate : Bool
  mut thousands : Bool
  mut width : Int32
  mut precision : Int32
  mut conversion : UInt16
}

///|
fn st_is_digit(c : UInt16) -> Bool {
  c >= '0' && c <= '9'
}

///|
fn st_is_int_conv(c : UInt16) -> Bool {
  c == 'd' || c == 'i' || c == 'u' || c == 'x' || c == 'X' || c == 'o'
}

///|
fn st_is_float_conv(c : UInt16) -> Bool {
  c == 'f' || c == 'F' || c == 'e' || c == 'E' || c == 'g' || c == 'G'
}

///|
fn st_read_two_digits(spec : String, index : Int32) -> (Bool, Int32, Int32) {
  let len = spec.length()
  let mut i = index
  let mut value : Int32 = 0
  while i < len && st_is_digit(spec[i]) && i - index < 2 {
    value = value * 10 + (spec[i].to_int() - 48)
    i += 1
  }
  let ok = i >= len || !st_is_digit(spec[i])
  let out_val = if i > index { value } else { -1 }
  (ok, i, out_val)
}

///|
fn parse_number_spec(spec : String) -> NumberSpec? {
  let len = spec.length()
  if len == 0 {
    return None
  }
  let out : NumberSpec = {
    left_align: false,
    plus: false,
    space: false,
    zero_pad: false,
    alternate: false,
    thousands: false,
    width: -1,
    precision: -1,
    conversion: 0,
  }
  let mut index : Int32 = 0
  if index < len && spec[index] == '%' {
    index += 1
  }
  while index < len {
    let c = spec[index]
    if c == '-' {
      out.left_align = true
    } else if c == '+' {
      out.plus = true
    } else if c == ' ' {
      out.space = true
    } else if c == '0' {
      out.zero_pad = true
    } else if c == '#' {
      out.alternate = true
    } else if c == ',' {
      out.thousands = true
    } else {
      break
    }
    index += 1
  }
  let (w_ok, next_i, w_val) = st_read_two_digits(spec, index)
  if !w_ok {
    return None
  }
  index = next_i
  if w_val >= 0 {
    out.width = w_val
  }
  if index < len && spec[index] == '.' {
    index += 1
    let (p_ok, p_i, p_val) = st_read_two_digits(spec, index)
    if !p_ok {
      return None
    }
    index = p_i
    out.precision = if p_val >= 0 { p_val } else { 0 }
  }
  if index + 1 != len {
    return None
  }
  let conv = spec[index]
  if !st_is_int_conv(conv) && !st_is_float_conv(conv) {
    return None
  }
  out.conversion = conv
  let is_decimal = conv == 'd' || conv == 'i' || conv == 'u'
  if out.alternate && is_decimal {
    return None
  }
  if out.thousands &&
    (
      out.zero_pad ||
      !(is_decimal || conv == 'f' || conv == 'F' || conv == 'g' || conv == 'G')
    ) {
    return None
  }
  Some(out)
}

///|
fn format_template_thousands(number : String) -> String {
  let dot = match number.find_code_unit('.') {
    Some(i) => i
    None => number.length()
  }
  let int_part = number[:dot]
  let mut digit_start = int_part.length()
  while digit_start > 0 && st_is_digit(int_part[digit_start - 1]) {
    digit_start -= 1
  }
  let digit_count = int_part.length() - digit_start
  if digit_count <= 3 {
    return number
  }
  let buf = StringBuilder()
  if digit_start > 0 {
    buf.write_stringview(int_part[:digit_start])
  }
  for i in 0..<digit_count {
    if i > 0 && (digit_count - i) % 3 == 0 {
      buf.write_char(',')
    }
    buf.write_char(int_part[digit_start + i].to_int().unsafe_to_char())
  }
  if dot < number.length() {
    buf.write_stringview(number[dot:])
  }
  buf.to_string()
}

///|
fn st_apply_width(
  prefix : String,
  body : String,
  spec : NumberSpec,
  allow_zero_pad : Bool,
) -> String {
  let total_len = prefix.length() + body.length()
  if spec.thousands || spec.width <= total_len {
    return prefix + body
  }
  let pad = spec.width - total_len
  if spec.left_align {
    prefix + body + " ".repeat(pad)
  } else if allow_zero_pad && spec.zero_pad {
    prefix + "0".repeat(pad) + body
  } else {
    " ".repeat(pad) + prefix + body
  }
}

///|
fn st_format_integer(v_double : Double, spec : NumberSpec) -> String {
  let limit = 9.0e18
  // C++ std::round rounds halfway cases away from zero.
  let mut rounded = if v_double >= 0.0 {
    (v_double + 0.5).floor()
  } else {
    (v_double - 0.5).ceil()
  }
  if rounded > limit {
    rounded = limit
  } else if rounded < -limit {
    rounded = -limit
  }
  let conv = spec.conversion
  let mut prefix = ""
  let mut digits = ""
  let is_zero : Bool = if conv == 'd' || conv == 'i' {
    let iv = rounded.to_int64()
    if iv < 0L {
      prefix = "-"
      digits = (-iv).to_string()
    } else {
      if spec.plus {
        prefix = "+"
      } else if spec.space {
        prefix = " "
      }
      digits = iv.to_string()
    }
    iv == 0L
  } else {
    let uv : UInt64 = if rounded <= 0.0 { 0UL } else { rounded.to_uint64() }
    if conv == 'u' {
      digits = uv.to_string()
    } else if conv == 'x' {
      digits = uv.to_string(radix=16)
      if spec.alternate && uv != 0UL {
        prefix = "0x"
      }
    } else if conv == 'X' {
      digits = uv.to_string(radix=16).to_upper()
      if spec.alternate && uv != 0UL {
        prefix = "0X"
      }
    } else {
      digits = uv.to_string(radix=8)
    }
    uv == 0UL
  }
  if spec.precision == 0 && is_zero {
    digits = ""
  } else if spec.precision > digits.length() {
    digits = "0".repeat(spec.precision - digits.length()) + digits
  }
  if conv == 'o' && spec.alternate {
    if digits.length() == 0 || digits[0] != '0' {
      digits = "0" + digits
    }
  }
  // printf ignores '0' flag when precision is explicitly specified on integers.
  st_apply_width(prefix, digits, spec, spec.precision < 0)
}

///|
/// Convert a finite non-zero positive IEEE-754 Float32 (as Double) into its
/// exact decimal digit array and base-10 exponent `exp10` such that
/// `value == digits[0].digits[1]... * 10^exp10`.
fn st_exact_f32_decimal(abs_v : Double) -> (Array[Int32], Int32) {
  let bits = abs_v.reinterpret_as_uint64()
  let raw_exp = ((bits >> 52) & 0x7FFUL).to_int()
  let frac = bits & 0xFFFFFFFFFFFFFUL
  let mut mant : UInt64 = if raw_exp == 0 { frac } else { (1UL << 52) | frac }
  let mut bin_exp : Int32 = if raw_exp == 0 {
    -1022 - 52
  } else {
    raw_exp - 1023 - 52
  }
  while mant > 0UL && (mant & 1UL) == 0UL {
    mant = mant >> 1
    bin_exp += 1
  }
  let big_mant = @bigint.BigInt::from_uint64(mant)
  let (scaled, dec_shift) = if bin_exp > 0 {
    (big_mant.shl(bin_exp), 0)
  } else if bin_exp < 0 {
    let p5 = @bigint.BigInt::from_int(5).pow(@bigint.BigInt::from_int(-bin_exp))
    (big_mant * p5, bin_exp)
  } else {
    (big_mant, 0)
  }
  let dec_str = scaled.to_string()
  let digits : Array[Int32] = Array::makei(dec_str.length(), fn(i) {
    dec_str[i].to_int() - 48
  })
  (digits, dec_shift + digits.length() - 1)
}

///|
/// Round `digits` (representing `digits[0].digits[1]... * 10^exp10`) to `keep`
/// significant digits using IEEE round-half-to-even.
fn st_round_decimal_digits(
  digits : Array[Int32],
  exp10 : Int32,
  keep : Int32,
) -> (Array[Int32], Int32) {
  let n = digits.length()
  if keep <= 0 {
    if keep == 0 && n > 0 {
      let d0 = digits[0]
      let mut has_tail = false
      for i in 1..<n {
        if digits[i] != 0 {
          has_tail = true
          break
        }
      }
      if d0 > 5 || (d0 == 5 && has_tail) {
        return ([1], exp10 + 1)
      }
    }
    return ([0], exp10)
  }
  let out : Array[Int32] = Array::makei(keep, fn(i) {
    if i < n {
      digits[i]
    } else {
      0
    }
  })
  let mut round_up = false
  if keep < n {
    let next_d = digits[keep]
    if next_d > 5 {
      round_up = true
    } else if next_d == 5 {
      let mut has_tail = false
      for i = keep + 1; i < n; i = i + 1 {
        if digits[i] != 0 {
          has_tail = true
          break
        }
      }
      if has_tail || out[keep - 1] % 2 == 1 {
        round_up = true
      }
    }
  }
  if round_up {
    let mut carry : Int32 = 1
    for i = keep - 1; i >= 0; i = i - 1 {
      let s = out[i] + carry
      if s >= 10 {
        out[i] = 0
        carry = 1
      } else {
        out[i] = s
        carry = 0
        break
      }
    }
    if carry > 0 {
      let shifted : Array[Int32] = [1]
      for i in 0..<(keep - 1) {
        shifted.push(out[i])
      }
      return (shifted, exp10 + 1)
    }
  }
  (out, exp10)
}

///|
fn st_format_fixed_from_exact(
  digits : Array[Int32],
  exp10 : Int32,
  precision : Int32,
  alternate : Bool,
  strip_zeros : Bool,
) -> String {
  let keep = exp10 + 1 + precision
  let (rounded, new_exp) = if keep <= 0 {
    let (r, e) = st_round_decimal_digits(digits, exp10, keep)
    if r.length() == 1 && r[0] == 1 {
      (r, e)
    } else {
      ([], 0)
    }
  } else {
    st_round_decimal_digits(digits, exp10, keep)
  }
  let buf = StringBuilder()
  if rounded.is_empty() {
    buf.write_char('0')
    if precision > 0 && !strip_zeros {
      buf.write_char('.')
      buf.write_string("0".repeat(precision))
    } else if alternate {
      buf.write_char('.')
    }
    return buf.to_string()
  }
  let int_digits = new_exp + 1
  if int_digits <= 0 {
    buf.write_char('0')
    let frac = StringBuilder()
    frac.write_string("0".repeat(-int_digits))
    for d in rounded {
      frac.write_char((d + 48).unsafe_to_char())
    }
    let mut frac_str = frac.to_string()
    if frac_str.length() < precision {
      frac_str = frac_str + "0".repeat(precision - frac_str.length())
    } else if frac_str.length() > precision {
      frac_str = frac_str[:precision].to_owned()
    }
    if strip_zeros {
      let mut end = frac_str.length()
      while end > 0 && frac_str[end - 1] == '0' {
        end -= 1
      }
      frac_str = frac_str[:end].to_owned()
    }
    if frac_str.length() > 0 || alternate {
      buf.write_char('.')
      buf.write_string(frac_str)
    }
  } else {
    for i in 0..<int_digits {
      let d = if i < rounded.length() { rounded[i] } else { 0 }
      buf.write_char((d + 48).unsafe_to_char())
    }
    let frac = StringBuilder()
    for i in 0..<precision {
      let idx = int_digits + i
      let d = if idx < rounded.length() { rounded[idx] } else { 0 }
      frac.write_char((d + 48).unsafe_to_char())
    }
    let mut frac_str = frac.to_string()
    if strip_zeros {
      let mut end = frac_str.length()
      while end > 0 && frac_str[end - 1] == '0' {
        end -= 1
      }
      frac_str = frac_str[:end].to_owned()
    }
    if frac_str.length() > 0 || alternate {
      buf.write_char('.')
      buf.write_string(frac_str)
    }
  }
  buf.to_string()
}

///|
fn st_format_sci_from_exact(
  digits : Array[Int32],
  exp10 : Int32,
  precision : Int32,
  upper : Bool,
  alternate : Bool,
  strip_zeros : Bool,
) -> String {
  let (rounded, new_exp) = st_round_decimal_digits(digits, exp10, precision + 1)
  let buf = StringBuilder()
  buf.write_char((rounded[0] + 48).unsafe_to_char())
  let frac = StringBuilder()
  for i in 1..<rounded.length() {
    frac.write_char((rounded[i] + 48).unsafe_to_char())
  }
  let mut frac_str = frac.to_string()
  if strip_zeros {
    let mut end = frac_str.length()
    while end > 0 && frac_str[end - 1] == '0' {
      end -= 1
    }
    frac_str = frac_str[:end].to_owned()
  }
  if frac_str.length() > 0 || alternate {
    buf.write_char('.')
    buf.write_string(frac_str)
  }
  buf.write_char(if upper { 'E' } else { 'e' })
  if new_exp < 0 {
    buf.write_char('-')
    let e = -new_exp
    if e < 10 {
      buf.write_char('0')
    }
    buf.write_string(e.to_string())
  } else {
    buf.write_char('+')
    if new_exp < 10 {
      buf.write_char('0')
    }
    buf.write_string(new_exp.to_string())
  }
  buf.to_string()
}

///|
fn st_format_float(v_double : Double, spec : NumberSpec) -> String {
  let bits = v_double.reinterpret_as_uint64()
  let neg = bits >> 63 != 0UL
  let abs_v = v_double.abs()
  let prefix = if neg {
    "-"
  } else if spec.plus {
    "+"
  } else if spec.space {
    " "
  } else {
    ""
  }
  let conv = spec.conversion
  let prec = if spec.precision < 0 { 6 } else { spec.precision }
  let body = if abs_v == 0.0 {
    if conv == 'f' || conv == 'F' {
      if prec > 0 {
        "0." + "0".repeat(prec)
      } else if spec.alternate {
        "0."
      } else {
        "0"
      }
    } else if conv == 'e' || conv == 'E' {
      let e_ch = if conv == 'E' { "E+00" } else { "e+00" }
      if prec > 0 {
        "0." + "0".repeat(prec) + e_ch
      } else if spec.alternate {
        "0." + e_ch
      } else {
        "0" + e_ch
      }
    } else {
      let p = if prec == 0 { 1 } else { prec }
      if spec.alternate {
        if p > 1 {
          "0." + "0".repeat(p - 1)
        } else {
          "0."
        }
      } else {
        "0"
      }
    }
  } else {
    let (digits, exp10) = st_exact_f32_decimal(abs_v)
    if conv == 'f' || conv == 'F' {
      st_format_fixed_from_exact(digits, exp10, prec, spec.alternate, false)
    } else if conv == 'e' || conv == 'E' {
      st_format_sci_from_exact(
        digits,
        exp10,
        prec,
        conv == 'E',
        spec.alternate,
        false,
      )
    } else {
      let p = if prec == 0 { 1 } else { prec }
      let (_, rounded_exp) = st_round_decimal_digits(digits, exp10, p)
      let strip = !spec.alternate
      if rounded_exp < -4 || rounded_exp >= p {
        st_format_sci_from_exact(
          digits,
          exp10,
          p - 1,
          conv == 'G',
          spec.alternate,
          strip,
        )
      } else {
        let fixed_prec = p - 1 - rounded_exp
        st_format_fixed_from_exact(
          digits,
          exp10,
          if fixed_prec < 0 {
            0
          } else {
            fixed_prec
          },
          spec.alternate,
          strip,
        )
      }
    }
  }
  st_apply_width(prefix, body, spec, true)
}

///|
fn st_format_default(v_double : Double) -> String {
  let spec : NumberSpec = {
    left_align: false,
    plus: false,
    space: false,
    zero_pad: false,
    alternate: false,
    thousands: false,
    width: -1,
    precision: 6,
    conversion: 'f',
  }
  let out = remove_trailing_zeros_str(st_format_float(v_double, spec))
  if out == "-0" {
    "0"
  } else {
    out
  }
}

///|
fn format_fixed_decimals_f32(value : Double, decimals : Int32) -> String {
  let d = if decimals < 0 { 0 } else if decimals > 99 { 99 } else { decimals }
  let v = Float::from_double(value).to_double()
  if !v.is_finite() {
    if v.is_nan() {
      return "nan"
    }
    return if v < 0.0 { "-inf" } else { "inf" }
  }
  let spec : NumberSpec = {
    left_align: false,
    plus: false,
    space: false,
    zero_pad: false,
    alternate: false,
    thousands: false,
    width: -1,
    precision: d,
    conversion: 'f',
  }
  st_format_float(v, spec)
}

///|
fn format_template_number(value : Double, spec : String) -> String {
  // Why: upstream StringTemplateArgumentNumber stores a 32-bit float and widens
  // it to double for snprintf, so rounding through Float preserves exact digits.
  let v = Float::from_double(value).to_double()
  if !v.is_finite() {
    if v.is_nan() {
      return "nan"
    }
    return if v < 0.0 { "-inf" } else { "inf" }
  }
  guard spec != "" && parse_number_spec(spec) is Some(parsed) else {
    return st_format_default(v)
  }
  let mut out = if st_is_int_conv(parsed.conversion) {
    st_format_integer(v, parsed)
  } else {
    st_format_float(v, parsed)
  }
  if parsed.thousands {
    out = format_template_thousands(out)
    if parsed.width > out.length() {
      let pad = " ".repeat(parsed.width - out.length())
      out = if parsed.left_align { out + pad } else { pad + out }
    }
  }
  out
}
