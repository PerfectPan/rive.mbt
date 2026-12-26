///|
#derive(Default)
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
fn NumberSpec::fixed(precision : Int32) -> NumberSpec {
  {
    ..(Default::default() : NumberSpec),
    width: -1,
    precision,
    conversion: 'f',
  }
}

///|
fn parse_number_spec(spec : String) -> NumberSpec? {
  let out = NumberSpec::fixed(-1)
  let len = spec.length()
  let mut index = if spec.has_prefix("%") { 1 } else { 0 }
  while index < len {
    match spec[index] {
      '-' => out.left_align = true
      '+' => out.plus = true
      ' ' => out.space = true
      '0' => out.zero_pad = true
      '#' => out.alternate = true
      ',' => out.thousands = true
      _ => break
    }
    index += 1
  }
  // A third digit cannot be the required final conversion letter.
  fn two_digits(fallback : Int32) -> Int32 {
    let start = index
    let mut n = 0
    while index < len && index - start < 2 && st_is_digit(spec[index]) {
      n = n * 10 + spec[index].to_int() - 48
      index += 1
    }
    if start == index {
      fallback
    } else {
      n
    }
  }
  out.width = two_digits(-1)
  if index < len && spec[index] == '.' {
    index += 1
    out.precision = two_digits(0)
  }
  guard index + 1 == len else { return None }
  out.conversion = spec[index]
  if out.thousands && out.zero_pad {
    return None
  }
  match out.conversion {
    'd' | 'i' | 'u' if !out.alternate => Some(out)
    'x' | 'X' | 'o' | 'e' | 'E' if !out.thousands => Some(out)
    'f' | 'F' | 'g' | 'G' => Some(out)
    _ => None
  }
}

///|
fn format_template_thousands(number : String) -> String {
  let dot = number.find_code_unit('.').unwrap_or(number.length())
  let mut start = dot
  while start > 0 && st_is_digit(number[start - 1]) {
    start -= 1
  }
  guard dot - start > 3 else { return number }
  let groups = (dot - start - 1) / 3
  let first = dot - groups * 3
  let buf = StringBuilder()
  buf.write_stringview(number[:first])
  for i in 0..<groups {
    let at = first + i * 3
    buf.write_char(',')
    buf.write_stringview(number[at:at + 3])
  }
  buf.write_stringview(number[dot:])
  buf.to_string()
}

///|
fn NumberSpec::sign(self : NumberSpec, negative : Bool) -> String {
  if negative {
    "-"
  } else if self.plus {
    "+"
  } else if self.space {
    " "
  } else {
    ""
  }
}

///|
/// Why: width counts the separators. Zero padding follows the sign or
/// radix prefix and an explicit integer precision suppresses it.
fn NumberSpec::pad(
  self : NumberSpec,
  prefix : String,
  digits : String,
  allow_zero~ : Bool = true,
) -> String {
  if allow_zero && self.zero_pad && !self.left_align {
    return prefix + digits.pad_start(self.width - prefix.length(), '0')
  }
  let number = if self.thousands {
    format_template_thousands(prefix + digits)
  } else {
    prefix + digits
  }
  if self.left_align {
    number.pad_end(self.width, ' ')
  } else {
    number.pad_start(self.width, ' ')
  }
}

///|
fn NumberSpec::integer(self : NumberSpec, value : Double) -> String {
  // Why: integer conversions round halfway away from zero. Unsigned
  // conversions saturate negative values at zero.
  let conv = self.conversion
  let rounded = if value >= 0.0 {
    (value + 0.5).floor()
  } else {
    (value - 0.5).ceil()
  }
  let signed = conv is ('d' | 'i')
  let integer = rounded.clamp(min=-9.0e18, max=9.0e18).to_int64()
  let n = if signed { integer.abs() } else { integer.max(0L) }
  let prefix = if signed {
    self.sign(integer < 0L)
  } else if self.alternate && n != 0L && conv is ('x' | 'X') {
    if conv == 'x' {
      "0x"
    } else {
      "0X"
    }
  } else {
    ""
  }
  let mut digits = if self.precision == 0 && n == 0L {
    ""
  } else {
    (match conv {
      'x' => n.to_string(radix=16)
      'X' => n.to_string(radix=16).to_upper()
      'o' => n.to_string(radix=8)
      _ => n.to_string()
    }).pad_start(self.precision, '0')
  }
  if conv == 'o' && self.alternate && !digits.has_prefix("0") {
    digits = "0" + digits
  }
  self.pad(prefix, digits, allow_zero=self.precision < 0)
}

///|
/// Absolute decimal value with an implicit point after the first digit.
/// Only the output format decides how many trailing zeros to display.
priv struct DecimalDigits {
  digits : String
  exponent : Int32
}

