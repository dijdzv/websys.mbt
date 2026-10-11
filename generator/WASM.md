# Experimental WasmGC backend

The [binding architecture](ARCHITECTURE.md) defines responsibility boundaries,
reuse decisions and the conversion model for further backend work.

The generator can emit WasmGC imports and a matching JavaScript host module from
a restricted WebIDL file. This is an experimental path, not WasmGC support for
the published `dijdzv/websys` package or the complete Webref corpus.

The [consumer compatibility contract](COMPATIBILITY.md) compares representative
JS/WasmGC behavior and distinguishes source delivery from registry support.

Run `mise run test-wasm` to generate the DOM fixture, compile it and exercise it
in headless Chromium. `mise run test` includes this verification automatically.
The generator flag is `--wasm-gc-input <file> -o <directory>`; it writes
`bindings.mbt` and `runtime.mjs` after generation succeeds. The default JS
generation path is unchanged.

For a standalone module directory, additionally pass
`--wasm-gc-module owner/package`. This explicitly writes `moon.mod` and `moon.pkg`
alongside the bindings and matching runtime. Use a dedicated generated directory:
the option replaces its module metadata and does not manage release versions.
Without this option, generation continues to write only the original two files.
Names use slash-separated nonempty ASCII letter/digit/underscore/hyphen segments,
with at least an owner and package segment. Relative paths and manifest syntax
are rejected before output is written.

Add the generated directory to the consumer workspace, import that module, and
instantiate its Wasm with `createImports()` from the runtime generated in the same
invocation. The consumer still supplies the string-builtin linker configuration
described below. This does not publish a registry package or expand the supported
WebIDL surface.

## Experimental source bundle

After generating a standalone module, run from the WebSys checkout:

```sh
mise exec -- moon run scripts/export-wasmgc.mbtx path/to/generated-module path/to/new-bundle
```

The destination must not exist. The bundle contains the generated bindings and
matching runtime, a verified copy of the pinned patched async source, licenses,
the patch, compiler/revision provenance, and a workspace with relative member
paths. It does not copy build caches or modify the registry. A failed export
may leave a partial destination; inspect it and use a new destination on retry.

Add the consuming application as another workspace member and import the module
named in `bindings/moon.mod`. Load `bindings/runtime.mjs` from that same bundle.
The application must still configure the string builtins described below.
This is an experimental source delivery path, not a published registry package
or evidence of upstream support for the patched async dependency.

`mise run test-promises` also exports to a newly created directory in the system
temporary area, builds a consumer against only the bundled workspace members,
and runs the Promise/Fetch/Streams suite with that build and that
bundle's runtime. Success removes the temporary directory; failures retain it
at the printed path for inspection. The compiler and browser-test harness remain
development prerequisites, not part of the exported library. This verifies
relocation of the bounded generated fixture, not the full Webref corpus.

## ABI choices

- DOM values use opaque `#external` references, not integer handles.
- Strings use MoonBit's `use-js-builtin-string` link option. Instantiate with
  `builtins: ['js-string']` and `importedStringConstants: '_'`.
- Nullable strings and declared references expose `Option`. Private opaque
  imports carry the host value; MoonBit wrappers explicitly convert `null` to
  `None` and non-null values to `Some`, without exposing enum layout to JS.
  Empty strings remain `Some("")`. Setters follow the browser's own null semantics.
- The generated `createImports()` supplies `websys` and the official
  `moonbit:ffi.make_closure` hook. No dependency on Wasm closure layout is needed.
- Construct an opaque callback handle once and reuse it for registration and
  removal. Reconstructing a listener creates a different JS function.
- JavaScript is generated only for the browser boundary; generation and test
  assertions remain in MoonBit. Host exceptions currently propagate unchanged.

