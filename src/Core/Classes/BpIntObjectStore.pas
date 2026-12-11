unit BpIntObjectStore;

// Int64 key to one owned TObject on the TbpObjectStore engine, insertion ordered, no case option.
// Twin of BpObjectStore.pas: the engine is copied, not shared, so a fix here goes there too.

interface

uses
  SysUtils, BpIntDictionary;

type
  // raised for missing keys, duplicate keys and a change while ForEach runs
  EbpIntObjectStore = class(Exception);

  // ForEach callback; set aStop to True to break the iteration
  TbpIntObjectStoreForEach = procedure(aKey: Int64; aObject: TObject;
    var aStop: Boolean) of object;

  TbpIntObjectStoreEntry = record
    HashCode: Integer;
    Key: Int64;
    Obj: TObject;
  end;
  TbpIntObjectStoreEntryArray = array of TbpIntObjectStoreEntry;
  TbpIntObjectStoreBucketArray = array of Integer;

  TbpIntObjectStore = class
  private
    FEntries: TbpIntObjectStoreEntryArray;  // insertion order; a removed entry stays as a dead row until Rebuild
    FBuckets: TbpIntObjectStoreBucketArray; // entry position, or a free or deleted marker
    FUsed: Integer;                         // rows taken in FEntries, dead ones included
    FCount: Integer;
    FIterating: Integer;  // depth, so a nested ForEach keeps the outer one guarded
    procedure CheckNotIterating;
    // the bucket holding the key, else -1
    function FindBucket(aKey: Int64; aHashCode: Integer): Integer;
    function FindEntry(aKey: Int64): Integer;
    procedure LinkEntry(aEntry: Integer);
    procedure Rebuild(aBucketCount: Integer);
    procedure Append(aHashCode: Integer; aKey: Int64; aObject: TObject);
    function Unlink(aBucket: Integer): TObject;
    procedure FreeAll(aUntilEmpty: Boolean);
    function GetItem(aKey: Int64): TObject;
    procedure SetItem(aKey: Int64; aObject: TObject);
  public
    destructor Destroy; override;
    // the store owns aObject once the call returns; a duplicate key raises and leaves it with the caller
    procedure Add(aKey: Int64; aObject: TObject);
    // frees the object it replaces, unless it is the same instance
    procedure AddOrSet(aKey: Int64; aObject: TObject);
    function TryGet(aKey: Int64; out aObject: TObject): Boolean;
    function ContainsKey(aKey: Int64): Boolean;
    // frees the object
    function Remove(aKey: Int64): Boolean;
    // hands the object back to the caller instead of freeing it
    function Extract(aKey: Int64; out aObject: TObject): Boolean;
    procedure Clear;
    // visits in insertion order
    procedure ForEach(aCallback: TbpIntObjectStoreForEach);
    function GetKeys: TbpInt64DynArray;
    property Count: Integer read FCount;
    // raises EbpIntObjectStore on read of a missing key; write acts as AddOrSet
    property Items[aKey: Int64]: TObject read GetItem write SetItem; default;
  end;

implementation

// per-unit names so amalgamated bundles can embed it beside the string store
const
  gcIntStoreDeadHash = -1;       // entry row: removed
  gcIntStoreFreeBucket = -1;     // ends a probe
  gcIntStoreDeletedBucket = -2;  // a probe walks over it
  gcIntStorePositiveMask = not Integer($80000000);  // $7FFFFFFF

destructor TbpIntObjectStore.Destroy;
begin
  try
    FreeAll(True);
  finally
    inherited Destroy;
  end;
end;

// 0..MaxInt, so it can never collide with gcIntStoreDeadHash
function IntStoreHashOf(aKey: Int64): Integer;
begin
  Result := BpHashInt64(aKey) and gcIntStorePositiveMask;
end;

// a callback that adds or removes could free the object being visited
procedure TbpIntObjectStore.CheckNotIterating;
begin
  if FIterating > 0 then
    raise EbpIntObjectStore.Create('The store cannot be changed while ForEach runs');
end;

function TbpIntObjectStore.FindBucket(aKey: Int64; aHashCode: Integer): Integer;
var
  lvMask, lvEntry: Integer;