///|
/// Why: the file stores binary32 values. Shortest round-trip strings lose
/// digits that a high precision format or a halfway tie can observe.
fn DecimalDigits::exact(value : Float) -> DecimalDigits {
  let bits = value.reinterpret_as_uint()
  let exp = ((bits >> 23) & 255U).reinterpret_as_int()
  let fraction = bits & 0x7FFFFFU
  let mantissa = if exp == 0 { fraction } else { fraction | 0x800000U }
  if mantissa == 0U {
    return { digits: "0", exponent: 0, }
  }
  let shift = mantissa.ctz()
  let power = exp.max(1) - 127 - 23 + shift
  let odd = @bigint.BigInt::from_uint(mantissa >> shift)
  let scaled = if power < 0 {
    odd * @bigint.BigInt::from_int(5).pow(@bigint.BigInt::from_int(-power))
  } else {
    odd.shl(power)
  }
  let digits = scaled.to_string()
  { digits, exponent: power.min(0) + digits.length() - 1, }
}

///|
/// Round once, to nearest with ties to even. A carry through every digit
/// also changes the exponent used to choose the notation for %g.
fn DecimalDigits::round(self : DecimalDigits, keep : Int32) -> DecimalDigits {
  let { digits, exponent, } = self
  if keep >= digits.length() {
    return self
  }
  if keep < 0 {
    return { digits: "0", exponent: 0, }
  }
  let next = digits[keep]
  let up = next > '5' ||
    (
      next == '5' &&
      (
        (keep > 0 && digits[keep - 1].to_int() % 2 == 1) ||
        !digits[keep + 1:].trim_end(chars="0").is_empty()
      )
    )
  if !up {
    if keep == 0 {
      return { digits: "0", exponent: 0, }
    }
    return { digits: digits[:keep].to_owned(), exponent, }
  }
  let mut end = keep
  while end > 0 && digits[end - 1] == '9' {
    end -= 1
  }
  if end == 0 {
    return { digits: "1", exponent: exponent + 1, }
  }
  let last = (digits[end - 1].to_int() + 1).unsafe_to_char()
  { digits: digits[:end - 1].to_owned() + last.to_string(), exponent, }
}

///|
fn DecimalDigits::render(
  self : DecimalDigits,
  spec : NumberSpec,
  decimals : Int32,
  scientific~ : Bool = false,
  strip~ : Bool = false,
) -> String {
  let point = if scientific { 1 } else { self.exponent + 1 }
  let width = point.max(1)
  let digits = ("0".repeat(width - point) + self.digits).pad_end(
    width + decimals,
    '0',
  )
  let frac = digits[width:width + decimals]
  let tail = if strip { frac.trim_end(chars="0") } else { frac }
  let out = StringBuilder()
  out.write_stringview(digits[:width])
  if !tail.is_empty() || spec.alternate {
    out.write_char('.')
    out.write_stringview(tail)
  }
  if scientific {
    out.write_char(if spec.conversion is ('E' | 'G') { 'E' } else { 'e' })
    out.write_char(if self.exponent < 0 { '-' } else { '+' })
    out.write_string(self.exponent.abs().to_string().pad_start(2, '0'))
  }
  out.to_string()
}

///|
fn NumberSpec::format(self : NumberSpec, value : Float) -> String {
  if value.is_nan() {
    return "nan"
  }
  if value.is_inf() {
    return if value.is_neg_inf() { "-inf" } else { "inf" }
  }
  if self.conversion is ('d' | 'i' | 'u' | 'x' | 'X' | 'o') {
    return self.integer(value.to_double())
  }
  let prefix = self.sign(value.reinterpret_as_uint() >> 31 != 0U)
  let precision = if self.precision < 0 { 6 } else { self.precision }
  let exact = DecimalDigits::exact(value)
  let body = match self.conversion {
    'f' | 'F' =>
      exact.round(exact.exponent + 1 + precision).render(self, precision)
    'e' | 'E' =>
      exact.round(precision + 1).render(self, precision, scientific=true)
    _ => {
      let significant = precision.max(1)
      let rounded = exact.round(significant)
      let exp = rounded.exponent
      let scientific = exp < -4 || exp >= significant
      let decimals = significant - 1 - (if scientific { 0 } else { exp })
      rounded.render(self, decimals, scientific~, strip=!self.alternate)
    }
  }
  self.pad(prefix, body)
}

///|
fn format_fixed_decimals_f32(value : Double, decimals : Int32) -> String {
  NumberSpec::fixed(decimals.clamp(min=0, max=99)).format(
    Float::from_double(value),
  )
}

///|
fn format_template_number(value : Double, spec : String) -> String {
  if spec != "" && parse_number_spec(spec) is Some(parsed) {
    return parsed.format(Float::from_double(value))
  }
  let out = remove_trailing_zeros_str(format_fixed_decimals_f32(value, 6))
  if out == "-0" {
    "0"
  } else {
    out
  }
}
