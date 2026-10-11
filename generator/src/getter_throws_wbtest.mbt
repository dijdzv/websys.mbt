///|
extern "js" fn execute_getter_expression(code : String, mode : Int) -> String =
  #| (code, mode) => {
  #|   const expression = code.split('\n').filter(line => line.trimStart().startsWith('#|')).map(line => line.slice(line.indexOf('#|') + 2)).join('\n');
  #|   const getter = new Function('return (' + expression + ')')();
  #|   let reads = 0;
  #|   const receiver = { get name() {
  #|     reads++;
  #|     if (mode === 1) throw new DOMException('denied', 'SecurityError');
  #|     if (mode === 2) throw new TypeError('unexpected');
  #|     if (mode === 3) return null;
  #|     return '日本語';
  #|   } };
  #|   const result = getter(receiver);
  #|   return (result.$tag === 1 ? 'ok:' + String(result._0) : 'error:' + result._0.$tag) + '|' + reads;
  #| }

///|
test "WasmGC safe integer output requires readonly getter TypeError opt-in" {
  let defs = convert_to_definitions(
    parse_webidl_raw(
      "interface Example { readonly attribute unsigned long long size; readonly attribute long long signedValue; attribute long long mutableValue; readonly attribute long long untypedValue; };",
    ),
  )
  let metadata = create_throws_map()
  set_attribute_getter_throws(metadata, "Example", "size", ["TypeError"])
  set_attribute_getter_throws(metadata, "Example", "signedValue", ["TypeError"])
  set_attribute_getter_throws(metadata, "Example", "mutableValue", ["TypeError"])
  set_attribute_getter_throws(metadata, "Example", "untypedValue", ["SecurityError"])
  inject_throws(defs, [("fixture", metadata)])
  guard defs[0] is Interface(iface) else { abort("missing interface") }
  guard iface.members[0] is Attribute(unsigned) else { abort("missing unsigned") }
  guard iface.members[1] is Attribute(signed) else { abort("missing signed") }
  guard iface.members[2] is Attribute(mutable) else { abort("missing mutable") }
  guard iface.members[3] is Attribute(untyped) else { abort("missing untyped") }
  assert_eq(wasm_strict_integer_getter_type(unsigned), Some("UInt64"))
  assert_eq(wasm_strict_integer_getter_type(signed), Some("Int64"))
  assert_eq(wasm_strict_integer_getter_type(mutable), None)
  assert_eq(wasm_strict_integer_getter_type(untyped), None)
}

///|
test "generated JS getter expressions preserve success nullable values and failures" {
  let defs = convert_to_definitions(
    parse_webidl_raw(
      "interface Example { readonly attribute DOMString? name; };",
    ),
  )
  let metadata = create_throws_map()
  set_attribute_getter_throws(metadata, "Example", "name", ["SecurityError"])
  inject_throws(defs, [("fixture", metadata)])
  guard defs[0] is Interface(iface) else { abort("missing interface") }
  guard iface.members[0] is Attribute(attr) else { abort("missing getter") }
  let code = gen_attribute_getter("Example", attr)
  assert_eq(execute_getter_expression(code, 0), "ok:日本語|1")
  assert_eq(execute_getter_expression(code, 1), "error:0|1")
  assert_eq(execute_getter_expression(code, 2), "error:1|1")
  assert_eq(execute_getter_expression(code, 3), "ok:undefined|1")
}

///|
test "readonly getter failure metadata does not become setter metadata" {
  let defs = convert_to_definitions(
    parse_webidl_raw(
      "interface Example { readonly attribute DOMString name; attribute long count; };",
    ),
  )
  let metadata = create_throws_map()
  set_attribute_getter_throws(metadata, "Example", "name", ["SecurityError"])
  set_attribute_throws(metadata, "Example", "count", ["TypeError"])
  inject_throws(defs, [("fixture", metadata)])
  guard defs[0] is Interface(iface) else { abort("missing interface") }
  guard iface.members[0] is Attribute(name) else { abort("missing getter") }
  guard iface.members[1] is Attribute(count) else { abort("missing setter") }
  assert_eq(name.getter_throws, ["SecurityError"])
  assert_eq(name.setter_throws, [])
  assert_eq(count.getter_throws, [])
  assert_eq(count.setter_throws, ["TypeError"])
  let code = gen_attribute_getter("Example", name)
  assert_true(code.contains("Result[String, ExampleGetNameError]"))
  assert_true(code.contains("try {"))
  assert_true(code.contains("SecurityError"))
  assert_false(gen_attribute_getter("Example", count).contains("Result["))
  let errors = gen_error_enums_for_members("Example", iface.members)
  assert_true(errors.contains("ExampleGetNameError"))
  assert_true(errors.contains("ExampleSetCountError"))
  let (wasm, runtime) = generate_wasm(defs)
  assert_true(wasm.contains("Result[String, ExampleGetNameError]"))
  assert_true(wasm.contains("OtherError(error)"))
  assert_true(runtime.contains("value: self.name"))
  assert_true(runtime.contains("Example_name_value: result => result.value"))
}