begin
  Result := -1;
  lvMask := Length(FBuckets) - 1;
  if lvMask < 0 then
    Exit;
  Result := aHashCode and lvMask;
  while True do
  begin
    lvEntry := FBuckets[Result];
    if lvEntry = gcIntStoreFreeBucket then
    begin
      Result := -1;
      Exit;
    end;
    if (lvEntry >= 0) and (FEntries[lvEntry].HashCode = aHashCode) and
      (FEntries[lvEntry].Key = aKey) then
      Exit;
    Result := (Result + 1) and lvMask;
  end;
end;

function TbpIntObjectStore.FindEntry(aKey: Int64): Integer;
begin
  Result := FindBucket(aKey, IntStoreHashOf(aKey));
  if Result >= 0 then
    Result := FBuckets[Result];
end;

// a deleted bucket is not reused, so taken buckets equal FUsed and one is always free
procedure TbpIntObjectStore.LinkEntry(aEntry: Integer);
var
  lvMask, lvBucket: Integer;
begin
  lvMask := Length(FBuckets) - 1;
  lvBucket := FEntries[aEntry].HashCode and lvMask;
  while FBuckets[lvBucket] <> gcIntStoreFreeBucket do
    lvBucket := (lvBucket + 1) and lvMask;
  FBuckets[lvBucket] := aEntry;
end;

// drops the dead rows and the deleted buckets; aBucketCount is a power of two
procedure TbpIntObjectStore.Rebuild(aBucketCount: Integer);
var
  lvOldEntries, lvNewEntries: TbpIntObjectStoreEntryArray;
  lvNewBuckets: TbpIntObjectStoreBucketArray;
  lvOldUsed, i: Integer;
begin
  if aBucketCount <= 0 then
    OutOfMemoryError;
  // sized aside, so running out of memory leaves the store as it was
  SetLength(lvNewBuckets, aBucketCount);
  // rows for a 75% load: the index is never full
  SetLength(lvNewEntries, aBucketCount shr 1 + aBucketCount shr 2);
  for i := 0 to aBucketCount - 1 do
    lvNewBuckets[i] := gcIntStoreFreeBucket;
  lvOldEntries := FEntries;
  lvOldUsed := FUsed;
  FEntries := lvNewEntries;
  FBuckets := lvNewBuckets;
  FUsed := 0;
  for i := 0 to lvOldUsed - 1 do
    if lvOldEntries[i].HashCode <> gcIntStoreDeadHash then
    begin
      FEntries[FUsed] := lvOldEntries[i];
      LinkEntry(FUsed);
      Inc(FUsed);
    end;
end;

procedure TbpIntObjectStore.Append(aHashCode: Integer; aKey: Int64; aObject: TObject);
var
  lvRows: Integer;
begin
  lvRows := Length(FEntries);
  if FUsed >= lvRows then
  begin
    if lvRows = 0 then
      Rebuild(4)
    // mostly live rows: double; otherwise the dead rows give the room back
    else if FCount > lvRows shr 1 then
      Rebuild(Length(FBuckets) * 2)
    else
      Rebuild(Length(FBuckets));
  end;
  FEntries[FUsed].HashCode := aHashCode;
  FEntries[FUsed].Key := aKey;
  FEntries[FUsed].Obj := aObject;
  LinkEntry(FUsed);
  Inc(FUsed);
  Inc(FCount);
end;

// takes the entry out and returns its object, still alive
function TbpIntObjectStore.Unlink(aBucket: Integer): TObject;
var
  lvEntry: Integer;
begin
  lvEntry := FBuckets[aBucket];
  FBuckets[aBucket] := gcIntStoreDeletedBucket;
  Result := FEntries[lvEntry].Obj;
  FEntries[lvEntry].HashCode := gcIntStoreDeadHash;
  FEntries[lvEntry].Obj := nil;
  Dec(FCount);
end;

// aUntilEmpty for a dying store: what a destructor adds back would have no one left to free it
procedure TbpIntObjectStore.FreeAll(aUntilEmpty: Boolean);
var
  lvEntries: TbpIntObjectStoreEntryArray;
  lvUsed, i: Integer;
  lvFirstError: TObject;
