///|
pub fn build_blob() -> @web.Blob {
  let inner = @web.Blob::new([Case2("日本")], { type_: None })
  @web.Blob::new([Case0(Case1(@web.ArrayBuffer::from_bytes(b"\x00\x01\xff"))), Case1(inner), Case2("語")], { type_: Some("application/octet-stream") })
}

///|
pub fn create_url(blob : @web.Blob) -> String { @web.URL::create_object_url(blob) }

///|
pub fn revoke_url(url : String) -> Unit { @web.URL::revoke_object_url(url) }

///|
pub fn bounded(value : @web.JsValue, limit : Int) -> String {
  match value.to_bytes_bounded(max_bytes=limit) {
    Ok(bytes) => "ok:" + bytes.iter().map(byte => byte.to_int().to_string()).collect().join(",")
    Err(TooLarge) => "large"
    Err(InvalidValue) => "invalid"
  }
}

///|
pub fn read_size(value : @web.Blob) -> String {
  match value.size() {
    Ok(value) => "ok:" + value.to_string()
    Err(TypeError(_)) => "invalid"
    Err(OtherError(error)) => "other:" + error.name()
  }
}

///|
pub fn read_integer(value : @web.IntegerExample) -> String {
  match value.value() {
    Ok(value) => "ok:" + value.to_string()
    Err(TypeError(_)) => "invalid"
    Err(OtherError(error)) => "other:" + error.name()
  }
}

///|
pub fn read_value(value : @web.Example) -> String {
  match value.value() {
    Ok(value) => "ok:" + value
    Err(SecurityError(_)) => "denied"
    Err(OtherError(error)) => "other:" + error.name()
  }
}

///|
pub fn read_optional(value : @web.Example) -> String {
  match value.nullable_value() {
    Ok(None) => "none"
    Ok(Some(value)) => "ok:" + value
    Err(SecurityError(_)) => "denied"
    Err(OtherError(error)) => "other:" + error.name()
  }
}

///|
pub fn save(storage : @web.Storage, value : String) -> String {
  match storage.set_item("memo", value) {
    Ok(_) => "saved"
    Err(QuotaExceededError(_)) => "quota"
    Err(OtherError(error)) => "other:" + error.name()
  }
}

///|
pub fn load(storage : @web.Storage) -> String {
  match storage.get_item("memo") {
    Ok(Some(value)) => value
    Ok(None) => "missing"
    Err(SecurityError(_)) => "denied"
    Err(OtherError(error)) => "other:" + error.name()
  }
}
