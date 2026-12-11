# Feature guide

What each unit gives you and where it bites. The [README](../README.md) is the tour. Add a unit to `uses` and go: no packages, no DLLs, no base class. For one file instead, see [single-file bundles](#single-file-bundles).

**Network and async** · [TbpHttpClient](#tbphttpclient) · [TbpCancellationToken](#tbpcancellationtoken) · [TbpTask](#tbptask)

**Data** · [TbpJsonValue](#tbpjsonvalue) · [BpDateUtils](#bpdateutils) · [TbpStringList](#tbpstringlist) · [TbpStrDictionary](#tbpstrdictionary) · [TbpIntDictionary](#tbpintdictionary) · [TbpObjectStore](#tbpobjectstore) · [TbpIntObjectStore](#tbpintobjectstore) · [TbpIntList](#tbpintlist) · [TbpInt64List](#tbpint64list)

**Strings** · [TbpStringBuilder](#tbpstringbuilder) · [BpStrUtils](#bpstrutils)

**Hashing and encoding** · [BpSHA256](#bpsha256) · [BpMD5](#bpmd5) · [BpHMACSHA256](#bphmacsha256) · [BpPasswordHash](#bppasswordhash) · [BpBase64](#bpbase64) · [BpEncoding](#bpencoding) · [BpHashBobJenkins](#bphashbobjenkins)

**Windows and odds** · [TbpCredentials](#tbpcredentials) · [TbpObjectComparer](#tbpobjectcomparer) · [BpKeyFold](#bpkeyfold) · [BpPathUtils](#bppathutils) · [BpVariantUtils](#bpvariantutils) · [BpSysUtils](#bpsysutils) · [StopWatch](#stopwatch)

---

## Network and async

### [TbpHttpClient](../src/Core/Classes/BpHttpClient.pas)

HTTP and HTTPS over WinInet, so TLS comes from Schannel: no OpenSSL DLLs, no certificate bundle to go stale. Microsoft does not support WinInet inside a Windows service, so reach for WinHTTP there.

```pascal
uses BpHttpClient;

lvBody := TbpHttpClient.FetchUrl('https://api.example.com/v1/status');

lvResp := TbpHttpClient.Send(hmPost, lvUrl, BpHttpUtf8(lvJson), 'Content-Type: application/json');
lvText := BpHttpResponseText(lvResp);              // any status is a response

lvClient.BearerToken := TbpCredentials.GetPassword('MyApp', 'api');
lvClient.AddHeader('X-Api-Version', '2');          // persistent
lvResp := lvClient.Get('https://api.example.com/v1/items', '', lvToken);
if BpHttpResponseIsSuccess(lvResp) then
  lvText := BpHttpResponseBodyAsUtf8(lvResp);
```

`Get`, `Post`, `PostJson`, `Put`, `Delete`, `Patch`, `Head`, `Options`, `Execute`, and the `FetchUrl` and `Send` class functions. Every verb takes a [TbpCancellationToken](#tbpcancellationtoken) last and all but `PostJson` an optional header block; `Execute`, `BeginExecute` and `Send` take method, url, body, headers. `Send` is `Execute` on a client of its own, so no instance setting applies, and its one timeout also bounds the send and receive steps. `MaxResponseBytes` caps a body held in memory, 0 for none. A `user:pass@` in the URL is sent as Basic auth, as curl and requests do, unless the caller set an `Authorization`; like every credential it stops at a foreign origin.

```pascal
TbpHttpResponse = record
  StatusCode: Integer;
  StatusText: string;       // reason phrase, 'Not Found'
  Headers: string;         // raw, CRLF separated
  Body: AnsiString;        // raw bytes as received
  ContentLength: Int64;    // -1 when the header was absent
  FinalUrl: string;        // where the redirects ended
end;
```

A 404 is a response, not an exception. Only transport failures raise `EbpHttpClient`, which carries `StatusCode` and `WinInetError`. `FetchUrl` is the exception, as .NET's `GetStringAsync` is: it returns the body of a 2xx and raises on any other status, so an error page never reaches a JSON parser.

**Properties.** `UserAgent` (`DelphiBoostPack/1.0`), `ConnectTimeout` / `SendTimeout` / `ReceiveTimeout` (10000 ms per WinInet step), `Timeout` (30000 ms for the whole buffered call, redirects included; `INFINITE` turns it off, `Download` has only the step timeouts), `FollowRedirects` (`True`), `MaxRedirects` (10), `AutoDecompress` (`True`). A zero restores a timeout's default. A passed `Timeout` raises `EbpHttpClient` with 12002 and a message naming it, not `EbpHttpClientCancelled`. `Username` / `Password` answer a server's 401, not a proxy's 407, in the ANSI code page; for a non-ASCII credential use `SetBasicAuth`, which sends UTF-8. Proxy settings come from Internet Options and WPAD. One client owns one WinInet session, so keep the instance: later requests to the same host skip the TCP and TLS handshake.

**Compression.** The buffered verbs ask for gzip and deflate and let WinInet decode, from Vista on; an older WinInet is not asked. A body shorter than its `Content-Length` raises `Incomplete response`, but WinInet drops that header from a reply it decodes, so downloads ask for no compression and keep the check.

**Headers.** `AddHeader` replaces a name already set and removes it on an empty value. `Authorization` has one writer at a time: `AddHeader`, `BearerToken` and `SetBasicAuth` each replace what the others left, and `ClearHeaders` removes all three. A name must be an RFC 7230 token; `BearerToken` and `UserAgent` reject CR and LF; `SetBasicAuth` rejects a colon in the user-id. Per-request headers merge on top. WinInet's cookie jar is off: it is shared by every program of the Windows user, keyed by host alone, and would bypass the redirect credential strip. So the only `Cookie` sent is one the caller set, and a `Set-Cookie` is not remembered.

**Redirects.** Followed by the client, since WinInet replays the header block on every hop unedited. A hop to another origin (scheme, host or port) loses the persistent headers plus `Authorization`, `Cookie` and `Proxy-Authorization` for good, except the same host upgraded from `http` to `https`, as in `requests`. Method per [WHATWG fetch](https://fetch.spec.whatwg.org/#http-redirect-fetch): 303 to GET unless HEAD, 301 and 302 only a POST, 307 and 308 unchanged; a downgraded method drops the body and its `Content-*` headers. `FollowRedirects := False` returns the 3xx instead.

**Downloads.** `Download` streams to any `TStream`, `DownloadToFile` to a file, both in constant memory with `Int64` progress and a token. `DownloadToFile` writes a temporary file beside the destination, flushed and renamed over it only on a 200, so a 404, a 204, a cancel or a truncated body leaves the old file untouched and no temp file behind. Neither raises on such a status, so check `StatusCode`. Both block; `BeginDownloadToFile` (below) does not.

```pascal
procedure TMainForm.HandleProgress(aSender: TObject; const aReceived, aTotal: Int64;
  var aCancel: Boolean);
begin
  ProgressBar1.Position := BpHttpProgressPercent(aReceived, aTotal);  // -1 = unknown
  aCancel := FStopRequested;
end;

lvClient.DownloadToFile(lvUrl, 'C:\temp\big.zip', HandleProgress, FToken);
```

To resume, stream into a positioned `TStream` with `Range: bytes=<n>-` and check for a 206: a server that ignores the range answers 200 with the whole file.

**Async.** `BeginGet`, `BeginPost`, `BeginExecute`, `BeginDownload` and `BeginDownloadToFile` run the same call on a worker thread and return an `IbpHttpTask` at once. Only the network wait moves; parsing the body stays the caller's, as in .NET and fetch.

```pascal
procedure TMainForm.HandleDone(const aTask: IbpHttpTask);
begin
  // htsSucceeded means a response arrived; a 404 or a 500 is one too
  if (aTask.State = htsSucceeded) and BpHttpResponseIsSuccess(aTask.Response) then
    Memo1.Text := BpHttpResponseText(aTask.Response);
end;

FTask := FClient.BeginGet(lvUrl, HandleDone);  // FTask: IbpHttpTask, a field of the form
```

`OnDone` fires once on every terminal state, on the main thread, which must pump messages; `MarshalTaskEvents := False` keeps it and the progress event on the worker. `Response` returns what the sync call returned or raises what it raised, with the same class and codes, and waits while the task runs. Releasing the last reference cancels, joins and frees, so a form holding the task in a field cleans up when it goes, and any handler may drop it. Delphi keeps a hidden copy of a returned interface until the calling method ends, so `FTask := nil` in that method takes effect only then.

**Threads.** Configure a client once, then share it: concurrent calls are safe, but they read the properties and persistent headers without a lock, so change those only while no call runs and put a per-call credential in the call's own header block. Freeing the client cancels every call on it, sync or task: a sync call raises `EbpHttpClientCancelled`, a task ends `htsCancelled`, and `Free` returns once none can touch the client. It waits, so never free a client inside its own call, such as its progress callback. In DLL finalization at process exit, where Windows has already killed the calling threads, it leaves a call in flight to the OS instead.

**Errors.** Every `EbpHttpClient` from a request names the WinInet call that failed and the `host:port`, never the path or a `user:pass@`, and ends with the WinInet code: `HttpSendRequest failed for api.example.com:443: The server name or address could not be resolved (12007)`. `HttpSendRequest` is where WinInet resolves, connects, does TLS and sends, so the text and the code say which of those it was.

**Wire trace.** [BpHttpTrace.pas](../src/Core/Classes/BpHttpTrace.pas) is an optional in-process `ssh -v`, one sink per client: `TbpHttpTrace.Attach(aClient, aSink)`, `Detach` when done. Each request gets an id and each step its time from the start; a failure is reported with its message, and the request closes with one summary line:

```
#1 +0 ms connecting to 10.0.0.5
#1 +31 ms connected to 10.0.0.5
#1 +32 ms request sent (158 bytes)
#1 +412 ms response received (41 bytes)
#1 done in 413 ms, 41 bytes received, connect 31, sent 32, first byte 412, 10.0.0.5, new connection
#2 done in 95 ms, 41 bytes received, sent 0, first byte 95, reused connection
```

A program that does not use the unit pays nothing. The sink runs on the I/O thread, one call at a time across all clients, and never sees headers. `Detach` holds a lock across the sink call, so a sink that waits on the thread calling `Detach` (`Synchronize`, `SendMessage`) deadlocks. A reused connection shows no address, since WinInet reports none without a connect step.

**Text.** `Body` is bytes. `BpHttpResponseText` decodes it the way `THTTPClient`'s `ContentAsString` does: a BOM first, then the `charset` of `Content-Type`, UTF-8 when there is none or Windows has no table for it. The other way, `BpHttpUtf8` turns text into UTF-8 bytes on every compiler, so `PostJson(lvUrl, BpHttpUtf8(lvText))` sends UTF-8 on Delphi 2007 and on 11 alike, where passing the string as is would go through the ANSI code page. Below Delphi 2009 give it ANSI text only: a `string` that already holds UTF-8, such as `ToJson` of a parsed tree, would be encoded twice, so pass that one to `PostJson` as it is.

**Helpers.** `BpHttpResponseIsSuccess`, `BpHttpResponseBodyAsUtf8`, `BpHttpResponseText`, `BpHttpUtf8`, `BpHttpHeaderValue`, `BpHttpStripUserInfo`, `BpHttpProgressPercent` and `BpClassifyHttpError`, which turns a WinInet code or an HTTP status into a sentence for a user. A second block is public for the tests and the trace only: `ParseUrl`, `BuildHeaders`, `SameOrigin`, `KeepsCredentials`, `SessionHandle` and the header and redirect helpers the client runs on.

### [TbpCancellationToken](../src/Core/Classes/BpTasks.pas)

The C# `CancellationToken` for Delphi 7: one side calls `Cancel`, the working side polls `IsCancellationRequested`, and a registered cleanup runs inside `Cancel` itself, which is how a blocked read aborts instead of timing out. Thread-safe, one-shot, nothing in it is HTTP.

### [TbpTask](../src/Core/Classes/BpTasks.pas)

Run any method on a worker thread and get the result back on the main thread. Self-contained, one thread per task, no pool.

```pascal
uses BpTasks;

procedure TMainForm.DoCrunch(aSender: TObject; aToken: TbpCancellationToken);
begin
  while HasWorkLeft and not aToken.IsCancellationRequested do
    CrunchNextChunk;   // worker thread, no UI calls in here
end;

FTask := BpRunAsync(DoCrunch, HandleDone);   // HandleDone runs on the main thread
```

Cancellation is cooperative, so no thread is killed. An exception in the work body lands in `ErrorClass` and `ErrorMessage` instead of crossing the thread boundary; `OnError` fires first, then `OnComplete` on every terminal state.

The caller owns the task and frees it from any thread. `Free` cancels, joins and cleans up in any state, and once it is entered no further event starts: a queued completion is dropped and a running handler finishes first. A handler may free its own task, except `OnProgress` under `Create(False)`, which runs inside the work and would carry on in freed memory. Events run on the main thread through one hidden window, so the main thread must pump messages; `Create(False)` runs them on the worker. An exception escaping a handler goes to `BpSetTaskExceptionHook`, else to `Classes.ApplicationHandleException`.

---

## Data

### [TbpJsonValue](../src/Core/Classes/BpJson.pas)

A JSON reader and writer (RFC 8259) in one class. No RTTI, no data binding: the tree is the API, tagged by `Kind`.

```pascal
uses BpJson;

lvJson := TbpJsonValue.Parse(lvResponseBody);
try
  lvName := lvJson.GetStr('name');                         // raises on wrong kind
  lvAge := lvJson.GetIntDef('age', 0);                     // default on missing
  lvFirst := lvJson.PathStrDef('data.items[0].name', '');  // dotted path, no nil checks
  lvItems := lvJson.FindPath('data.items');                // nil when missing
finally
  lvJson.Free;                                             // a container owns its children
end;
```

Four shapes per type: `GetX` raises, `GetXDef` returns the default, `TryGetX` returns `False`, `Find` / `FindPath` return `nil`. Same for `Str`, `Bool`, `Int` (`Int64`) and `Float`. `Parse` raises `EbpJson` with line and column, `TryParse` returns `False`, and the parser is strict about leading zeros, control characters, trailing commas, `NaN`, single quotes, junk after the value, out-of-range numbers and a lone surrogate escape.

```pascal
lvRoot := TbpJsonValue.CreateObject;
lvRoot.SetStr('name', 'first');              // create-or-replace; AddX appends
lvRoot.SetArray('tags').AddStr('new');       // container setters chain
lvRoot.SetValue('body', lvOther.ExtractName('payload'));  // move a subtree over
Memo1.Text := lvRoot.ToJsonPretty;
```

A value built with `CreateXxx` or `Clone` is yours until `Add` or `SetValue` takes it over, and `Extract` / `ExtractName` hand it back. A container refuses `nil`, a value that already belongs somewhere, and any attach that would make a cycle; a refused call leaves the value with the caller.

`ToJson(True)` escapes everything above #127 as `\uXXXX`. Below Delphi 2009 a string holds UTF-8 bytes in and out and nothing converts: `GetStr` does not return ANSI text for the VCL, and a non-ASCII ANSI literal passed to `SetStr` goes out as ANSI bytes.

### [BpDateUtils](../src/Core/Units/BpDateUtils.pas)

The ISO 8601 and RFC 3339 handling the RTL skipped until XE6. Delphi 2007 has no `ISO8601ToDate` at all.

```pascal
uses BpDateUtils;

lvUtc := BpISO8601ToDateTime('2026-07-24T12:34:56.789+03:00');  // UTC TDateTime
lvText := BpDateTimeToISO8601(lvUtc);        // 2026-07-24T09:34:56.789Z
lvLocal := BpDateTimeToISO8601Local(lvUtc);  // 2026-07-24T12:34:56.789+03:00
lvStamp := BpDateTimeToUnix(lvUtc);          // Int64 seconds, also *MS
lvWall := BpUtcToLocal(lvUtc);               // machine zone, or pass a zone
```

Date-only values, `T`-or-space separators, fractional seconds and every zone form, parsed strictly: malformed input is rejected, not guessed at. Epoch conversion is `Int64` both ways, so 1850 round-trips as cleanly as 2040. Local time follows the date, not the day the code runs, by the DST rule Windows holds today, so a July stamp formatted in January still carries `+03:00`; every local call overloads on a `TTimeZoneInformation`. Where wall clock and UTC are not one-to-one, RFC 5545 decides: a time that occurs twice means the first, one in the skipped hour moves ahead by the gap.

### [TbpStringList](../src/Core/Classes/BpStringList.pas)

A `TStrings` with the whole `TStringList` API, so it goes wherever one is taken. Three things differ: `IndexOf` and `IndexOfName` are O(1) through a hash index built on first lookup (an insert or delete before the end costs the next lookup one renumbering pass), `Sort` is a stable merge sort, and hashing, equality and order all read the same case-folded characters through [BpKeyFold](#bpkeyfold).

```pascal
lvList.Values['host'] := 'localhost';   // IndexOfName behind Values is O(1)
lvList.Sorted := True;                  // Find is a binary search on the same relation
```

That one relation is ordinal, the way Git and .NET `Ordinal` compare, not the Windows collation. So a hash hit and a binary search cannot disagree and a lookup allocates nothing, at the price of `_` sorting after `Z`; use `CustomSort` for a linguistic order. `Insert`, `Put`, `Exchange`, `Move` and `CustomSort` raise on a `Sorted` list. A variable typed `TStringList` has to be retyped. Numbers in [the benchmark](../tests/Benchmarks/BpStringListBenchmark.pas); the short version is that `THashedStringList` throws its hash away on every write and goes quadratic where this does not.

### [TbpStrDictionary](../src/Core/Classes/BpStrDictionary.pas)

A string-keyed hash map with a `TDictionary`-style API, for compilers with no generics.

```pascal
lvDict := TbpStrDictionary.Create(True);        // case-insensitive keys
lvDict.SetInt('port', 8080);
lvDict['debug'] := True;                        // default property, AddOrSet
lvHost := lvDict.GetStrDef('HOST', '127.0.0.1');
```

`Add` raises on a duplicate, `AddOrSet` overwrites, plus `TryGetValue`, `ContainsKey`, `Remove`, `Count`, `Capacity`, `ForEach` and `GetKeys`. Values are `Variant` and nothing is coerced: `'8080'` stored as a string will not answer `GetInt`. Each type has `GetX` raising, `GetXDef` defaulting and `TryGetX`, over `Int`, `Int64`, `Str`, `Bool`, `Float` and `IntArray`; the rules are [BpVariantUtils](#bpvariantutils).

Open addressing, power-of-two capacity, 0.75 load, backward-shift deletion so no tombstones accumulate, and the ordinal relation from [BpKeyFold](#bpkeyfold). `ForEach` may read but not write: a mutation during a callback raises, because a rehash under the scan would skip entries.

### [TbpIntDictionary](../src/Core/Classes/BpIntDictionary.pas)

The same map with `Int64` keys, no case option and no `IntArray` accessors. `GetKeys` returns a `TbpInt64DynArray`. Keys go through the Thomas Wang 64-to-32 mix, exposed as `BpHashInt64`.

### [TbpObjectStore](../src/Core/Classes/BpObjectStore.pas)

A string key to one object the store owns: what a `TStringList` with `Objects[]` is used for, with an O(1) lookup and no `Free` loop at the end.

```pascal
lvStore := TbpObjectStore.Create(True);         // case-insensitive keys
lvStore.Add('main', TFileState.Create);         // the store owns it from here
if lvStore.TryGet('MAIN', lvObject) then
  TFileState(lvObject).Touch;
lvStore.Remove('main');                         // frees the object
```

`Remove`, `Clear`, the destructor and a replacing `AddOrSet` free the object; `Extract` hands it back instead, and setting the same instance again frees nothing. `Add` raises on a duplicate and leaves the object with the caller. `nil` is a valid object. `ForEach` and `GetKeys` go in insertion order and a mutation during a `ForEach` callback raises. The default property reads raising on a missing key and writes as `AddOrSet`.

Entries sit in a dense array in insertion order and an open-addressing index holds their positions; a removed entry stays as a dead row until the next rebuild, so churn costs amortised O(1). Keys follow the ordinal relation from [BpKeyFold](#bpkeyfold).

### [TbpIntObjectStore](../src/Core/Classes/BpIntObjectStore.pas)

The same store with `Int64` keys and no case option. `GetKeys` returns a `TbpInt64DynArray`, and the hash is `BpHashInt64` from [TbpIntDictionary](#tbpintdictionary).

### [TbpIntList](../src/Core/Classes/BpIntList.pas)

A list of integers shaped like `TStringList`, with an `IndexOf` that does not scan: `Add`, `Delete`, `Insert`, `IndexOf`, `Find`, `Sorted`, `Duplicates`, `Capacity`, `CommaText`, `DelimitedText`, load and save.

```pascal
lvIds.CommaText := '5,3,9,1';
lvIds.Sorted := True;                         // 1,3,5,9, and stays ordered
if lvIds.Find(5, lvIndex) then
  lvIds.Delete(lvIndex);
```

`Find` bisects while `Sorted` and uses the hash index otherwise, reporting the insertion point on a miss. Values stay dense in one `array of Integer`, so `Items[]` is a single memory access. The index is built on first lookup, survives an append and is dropped by any move, so an append-only list keeps it. While `Sorted`, `Items[]`, `Insert` and `Exchange` raise. Sorting is an in-place introsort that drops to heapsort on bad pivots.

### [TbpInt64List](../src/Core/Classes/BpInt64List.pas)

The same list over `array of Int64`, for database keys, file sizes or millisecond timestamps. Same API line for line; parsing goes through `TryStrToInt64`, so text out of range raises instead of wrapping.

---

## Strings

### [TbpStringBuilder](../src/Core/Classes/BpStringBuilder.pas)

The XE6 `TStringBuilder` API on compilers that never got it. Appends write through a cached pointer into a geometrically grown buffer instead of resizing the string every call.

```pascal
lvSb := TbpStringBuilder.Create(1024);  // presize when you can
lvSb.Append('SELECT * FROM ').Append(lvTable);
lvSb.Append(lvIds[lvIdx]);              // Integer overload, no IntToStr
lvSql := lvSb.ToString;
```

`Append` is overloaded for `string`, `Char`, `Char` plus a count, `Integer`, `Int64`, `Double` and `Boolean`, each returning `Self`. `Chars[]` is the default property and `Length` is writable.

### [BpStrUtils](../src/Core/Units/BpStrUtils.pas)

`Split`, `Join`, `StartsWith` / `EndsWith` and their case-insensitive `*Text` variants, plus `FastStringReplace`, which is why the unit exists: `SysUtils.StringReplace` recopies the tail on every hit and goes quadratic, while this scans for all matches first and builds the result in one allocation. Same `TReplaceFlags`, so it is a drop-in swap.

---

## Hashing and encoding

Checked against the published standard vectors (FIPS, RFC) and the Windows CryptoAPI. All pure Pascal, no DLLs.

The `AnsiString` entry points hash the raw bytes they are given, so on Delphi 2009+ a `string` argument is narrowed through the active ANSI code page first and anything that code page cannot carry is lost. Pass `AnsiString(UTF8Encode(lvText))` when the bytes matter, and the digest is then the same on every compiler. This holds for all four units below.

### [BpSHA256](../src/Core/Classes/BpSHA256.pas)

SHA-256 (FIPS 180-4), one-shot or streaming.

```pascal
lvHex := TbpSHA256.HashStrHex('hello');
lvHex := TbpSHA256.HashFileHex('setup.exe');            // streams the file

lvHasher := TbpSHA256.Create;                           // streaming
lvHasher.Update(lvBuf, lvRead);                         // or TBytes, or AnsiString
lvHasher.Final(lvDigest);                               // Final resets for reuse
```

`HashBuffer`, `HashBytes`, `HashStr` and `HashFile` return a `TbpSHA256Digest`, which `DigestToHex` formats. For Base64, hand the digest to [BpBase64](#bpbase64).

### [BpMD5](../src/Core/Classes/BpMD5.pas)

MD5 (RFC 1321), the same shape. Broken for anything security-related: keep it to legacy checksums, ETags and old protocols that demand it.

### [BpHMACSHA256](../src/Core/Classes/BpHMACSHA256.pas)

HMAC-SHA256 (RFC 2104), for signing API requests and verifying webhooks.

```pascal
lvSig := TbpHMACSHA256.ComputeHex(lvSecret, lvPayload);
if not BpConstantTimeEquals(lvSig, lvHeaderSig) then     // from BpPasswordHash
  raise Exception.Create('bad signature');
```

`Compute`, `ComputeHex` and `ComputeBase64` for one shot; `Create(aKey)` / `Update` / `Final` when the message is a stream. Keys of any length are handled per the RFC. The peer signs the UTF-8 body, so sign the same bytes, or hand it the `Body: AnsiString` that [TbpHttpClient](#tbphttpclient) already returns.

### [BpPasswordHash](../src/Core/Classes/BpPasswordHash.pas)

PBKDF2-HMAC-SHA256 (RFC 2898). Never store a bare SHA-256 of a password.

```pascal
lvStored := BpHashPassword('correct horse battery staple');
// $pbkdf2-sha256$600000$Bx1n...$9f3c...   put this in your users table
if BpVerifyPassword(lvEntered, lvStored) then
  Login;
```

Salt from the Windows CSPRNG, 600,000 iterations per current OWASP guidance. The record is passlib's `pbkdf2_sha256` format, salt and hash in its adapted Base64 (`.` for `+`, no padding), so Python reads it and this reads Python's; records written earlier with standard padded Base64 still verify. It is self-describing, so the work factor travels with the hash and can be raised without breaking old rows. `BpVerifyPassword` compares in constant time and refuses a record whose iteration count or hash length is out of bounds, so a truncated row cannot authenticate; `BpHashPassword` raises `EbpPasswordHash` rather than mint one. Also `BpPBKDF2SHA256` and `BpPBKDF2SHA256Hex` as a raw KDF, `BpGenerateSalt` and `BpConstantTimeEquals`.

### [BpBase64](../src/Core/Units/BpBase64.pas)

Base64 and Base64url (RFC 4648).

```pascal
lvText := Base64Encode(lvBytes);            // or a buffer, or an AnsiString
lvJwtPart := Base64UrlEncode(lvHeaderJson); // -_ alphabet, no padding
lvBytes := Base64Decode(lvText);
lvHeader := Base64EncodeUtf8(lvUser + ':' + lvPassword);
```

Encoding is a single allocation. The decoder eats either alphabet, forgives missing padding and skips whitespace, so MIME-wrapped input just works; anything else raises `EbpBase64`, including data after a pad. The `Utf8` trio takes and returns `WideString` and always puts UTF-8 on the wire, so the same text gives the same Base64 on Delphi 7 and on Delphi 12, surrogate pairs included.

### [BpEncoding](../src/Core/Units/BpEncoding.pas)

Bytes to text through the Windows code page tables, which is all Delphi 7 has.

```pascal
lvText := BpUtf8ToWide(lvBytes);        // '' unless every byte is valid UTF-8
lvText := BpUtf8OrAnsiToWide(lvBytes);  // UTF-8, or the system page if it cannot be
lvPage := BpUtf8OrAnsiCodePage(lvBytes);
lvText := BpDecodeBytes(lvBytes, CP_UTF8);
```

`BpUtf8ToWide` is all-or-nothing: a lone continuation byte, an overlong encoding or a truncated sequence give `''` rather than a string of U+FFFD. `BpDecodeBytes` is the lossy one, for when that is what you want. `BpUtf8OrAnsiToWide` handles a stream of unknown encoding, such as a file body out of `git show`; decode fragments through `BpUtf8OrAnsiCodePage` of the whole stream, or two halves can disagree about what they are. A BOM is a character here, not a marker.

### [BpHashBobJenkins](../src/Core/Classes/BpHashBobJenkins.pas)

Bob Jenkins lookup3, producing the same values as the RTL's `BobJenkinsHash` and the reference C. Fast, well distributed and non-cryptographic: a bucket index, not a fingerprint. `Update` chains by re-seeding with the previous hash, as the RTL does, so a chunked result is not the one-shot hash of the concatenation; use `GetHashValue` over a contiguous buffer when you need that value.

---

## Windows and odds and ends

### [TbpCredentials](../src/Core/Classes/BpCredentials.pas)

A secret store on the Windows Credential Manager, keyed by service and username like Python's keyring.

```pascal
TbpCredentials.SetPassword('MyApp', 'api', 'secret-token');          // once, at setup
lvClient.BearerToken := TbpCredentials.GetPassword('MyApp', 'api');  // raises if missing
if TbpCredentials.TryGetPassword('MyApp', 'api', lvToken) then ...   // soft version
```

Entries land under `'<service>/<username>'` in the vault the Control Panel shows, as UTF-16LE so .NET reads them too. Plus `DeletePassword`, `FindUserNames` and `DeleteAll`. The vault is per-user: other accounts cannot read it, but any process running as you can. The `*Protected` variants add a `CryptProtectData` layer keyed by your own entropy, which is friction, not a boundary. A plain `GetPassword` on such an entry raises and `TryGetPassword` answers False, rather than hand back the ciphertext.

### [TbpObjectComparer](../src/Core/Classes/BpObjectComparer.pas)

Diffs two `TPersistent` objects of the same class by RTTI and reports which published properties changed. Nested `TPersistent` properties are walked under a dotted path and `TCollection` items are diffed one by one; a `TComponent` reference is compared by identity only, and a cycle stops where the object is already open.

```pascal
lvDiffs := TbpObjectComparer.CompareObjects(lvBefore, lvAfter);   // IPropDifference
Memo1.Text := TbpObjectComparer.CompareObjectsAsString(lvBefore, lvAfter);
lvDiffs := TbpObjectComparer.CompareObjects(lvBefore, lvAfter, 0.0005, ['ModifiedOn', 'Lines.Note']);
```

The overload adds a float tolerance (0 is exact; dates always are) and properties to skip: a bare name at any depth, a dotted path without item indexes only there.

Each difference carries the property path and the old and new values, ready for an audit log. Collection items match by identity rather than position when they implement `IUniqueID`, which is why old and new paths are separate fields: a moved item is reported as changed, not as two unrelated edits. Items sharing an id pair up in order. A nil argument or two different classes raise `EbpObjectComparer`; nil or a changed class further down is one difference. A `TStrings` property is compared by its `Text`. A component passed as the root has its properties walked; one reached through a property is a reference and compares by identity.

### [BpKeyFold](../src/Core/Units/BpKeyFold.pas)

One ordinal relation for string keys, so a hash table and a binary search cannot disagree: `BpKeyHash`, `BpKeyEquals` and `BpKeyCompare` all read the same folded characters, with `*Buf` variants for a slice with no `Copy`. The fold is upper casing through a table built once, in place of `AnsiUpperCase`, which allocates on every call.

It equals `AnsiSameText` on every single-byte pair of the active code page, which the suite checks exhaustively. It is not the collation: `AnsiCompareText` orders words linguistically, this orders bytes. `BpKeyFoldUsable` is False only on a DBCS code page before Unicode, where everything falls back to the RTL. Below Delphi 2009 case-insensitive keys are for ANSI text: UTF-8 bytes, such as names from `TbpJsonValue`, fold wrongly outside ASCII.

### [BpPathUtils](../src/Core/Units/BpPathUtils.pas)

One relation for Windows paths, so "are these the same path" and "is this one under that one" have a single answer instead of one per call site.

```pascal
if BpPathSame(lvA, lvB) then ...             // separators, trailing slash, case
if BpPathIsUnder(lvFile, lvRoot) then ...    // strict: an equal path is not under
lvTail := BpPathRelativeTo(lvFile, lvRoot);  // 'Sub/Unit.pas', '' when outside
lvWire := BpPathToSlash(lvPath);             // and BpPathToBackslash back again
lvFull := BpPathCombine(lvBase, lvRel);      // a rooted second argument wins
lvKind := BpPathClassify(lvPath, lvRootLen); // pkDisk, pkUnc, pkVerbatimUnc, ...
```

Case folds through [BpKeyFold](#bpkeyfold), never `SameText`, which is ASCII only before Delphi 2009 and so compares a Cyrillic path case-sensitively. Textual throughout, so callable inside a lock: the comparing functions collapse `.`, `..` and doubled separators without touching the disk, so `C:\Data\..\Windows` is not under `C:\Data`. `BpPathNormalize` leaves dot segments alone.

`BpPathClassify` is the backbone: which of the nine Windows shapes a path is and where its root ends, so nothing open-codes a prefix test. It is why `\\?\C:\x` survives `BpPathNormalize` intact, `/` being an ordinary filename character inside a verbatim path. `BpPathCanonicalCase` alone reads the disk, and upper-cases the volume designator `FindFirstFile` cannot echo back. Reserved names, a trailing dot or space and `MAX_PATH` are out of scope.

### [BpVariantUtils](../src/Core/Units/BpVariantUtils.pas)

Strict Variant-to-native conversions: each succeeds only when the Variant already holds that kind of data, so no numeric string is parsed, no boolean becomes an integer and no float is truncated to one. Integers do widen, to `Int64` and to `Double`, where one past 2^53 loses precision.

```pascal
if BpTryVarToInt(lvField, lvCount) then ...      // False for '42', True for 42
```

`BpTryVarToInt`, `*Int64`, `*Str`, `*Bool`, `*Float`, `*Date` and `*IntArray` are the shared rule set behind the dictionaries' typed accessors. A `varDate` is its own kind, so a timestamp never arrives as 46264.52, and `varUInt64` is read from the payload rather than through a `Double`.

### [BpSysUtils](../src/Core/Units/BpSysUtils.pas)

`CharInSet` overloads for `Char`, `WideChar` and `Byte`, so code written against a newer RTL builds on Delphi 7 and 2007 unchanged. The whole unit is inside `{$IF CompilerVersion < 20.0}`, so leaving it in `uses` on a modern compiler costs nothing.

### [StopWatch](../src/Core/Units/StopWatch.pas)

A `QueryPerformanceCounter` stopwatch with the shape Delphi 2009 later gave `TStopwatch`, handed out as `IStopWatch` so there is nothing to free. It compiles on every supported compiler; on Delphi 2009 and up `System.Diagnostics` has a `TStopwatch` of its own, so name the one you mean there.

```pascal
lvSw := TStopWatch.StartNew;   // IStopWatch, nothing to free
DoTheWork;
lvSw.Stop;
Log(Format('%.2f ms', [lvSw.ElapsedMilliseconds]));
```

---

## Single-file bundles

To avoid adding ten units to a project, take one self-contained file from [dist/](../dist/) instead:

| Bundle | Contains |
|--------|----------|
| [BpDictionaries.pas](../dist/BpDictionaries.pas) | both dictionaries, both object stores, the key fold and the Variant helpers |
| [BpHashes.pas](../dist/BpHashes.pas) | SHA-256, MD5, HMAC-SHA256, PBKDF2, Base64 |
| [BpHttpClientStandalone.pas](../dist/BpHttpClientStandalone.pas) | HTTP client, downloads, async task, cancellation token |
| [BpJsonStandalone.pas](../dist/BpJsonStandalone.pas) | JSON reader/writer with the string builder |

Generated from the modular units, SQLite amalgamation style, by [tools/Amalgamate.js](../tools/Amalgamate.js), which `tools\VerifyBundles.cmd` re-runs in `--check` mode so a bundle cannot lag its source, alongside [tools/CheckMirrors.js](../tools/CheckMirrors.js) for regions a unit deliberately copies rather than depends on. Treat them as build artifacts: fix the real unit and regenerate.

One catch: two bundles that exported the same helper would declare it twice, and which one you got would depend on `uses` order. No pair does today, because `BpHttpClientStandalone` keeps its Base64 copy private; [tools/smoke/SmokeBundlesTogether.dpr](../tools/smoke/SmokeBundlesTogether.dpr) compiles it against `BpHashes` to keep that true. Do not mix a bundle with the modular units it contains.