begin
  lvFirstError := nil;
  repeat
    // emptied first: a destructor that reaches back into the store finds it consistent
    lvEntries := FEntries;
    lvUsed := FUsed;
    FEntries := nil;
    FBuckets := nil;
    FUsed := 0;
    FCount := 0;
    for i := 0 to lvUsed - 1 do
      try
        lvEntries[i].Obj.Free;
      except
        // a raising destructor must not leak the objects after it; the first error is raised at the end
        if lvFirstError = nil then
          lvFirstError := AcquireExceptionObject;
      end;
  until not aUntilEmpty or (FUsed = 0);
  if lvFirstError <> nil then
    raise lvFirstError;
end;

procedure TbpIntObjectStore.Add(aKey: Int64; aObject: TObject);
var
  lvHashCode: Integer;
begin
  CheckNotIterating;
  lvHashCode := IntStoreHashOf(aKey);
  if FindBucket(aKey, lvHashCode) >= 0 then
    raise EbpIntObjectStore.CreateFmt('Duplicate key: %d', [aKey]);
  Append(lvHashCode, aKey, aObject);
end;

procedure TbpIntObjectStore.AddOrSet(aKey: Int64; aObject: TObject);
var
  lvHashCode, lvBucket: Integer;
  lvOld: TObject;
begin
  CheckNotIterating;
  lvHashCode := IntStoreHashOf(aKey);
  lvBucket := FindBucket(aKey, lvHashCode);
  if lvBucket < 0 then
  begin
    Append(lvHashCode, aKey, aObject);
    Exit;
  end;
  lvOld := FEntries[FBuckets[lvBucket]].Obj;
  if lvOld = aObject then
    Exit;
  // stored before the free, so a raising destructor leaves the new object owned
  FEntries[FBuckets[lvBucket]].Obj := aObject;
  lvOld.Free;
end;

function TbpIntObjectStore.TryGet(aKey: Int64; out aObject: TObject): Boolean;
var
  lvEntry: Integer;
begin
  lvEntry := FindEntry(aKey);
  Result := lvEntry >= 0;
  if Result then
    aObject := FEntries[lvEntry].Obj
  else
    aObject := nil;
end;

function TbpIntObjectStore.ContainsKey(aKey: Int64): Boolean;
begin
  Result := FindEntry(aKey) >= 0;
end;

function TbpIntObjectStore.Extract(aKey: Int64; out aObject: TObject): Boolean;
var
  lvBucket: Integer;
begin
  aObject := nil;
  CheckNotIterating;
  lvBucket := FindBucket(aKey, IntStoreHashOf(aKey));
  Result := lvBucket >= 0;
  if Result then
    aObject := Unlink(lvBucket);
end;

function TbpIntObjectStore.Remove(aKey: Int64): Boolean;
var
  lvObject: TObject;
begin
  Result := Extract(aKey, lvObject);
  lvObject.Free;
end;

procedure TbpIntObjectStore.Clear;
begin
  CheckNotIterating;
  FreeAll(False);
end;

procedure TbpIntObjectStore.ForEach(aCallback: TbpIntObjectStoreForEach);
var
  i: Integer;
  lvStop: Boolean;
begin
  if not Assigned(aCallback) then
    Exit;
  lvStop := False;
  Inc(FIterating);
  try
    for i := 0 to FUsed - 1 do
      if FEntries[i].HashCode <> gcIntStoreDeadHash then
      begin
        aCallback(FEntries[i].Key, FEntries[i].Obj, lvStop);
        if lvStop then
          Exit;
      end;
  finally
    Dec(FIterating);
  end;
end;

function TbpIntObjectStore.GetKeys: TbpInt64DynArray;
var
  i, lvOut: Integer;
begin
  SetLength(Result, FCount);
  lvOut := 0;
  for i := 0 to FUsed - 1 do
    if FEntries[i].HashCode <> gcIntStoreDeadHash then
    begin
      Result[lvOut] := FEntries[i].Key;
      Inc(lvOut);
    end;
end;

function TbpIntObjectStore.GetItem(aKey: Int64): TObject;
var
  lvEntry: Integer;
begin
  lvEntry := FindEntry(aKey);
  if lvEntry < 0 then
    raise EbpIntObjectStore.CreateFmt('Key not found: %d', [aKey]);
  Result := FEntries[lvEntry].Obj;
end;

procedure TbpIntObjectStore.SetItem(aKey: Int64; aObject: TObject);
begin
  AddOrSet(aKey, aObject);
end;

end.
