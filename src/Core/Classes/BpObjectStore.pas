unit BpObjectStore;

// String key to one owned TObject, insertion ordered: a dense entry array and an open-addressing index of entry positions.
// Twin of BpIntObjectStore.pas: the engine is copied, not shared, so a fix here goes there too.

interface

uses
  SysUtils, Classes, BpKeyFold;

type
  // raised for missing keys, duplicate keys and a change while ForEach runs
  EbpObjectStore = class(Exception);

  // ForEach callback; set aStop to True to break the iteration
  TbpObjectStoreForEach = procedure(const aKey: string; aObject: TObject;
    var aStop: Boolean) of object;

  TbpObjectStoreEntry = record
    HashCode: Integer;
    Key: string;
    Obj: TObject;
  end;
  TbpObjectStoreEntryArray = array of TbpObjectStoreEntry;
  TbpObjectStoreBucketArray = array of Integer;

  TbpObjectStore = class
  private
    FEntries: TbpObjectStoreEntryArray;  // insertion order; a removed entry stays as a dead row until Rebuild
    FBuckets: TbpObjectStoreBucketArray; // entry position, or a free or deleted marker
    FUsed: Integer;                      // rows taken in FEntries, dead ones included
    FCount: Integer;
    FCaseInsensitive: Boolean;
    FIterating: Integer;  // depth, so a nested ForEach keeps the outer one guarded
    procedure CheckNotIterating;
    function HashOf(const aKey: string): Integer;
    // the bucket holding the key, else -1
    function FindBucket(const aKey: string; aHashCode: Integer): Integer;
    function FindEntry(const aKey: string): Integer;
    procedure LinkEntry(aEntry: Integer);
    procedure Rebuild(aBucketCount: Integer);
    procedure Append(aHashCode: Integer; const aKey: string; aObject: TObject);
    function Unlink(aBucket: Integer): TObject;
    procedure FreeAll(aUntilEmpty: Boolean);
    function GetItem(const aKey: string): TObject;
    procedure SetItem(const aKey: string; aObject: TObject);
  public
    constructor Create(aCaseInsensitive: Boolean = False);
    destructor Destroy; override;
    // the store owns aObject once the call returns; a duplicate key raises and leaves it with the caller
    procedure Add(const aKey: string; aObject: TObject);
    // frees the object it replaces, unless it is the same instance
    procedure AddOrSet(const aKey: string; aObject: TObject);
    function TryGet(const aKey: string; out aObject: TObject): Boolean;
    function ContainsKey(const aKey: string): Boolean;
    // frees the object
    function Remove(const aKey: string): Boolean;
    // hands the object back to the caller instead of freeing it
    function Extract(const aKey: string; out aObject: TObject): Boolean;
    procedure Clear;
    // visits in insertion order
    procedure ForEach(aCallback: TbpObjectStoreForEach);
    procedure GetKeys(aList: TStrings);
    property Count: Integer read FCount;
    property CaseInsensitive: Boolean read FCaseInsensitive;
    // raises EbpObjectStore on read of a missing key; write acts as AddOrSet
    property Items[const aKey: string]: TObject read GetItem write SetItem; default;
  end;

implementation

// per-unit names so amalgamated bundles can embed it beside the dictionaries
const
  gcStoreDeadHash = -1;       // entry row: removed
  gcStoreFreeBucket = -1;     // ends a probe
  gcStoreDeletedBucket = -2;  // a probe walks over it
  gcStorePositiveMask = not Integer($80000000);  // $7FFFFFFF

constructor TbpObjectStore.Create(aCaseInsensitive: Boolean);
begin
  inherited Create;
  FCaseInsensitive := aCaseInsensitive;
end;

destructor TbpObjectStore.Destroy;
begin
  try
    FreeAll(True);
  finally
    inherited Destroy;
  end;
end;

// one relation with the dictionaries and TbpStringList: equal keys hash equal
function TbpObjectStore.HashOf(const aKey: string): Integer;
begin
  // 0..MaxInt, so it can never collide with gcStoreDeadHash
  Result := Integer(BpKeyHash(aKey, FCaseInsensitive)) and gcStorePositiveMask;
end;

// a callback that adds or removes could free the object being visited
procedure TbpObjectStore.CheckNotIterating;
begin
  if FIterating > 0 then
    raise EbpObjectStore.Create('The store cannot be changed while ForEach runs');
end;

function TbpObjectStore.FindBucket(const aKey: string; aHashCode: Integer): Integer;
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
    if lvEntry = gcStoreFreeBucket then
    begin
      Result := -1;
      Exit;
    end;
    // cached hash comparison first, string compare only on hash match
    if (lvEntry >= 0) and (FEntries[lvEntry].HashCode = aHashCode) and
      BpKeyEquals(FEntries[lvEntry].Key, aKey, FCaseInsensitive) then
      Exit;
    Result := (Result + 1) and lvMask;
  end;
end;

function TbpObjectStore.FindEntry(const aKey: string): Integer;
begin
  Result := FindBucket(aKey, HashOf(aKey));
  if Result >= 0 then
    Result := FBuckets[Result];
end;

// a deleted bucket is not reused, so taken buckets equal FUsed and one is always free
procedure TbpObjectStore.LinkEntry(aEntry: Integer);
var
  lvMask, lvBucket: Integer;