These choices follow the [MoonBit FFI ABI](https://docs.moonbitlang.com/en/latest/language/ffi.html)
and [WasmGC linker options](https://docs.moonbitlang.com/en/latest/toolchain/moon/package.html).

## Current scope

### Strict readonly 64-bit integer getters

Readonly `long long` and `unsigned long long` attributes can opt into a strict
output conversion by declaring `TypeError` in `--getter-errors` metadata, for
example `{"Blob":{"size":["TypeError"]}}`. They return typed `Result[Int64, ...]`
or `Result[UInt64, ...]` values. The property is read once and must contain a
JavaScript number within the safe-integer range; unsigned values must also be
nonnegative. Negative zero becomes zero. The captured number is converted to
BigInt for the Wasm i64 import without coercion, truncation or wrapping.

Fractions, nonfinite numbers, unsafe integers and non-number values become the
declared `TypeError` result. This includes errors introduced by the binding's
conversion, rather than asserting that the browser getter itself throws.
Values outside JavaScript's safe-integer range are rejected even if they fit
in 64 bits. This is not full-range WebIDL integer conversion. Getters without
the opt-in, setters, operations and Promise results remain unsupported for
these types. JavaScript backend generation is unchanged. `mise run test-getters`
checks both bounds, one property read, typed failures and real `Blob.size`
through the generated WasmGC boundary in headless Chromium.

### WebGPU discovery

The browser fixtures require a SwiftShader adapter and create/destroy a device
through generated JS and WasmGC APIs, then verify rejection of a second device
request on the consumed adapter. Both fixtures also check a synthetic null
adapter result. The WasmGC fixture exposes the no-argument requestAdapter and
requestDevice calls; this is a deliberate subset of the standard optional-option
signatures, not support for all GPU descriptors or rendering/readback.

The runners use Chromium's new headless mode with an explicit WebGPU SwiftShader
adapter and, on Windows, ANGLE D3D11 WARP. A missing adapter fails the acquisition
test rather than silently skipping it. This is software GPU coverage, not physical
GPU/driver validation. The relevant Chromium test configuration is documented in
[FlagSpecificConfig](https://chromium.googlesource.com/chromium/src/+/HEAD/third_party/blink/web_tests/FlagSpecificConfig).

### Promise operation results

`Promise<any>` preserves its settled value as an opaque `JsValue`, including
null and undefined. WebSys does not interpret it as JSON.

### Promise callbacks

Promise-returning callbacks accept supported scalar/reference arguments, opaque
`any`/`object` values and flat dictionary arguments. Dictionary getters are read
once into the same checked snapshot used for Promise dictionary results.
Missing required fields, throwing getters and invalid foreign arguments reject
the returned JavaScript Promise without entering the callback body. Recoverable
MoonBit callback errors also reject it; panic/trap recovery is not an application
lifetime guarantee.

The generated callback takes a handler returning `WebsysPromise[T]`. For
example, `new_js_value_promise()` creates a `PromiseResolver[JsValue]`;
`resolver.promise()` supplies the callback result, and `resolve(value)` or
`reject(reason)` completes it once. The first completion clears both foreign
resolver functions; later completions return false. This is a JS Promise FFI,
not a task scheduler. Registration ownership, abort listeners, application
mutation and disposal remain the consumer's responsibility.

Factories also cover supported nonnullable scalar, interface and flat dictionary
results. Nullable callback Promise results and optional/nullable/variadic
callback arguments remain unsupported. Void callbacks retain their existing
opaque handle representation.

The generated WasmGC browser consumer checks delayed resolution/rejection,
original value identity, null/undefined, single getter reads, invalid input,
resolver callback release and String/Unit/UInt result representations. This is
an ABI fixture, not browser WebMCP registration or permission validation.

### Waiting for Promise operation results

Promise-returning operations support DOMString, boolean, long, unsigned long
and finite double settlement through generated `WebsysPromise[T]` values.
`Promise<undefined>` settles to Unit after checking for host undefined.
Declared interface results are also supported with a same-realm `instanceof`
check before preserving the host reference. Unknown, dictionary and callback
types are not treated as interfaces. This is not cross-realm brand validation.
`wait(abort=...)` uses the pinned experimental official-async adapter described
in [the adapter boundary](../patches/async-wasmgc.md). Generated modules require
that patched workspace dependency; an unmodified registry version does not
provide the experimental `wasm_async` package. Generated host imports include
its timer/subscription boundary. Existing published JS Promise APIs are unchanged.

Values are checked after suspension and converted through typed imports. Invalid
values raise `PromiseDecodeError`; host rejection remains the adapter's Rejection
with its original value. Operation exceptions become rejected Promises. A supplied
abort callback runs only when waiting is interrupted, not on settled rejection
or decoding failure. The default does not abort the underlying operation; pass
the operation's cancellation capability explicitly when required.

`mise run test-promises` generates a separate module and executes browser
cases, including a real fetched Response's text, numeric boundaries, invalid
values, rejection, synchronous operation failure, timeout and late settlement.
It also initiates Fetch through a narrowed generated Window API, passes a
generated RequestInit containing AbortSignal, decodes Response, and awaits its
text. The cancellation case observes an active intercepted request and its
browser ERR_ABORTED event, alongside the generated signal's aborted state.
Synthetic receivers check rejection and a non-Response result. Full standard
Fetch signatures remain separate work; stream-body coverage is described below.
It is included in the normal test task.
The reader fixture also cancels real ReadableStreams and releases the reader
lock after either successful or rejected source cancellation. Its narrowed
cancel signature requires a string reason; optional/any reasons and structured
read results are not established by this fixture.
Nullable declared-interface settlement produces `Option[Interface]`: only host
null becomes None, a checked interface value becomes Some, and undefined or a
wrong object raises PromiseDecodeError. The generated decoder constructs Option
in MoonBit without exposing its layout to JavaScript. Tests cover null, Response,
undefined, a plain object and a number. WebGPU requestAdapter uses this conversion;
actual software-adapter coverage is described above.
Flat dictionary results are described below. Promise attributes, parameters,
nullable primitive/dictionary results and sequence settlement remain unsupported.

### ArrayBuffer references

JS bindings also expose `ArrayBuffer::from_bytes` and `ArrayBuffer::to_bytes`
with the same owned-copy contract, including empty and detached buffers.

The built-in WebIDL `ArrayBuffer` type is an opaque host reference. Operation
arguments/results and attributes, including nullable values, preserve identity;
they do not copy bytes or expose a MoonBit array layout. A synthetic receiver in
the external-module browser fixture checks identity, shared mutation, null and
detached-buffer reference preservation in four Wasm instances. Preserving a
detached reference does not make it valid for a browser API requiring live bytes.

`ArrayBuffer::to_bytes() -> Bytes?` explicitly copies a same-realm live buffer
into owned MoonBit bytes. Empty buffers succeed; detached buffers, non-buffer
objects and lengths above the signed-Int indexing limit return None. Later host
mutation or detachment does not change the copied bytes. Browser tests include
a host-created GPU mapped range: the snapshot survives unmap, while another
copy from the detached range is rejected. This checks the copy boundary, not
generated GPU buffer creation or rendering/readback.

`ArrayBuffer::from_bytes` creates a separate host allocation and copies MoonBit
bytes into it without exposing the GC array layout. The consumer checks empty
and nonempty copies and verifies that host mutation cannot change the source.
This is an explicit copy, not a zero-copy or atomic shared-memory operation.

SharedArrayBuffer and ArrayBufferView are opaque built-in references. The standard
AllowSharedBufferSource union retains its three branches, including AllowShared
on ArrayBufferView. Inputs preserve host identity and view offset/length; native
browser operations retain responsibility for validity and sharing restrictions.
The isolated consumer checks a shared partial view and both buffer branches.
Promise results support these three buffer types and their nullable forms without
synthetic interface declarations. Settlement validates buffer brands (or
`ArrayBuffer.isView` for views), retaining rejection and decode-error behavior.
The external consumer verifies an actual SHA-256 digest through WebCrypto.
SharedArrayBuffer/individual TypedArray constructors remain unsupported.

### Constructors and events

Declared constructors with explicit, non-variadic arguments generate `Type::new`.
They use the same typed argument conversion as instance methods, including input
dictionaries. Constructors are not inherited into child interfaces. Multiple
constructor overloads and optional constructor arguments are still rejected.

The narrowed Event fixture requires an explicit EventInit argument. Browser
tests construct events from MoonBit, check omitted/default and explicit Boolean
options, dispatch them to a DOM element, and verify preventDefault for cancelable
and non-cancelable events. This is event construction evidence, not support for
the complete standard Event constructor signature or real keyboard/IME input.

### External module boundary

WebIDL `unsigned long` uses UInt on WasmGC. Outgoing i32 values are explicitly
converted to unsigned JS numbers, including dictionary fields. The browser
fixture checks 2147483648 and 4294967295 directly in the host object.
Nullable unsigned long values use UInt?. Other nullable numeric interface values
remain unsupported. The input fixture checks UTF-16 selection endpoints around
an emoji, backward selection on input/textarea, and null selection positions on
a number input. Its setSelectionRange signature requires direction explicitly;
the optional standard argument is not yet represented.

The event fixture also covers a narrowed `CompositionEvent`/`UIEvent` inheritance
chain: Unicode data, inherited init fields, omitted data defaulting to an empty
string, dispatch through an Event upcast, checked downcasts and listener removal. These are
constructed DOM events, not physical IME input. UIEvent view/detail, optional
constructor arguments and physical IME sequencing are not covered by this case.

For each declared ancestor, interfaces expose `from_<ancestor>_opt`. The host
checks `instanceof` against the runtime's global constructor; MoonBit constructs
the resulting Option and preserves the original object on success. An absent
constructor or nonmatching object produces None. This is a same-realm check,
not cross-realm WebIDL brand validation or a security boundary. The browser
fixture recovers CompositionEvent data inside an Event callback and rejects a
plain Event.

The WasmGC test imports generated bindings from the separate
`dijdzv/websys-wasm-fixture` module through a local MoonBit workspace. Its host
runtime is generated in the same invocation as the bindings, and the consumer
sets the compiler's string-builtin and imported-string-constant options.
`mise run test-wasm` verifies this module boundary using the existing browser
assertions in two Wasm instances. The fixture is not a published package;
registry distribution and complete consumer API coverage remain separate work.

### Corpus inventory

After building the generator, run
`mise exec -- bun generator/_build/js/release/build/webidl-bindgen.js --audit-wasm-gc -o .work/wasm-inventory`.
This reads the installed, lockfile-pinned `@webref/idl` corpus without fetching
MDN data or generating bindings. `wasm-inventory.json` contains per-specification
definition counts, construct/type occurrences, parse errors and the first raw
WasmGC validation rejection. Preserve the lockfile and generator revision when
comparing reports from different runs.

This is a planning inventory, not a support percentage. Passing raw validation
does not prove dependency resolution, code generation, compilation or runtime
behavior. Counts include repeated occurrences rather than unique APIs; only the
first raw rejection is reported, so later unsupported features can remain.
Missing optional report fields indicate no recorded error at that stage.
Use focused generation and browser tests to establish support for each API.

### Dictionary inputs

WebIDL `object` fields use opaque `JsValue` values, preserving object identity.
Conversion accepts objects and functions and rejects null, undefined and scalar
values with TypeError. Nullable fields retain omission versus explicit null;
typedef aliases and sequence elements use the same checked conversion. This
does not change an `object` declaration into the less restrictive `any` type.

Input dictionaries use public MoonBit records and explicit `to_js()` conversion.
Required fields are provided in record literals; optional fields use `Option`,
and optional nullable fields use `Nullable::{Undefined, Null, Value}` as in the
JS API. Omitted fields are not written to the host object, including fields with
WebIDL defaults; the receiving browser API applies its defaults. Required nullable
fields retain explicit null. No MoonBit record or enum layout crosses the ABI.

Dictionary inheritance reuses the shared resolver after validation of missing
parents, cycles and duplicate fields. Supported field values are strings,
boolean/long/double, nested dictionary records and declared interface/callback references, including nullable
fields. Methods can receive non-null dictionaries. The browser suite exercises
`scrollTo` and separately inspects a synthetic dictionary for inherited required
fields, omission, null, empty strings, false and zero in two Wasm instances.

Nested records are converted recursively with `to_js()` before the opaque host
object enters FFI. Each conversion creates a new host dictionary; shared MoonBit
record values do not imply shared JavaScript object identity. The external
consumer checks nested required values, omission, explicit null, Unicode and
zero in four Wasm instances.

Synchronous dictionary results, nullable dictionary arguments, partial
dictionaries and generated convenience constructors are not implemented. Use
record literals for the supported input path. This is not full parity with the
published JS dictionary API or full EventInit/Fetch/WebGPU coverage.

### Promise dictionary results

Promise results may contain flat dictionaries with checked primitive or declared
interface fields, and opaque `any` fields represented by `JsValue`. The host
properties are read once into a snapshot, validated, and then assembled into a
MoonBit record. No compiler-specific record layout crosses FFI. Missing or
undefined optional fields become `None`; an `any` field containing null, false,
zero, or an object retains its value and object identity in `Some`.

Getter exceptions are preserved by `DictionaryReadError`; invalid field values
produce a TypeError carried by the same error. Promise rejection remains a
separate async rejection. Required fields cannot be missing. Defaults, nullable
fields and nested result dictionaries are currently rejected during generation.
This checked result boundary does not implement general WebIDL coercion.

The browser consumer reads actual `ReadableStream` chunks and end-of-stream,
checks rejection identity and cancellation of a pending read, and releases the
reader lock. Generic stream chunks are not assumed to be byte buffers; checked
typed-array conversion is a separate boundary.

Both the generated JS shared API and WasmGC opaque `JsValue` values provide
`to_bytes() -> Bytes?` for same-realm
Uint8Array chunks. It copies only the view's element range, including a nonzero
byte offset, into owned MoonBit bytes. Empty views are valid. Other typed arrays,
DataView, ArrayBuffer, ordinary arrays and detached views return None. This is
an explicit byte-consumer choice, not a conversion applied to generic streams.
Cross-realm views are not currently accepted. Concurrently modified shared
buffers do not imply an atomic snapshot.

The external consumer reads multiple chunks to completion, handles empty and
partial views, and cancels invalid chunks before releasing its reader. Required
result fields and unsupported default/nullable/nested result diagnostics have
dedicated regression checks.

The generated consumer also connects `Response.body` to the byte read loop.
A local HTTP fixture covers data, empty responses, HTTP 204 and an unfinished
body whose headers have already arrived. Timeout aborts that pending read,
releases the reader lock, and closes the server connection. A separately
constructed `Response(null)` checks nullable-body conversion: Chromium may
expose an empty stream for an HTTP 204 response instead of a null body.

Supported: interfaces with inheritance, partial interfaces, mixins/includes,
instance attributes/operations, DOM strings,
boolean/long/double values, references to declared interfaces, and multiple-argument
void callbacks. The fixture is a deliberately narrowed DOM surface, not a copy
of the complete DOM IDL. It tests Unicode round-trips, booleans, captured callback
state, duplicate listener registration and removal in two Wasm instances.
Nullable attributes, operation arguments and results are supported for strings
and declared references. Tests cover missing/found nodes, null versus empty
strings, Unicode values and nullable DOM arguments.
Partial interfaces and included mixins are composed before generation, independent
of declaration order. Unknown targets and duplicate includes are rejected. Mixins
do not create standalone host types. The browser fixture exercises an attribute
from a partial interface and event operations from a mixin.
Inherited members include parent partials and mixins. Generated `as_<ancestor>`
methods preserve host object identity when a parent reference is required.
Missing parents and inheritance cycles are rejected. Member overrides and
overloads remain unsupported and produce generation errors.

Unsupported definitions/types are rejected rather than silently omitted.

WasmGC validates raw WebIDL types before shared AST conversion. Compound
dictionary inputs consume the separate semantic type model, preserving record
key/value types and original string kinds. Other record conversions and unsupported
compound types remain rejected. Nested types and annotations are checked
recursively; unsupported records must not silently become any.

Dictionary fields may use nested sequences, string-keyed records and
unions of supported scalar/container values, declared dictionaries or interface references.
Declared enums are generated as MoonBit enums with string conversions. Dictionary
inputs, including enum sequences and nullable fields, call that conversion before
passing strings across FFI; enum tags or compiler layouts never enter the host.
Typedef references preserve the enum identity. Conflicting generated variant
names are rejected. The browser consumer checks required values, omission/null,
enum sequences and actual GPU sampler creation. Operation inputs now also support
enums and nullable enums. Nonnullable synchronous operation results cross the ABI
as strings and decode through the declared enum; an undeclared host value fails
decoding. Nullable results, enum attributes and Promise settlement remain unsupported.
Sequence inputs use MoonBit arrays;
records use arrays of key/value pairs; unions use generated explicit cases.
Generated MoonBit code walks these values and builds host arrays or null-prototype
objects through typed imports, without exposing compiler layouts. Duplicate
record keys overwrite earlier entries. The receiving browser API applies WebIDL
string validation/coercion; this builder does not replace browser conversion.
Optional fields retain omission. Outer nullable compound fields use Option when
required and Nullable::{Undefined, Null, Value} when optional; presence is read
from the semantic model even when the legacy AST drops it. Interface branches
preserve host identity. Nullable values inside containers use Option and encode
None as host null. Nested dictionaries call their generated conversion rather
than passing MoonBit records through FFI.

The browser consumer checks nullable render-attachment arrays and both sequence
and dictionary color branches. Generated encoder/pass methods record a clear
pass, which is submitted under a GPU validation error scope. Generated GPUQueue
methods submit empty/nonempty command arrays and await completion from MoonBit.
A second consumer path creates a 2x2 rgba8unorm texture and readback buffer,
records a red clear pass, copies rows with 256-byte pitch, submits, maps and
copies the bytes through generated APIs. MoonBit checks all four RGBA pixels
after unmapping. The host supplies a device and validation error scope; device
acquisition has its own generated-API test. Both JS and WasmGC exercise the
pixel contract, and WasmGC also runs from the relocated source bundle.
This is the shared JS/WasmGC clear-pass contract, not text/scene or hardware certification.
The JS consumer additionally renders a full-screen triangle through synchronous
and asynchronous pipelines. It uploads red and green uniform values using both
the base and typed ArrayBuffer writeBuffer APIs and checks every readback pixel.
Auto-layout enum unions and buffer-binding dictionary unions use their named
converters; required/optional nested dictionaries compose child conversions in
MoonBit instead of depending on compiler Option layouts. Integer argument aliases
use the same conversion as their primitive types while preserving public names.
The WasmGC consumer now exercises the same shader contract, including actual
writeBuffer uploads from MoonBit bytes, auto-layout bind groups and both pipeline
creation forms. It checks base and explicit optional-argument calls for uploads,
bind groups and draws, validates every red/green output pixel and destroys its
resources. GPU validation scopes are checked by the harness. The relocated source
bundle runs this consumer too. Texture consumers additionally verify padded
writeTexture uploads from partial views and ArrayBuffers through textureLoad.
Canvas consumers configure a real HTML canvas using the preferred format, render
red and green frames across resize/reconfiguration, check texture dimensions and
unconfigure it. A 2D canvas snapshots every RGBA pixel immediately after submit,
before asynchronous waiting permits presentation to discard the current texture.
This verifies browser canvas content, not physical monitor presentation.
Both JS and WasmGC run these contracts, including the relocated WasmGC bundle.
The fixture omits unused optional parameters/descriptor fields and narrows the
texture-format enum to rgba8unorm and bgra8unorm; the extent union and coordinate annotations
retain their WebIDL types. JS byte copying uses a test-side Uint8Array helper.
The JS dictionary generator resolves primitive aliases for optional-value
conversion and converts nonnullable 64-bit integer fields between MoonBit
BigInt and browser Number values. Required size and optional offset round trips
are checked. Conversions accept only the exact integer range -(2^53-1) through
2^53-1 (0 through 2^53-1 for unsigned fields) and reject unsafe, negative unsigned
or fractional Numbers with RangeError. Host values must
be Numbers; other representations produce TypeError. Optional omission remains
undefined. Generated `to_js_checked` / `from_js_checked` methods expose these
errors as Result; existing conversion methods throw. Additional WebIDL
operation constraints remain the browser's responsibility. Boundary checks cover
required aliases, optional aliases and direct signed fields. This does not
establish nullable 64-bit field or 64-bit operation/result coverage.

Required nonnullable sequence and union operation arguments reuse the dictionary input
builders. Supported elements include primitive values, declared references,
dictionaries, nested sequences and nullable elements. Public MoonBit arrays are
converted to host arrays before crossing FFI; unsigned long elements preserve
their unsigned range, including values above 2^31-1. Sequence results,
constructor compound arguments and variadic arguments remain unsupported.
EnforceRange unsigned-long dictionary inputs use UInt, whose range is already
the required 32-bit range, and cross FFI as unsigned Number values. This also
applies inside the extent union's coordinate sequence. General 64-bit operation
results and arbitrary annotations remain unsupported. Operation inputs now
retain semantic type annotations through aliases, partials, inheritance and
mixins. Supported input plans include EnforceRange unsigned-long-long, enums,
records and the existing compound shapes. The unsigned 64-bit boundary rejects
values above 2^53-1 with TypeError before invoking the host operation.

Trailing optional operation arguments generate a method for each supplied
prefix: the base method omits all optional arguments, while `_with_<last_arg>`
supplies that prefix. The host applies WebIDL defaults; zero and empty strings
remain explicit values. A consumer test checks actual arity and distinguishes
omission from these values. Variadic operations and optional constructors remain
unsupported. These operation-input contracts support the shader consumer above;
they do not establish complete WebIDL or GPU API coverage.

The external browser consumer sends real POST requests using both branches of
the pinned Fetch HeadersInit shape and a Unicode text body. Its PostOptions
fixture is deliberately limited; this does not establish full RequestInit or
BodyInit support. The published JS API remains unchanged.
Additional POST cases cover omitted/null bodies, Blob, URLSearchParams and text.
Synthetic receivers separately verify omission versus null and object identity.

The Fetch consumer reads Response.status as its actual WebIDL unsigned-short
type (represented by MoonBit UInt), Response.ok, and Headers.get with nullable
ByteString results. Real 200/404 requests verify that HTTP error statuses still
resolve to a Response. Missing and empty headers remain distinct, including
constructed 204/599/error responses. This does not turn HTTP statuses into
Promise rejections or claim general foreign-object numeric validation.

Typedef aliases are resolved before dictionary inheritance and interface
composition. Forward references and nested type containers are traversed;
cycles and duplicate names are rejected. Public signatures currently use the
resolved type rather than emitting a separate named alias. Resolving an alias
does not add support for its underlying union, sequence or other unsupported
conversion. Dictionary input fields support `[EnforceRange] unsigned long long`
through typedefs, using UInt64 and preserving the annotation in the semantic
type plan. Conversion checks the unsigned value against 2^53-1 before converting
to a host Number, as required by Web IDL's EnforceRange integer conversion;
larger values throw TypeError without rounding. Unknown annotations and other
annotated conversions remain rejected. This does not add arbitrary 64-bit
operation/attribute/Promise result support.

The consumer checks zero, 2^32, the exact upper boundary and rejected values above
it without allocating large buffers. It also creates a real mapped GPU buffer
through generated GPUBufferDescriptor/createBuffer/getMappedRange APIs, copies
the bytes, unmaps, and destroys resources. No-argument mapping signatures are
deliberately narrowed; GPU rendering/submission remain separate coverage.

Full Webref generation needs partial mixins, nullable callback arguments, optional arguments,
overloads, remaining dictionary conversions, sequences, enum/union conversions, remaining Promise conversions and
typed exception handling. Linear-memory Wasm is outside this backend's scope.

Named static operations use the interface object as their receiver. Instance
operations retain their existing receiver. Other special members and extended
attributes remain rejected. Required constructor sequence/union inputs reuse
the operation input plan; optional/variadic constructor arguments remain
unsupported. The getter fixture verifies a real Blob constructed from nested
BufferSource/Blob/string parts and the static object-URL create/revoke methods.

`JsValue::to_bytes_bounded(max_bytes~)` copies a fixed Uint8Array view into owned
bytes after checking its intrinsic byte length. `TooLarge` reports an exceeded
nonnegative limit; negative limits, non-Uint8Array values, detached views, and
shared/resizable backing buffers return `InvalidValue`. Zero accepts only an
empty view. The limit bounds the additional snapshot, not allocation of the
original JavaScript value. Shared/resizable buffers are deliberately excluded
from this new API; the legacy `to_bytes()` signature and acceptance policy are
unchanged. JS and WasmGC use the same boundary conversion.
