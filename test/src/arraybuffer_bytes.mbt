///|
extern "js" fn mutate_buffer(buffer : @websys.ArrayBuffer) -> Unit =
  #| buffer => new Uint8Array(buffer).fill(9)

///|
extern "js" fn detach_buffer(buffer : @websys.ArrayBuffer) -> Unit =
  #| buffer => { structuredClone(buffer, { transfer: [buffer] }); }

///|
fn test_arraybuffer_bytes() -> Unit {
  let original = b"\x01\x02\x03"
  let buffer = @websys.ArrayBuffer::from_bytes(original)
  let copied = buffer.to_bytes().unwrap()
  assert_eq(copied, original, label="ArrayBuffer round trip")
  mutate_buffer(buffer)
  assert_eq(original, b"\x01\x02\x03", label="buffer does not alias input")
  assert_eq(copied, b"\x01\x02\x03", label="bytes do not alias buffer")
  assert_eq(buffer.to_bytes(), Some(b"\x09\x09\x09"), label="fresh snapshot")
  assert_eq(
    @websys.ArrayBuffer::from_bytes(b"").to_bytes(),
    Some(b""),
    label="empty buffer",
  )
  detach_buffer(buffer)
  assert_eq(buffer.to_bytes(), None, label="detached buffer")
  let bounded = make_bounded_view()
  match bounded.to_bytes_bounded(max_bytes=2) {
    Ok(bytes) => assert_eq(bytes, b"\x02\x03")
    _ => assert_true(false, label="bounded view rejected")
  }
  assert_true(bounded.to_bytes_bounded(max_bytes=1) is Err(TooLarge))
  assert_true(bounded.to_bytes_bounded(max_bytes=-1) is Err(InvalidValue))
  assert_true(make_resizable_view().to_bytes_bounded(max_bytes=2) is Err(InvalidValue))
}

///|
extern "js" fn make_bounded_view() -> @websys.JsValue =
  #| () => { const view = new Uint8Array([1, 2, 3, 4]).subarray(1, 3); Object.defineProperty(view, 'length', { get() { throw Error('mutable length getter'); } }); return view; }

///|
extern "js" fn make_resizable_view() -> @websys.JsValue =
  #| () => new Uint8Array(new ArrayBuffer(1, { maxByteLength: 2 }))