begin
  lvMask := Length(FBuckets) - 1;
  lvBucket := FEntries[aEntry].HashCode and lvMask;
  while FBuckets[lvBucket] <> gcStoreFreeBucket do
    lvBucket := (lvBucket + 1) and lvMask;
  FBuckets[lvBucket] := aEntry;
end;

// drops the dead rows and the deleted buckets; aBucketCount is a power of two
procedure TbpObjectStore.Rebuild(aBucketCount: Integer);
var
  lvOldEntries, lvNewEntries: TbpObjectStoreEntryArray;
  lvNewBuckets: TbpObjectStoreBucketArray;
  lvOldUsed, i: Integer;
begin
  if aBucketCount <= 0 then
    OutOfMemoryError;
  // sized aside, so running out of memory leaves the store as it was
  SetLength(lvNewBuckets, aBucketCount);
  // rows for a 75% load: the index is never full
  SetLength(lvNewEntries, aBucketCount shr 1 + aBucketCount shr 2);
  for i := 0 to aBucketCount - 1 do
    lvNewBuckets[i] := gcStoreFreeBucket;
  lvOldEntries := FEntries;
  lvOldUsed := FUsed;
  FEntries := lvNewEntries;
  FBuckets := lvNewBuckets;
  FUsed := 0;
  for i := 0 to lvOldUsed - 1 do
    if lvOldEntries[i].HashCode <> gcStoreDeadHash then
    begin
      // moved as raw bits: a field copy would pay a refcount pair per key
      System.Move(lvOldEntries[i], FEntries[FUsed], SizeOf(TbpObjectStoreEntry));
      // the old row must forget the key it no longer owns, or finalisation frees it
      FillChar(lvOldEntries[i], SizeOf(TbpObjectStoreEntry), 0);
      LinkEntry(FUsed);
      Inc(FUsed);
    end;
end;

procedure TbpObjectStore.Append(aHashCode: Integer; const aKey: string; aObject: TObject);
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
function TbpObjectStore.Unlink(aBucket: Integer): TObject;
var
  lvEntry: Integer;
begin
  lvEntry := FBuckets[aBucket];
  FBuckets[aBucket] := gcStoreDeletedBucket;
  Result := FEntries[lvEntry].Obj;
  FEntries[lvEntry].HashCode := gcStoreDeadHash;
  FEntries[lvEntry].Key := '';
  FEntries[lvEntry].Obj := nil;
  Dec(FCount);
end;

// aUntilEmpty for a dying store: what a destructor adds back would have no one left to free it
procedure TbpObjectStore.FreeAll(aUntilEmpty: Boolean);
var
  lvEntries: TbpObjectStoreEntryArray;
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

procedure TbpObjectStore.Add(const aKey: string; aObject: TObject);
var
  lvHashCode: Integer;
begin
  CheckNotIterating;
  lvHashCode := HashOf(aKey);
  if FindBucket(aKey, lvHashCode) >= 0 then
    raise EbpObjectStore.CreateFmt('Duplicate key: "%s"', [aKey]);
  Append(lvHashCode, aKey, aObject);
end;

procedure TbpObjectStore.AddOrSet(const aKey: string; aObject: TObject);
var
  lvHashCode, lvBucket: Integer;
  lvOld: TObject;
begin
  CheckNotIterating;
  lvHashCode := HashOf(aKey);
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

function TbpObjectStore.TryGet(const aKey: string; out aObject: TObject): Boolean;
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

function TbpObjectStore.ContainsKey(const aKey: string): Boolean;
begin
  Result := FindEntry(aKey) >= 0;
end;

function TbpObjectStore.Extract(const aKey: string; out aObject: TObject): Boolean;
var
  lvBucket: Integer;
begin
  aObject := nil;
  CheckNotIterating;
  lvBucket := FindBucket(aKey, HashOf(aKey));
  Result := lvBucket >= 0;
  if Result then
    aObject := Unlink(lvBucket);
end;

function TbpObjectStore.Remove(const aKey: string): Boolean;
var
  lvObject: TObject;
begin
  Result := Extract(aKey, lvObject);
  lvObject.Free;
end;

procedure TbpObjectStore.Clear;
begin
  CheckNotIterating;
  FreeAll(False);
end;

procedure TbpObjectStore.ForEach(aCallback: TbpObjectStoreForEach);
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
      if FEntries[i].HashCode <> gcStoreDeadHash then
      begin
        aCallback(FEntries[i].Key, FEntries[i].Obj, lvStop);
        if lvStop then
          Exit;
      end;
  finally
    Dec(FIterating);
  end;
end;

procedure TbpObjectStore.GetKeys(aList: TStrings);
var
  i: Integer;
begin
  aList.BeginUpdate;
  try
    aList.Clear;
    for i := 0 to FUsed - 1 do
      if FEntries[i].HashCode <> gcStoreDeadHash then
        aList.Add(FEntries[i].Key);
  finally
    aList.EndUpdate;
  end;
end;

function TbpObjectStore.GetItem(const aKey: string): TObject;
var
  lvEntry: Integer;
begin
  lvEntry := FindEntry(aKey);
  if lvEntry < 0 then
    raise EbpObjectStore.CreateFmt('Key not found: "%s"', [aKey]);
  Result := FEntries[lvEntry].Obj;
end;

procedure TbpObjectStore.SetItem(const aKey: string; aObject: TObject);
begin
  AddOrSet(aKey, aObject);
end;

end.
