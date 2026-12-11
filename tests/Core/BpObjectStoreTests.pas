unit BpObjectStoreTests;

{$TYPEINFO ON}

interface

uses
  TestFramework, SysUtils, Classes, BpObjectStore;

type
  TBpObjectStoreTests = class(TTestCase)
  private
    FStore: TbpObjectStore;
    FFreed: Integer;
    FVisited: TStringList;
    function NewItem: TObject;
    procedure CallGetMissing;
    procedure CallClear;
    procedure CollectCallback(const aKey: string; aObject: TObject; var aStop: Boolean);
    procedure RemoveInsideCallback(const aKey: string; aObject: TObject; var aStop: Boolean);
  public
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestRemoveReplaceClearAndDestroyFreeTheObject;
    procedure TestExtractAndSameInstanceDoNotFree;
    procedure TestDuplicateAddLeavesTheObjectWithTheCaller;
    procedure TestInsertionOrderSurvivesRemovesAndGrowth;
    procedure TestChurnOnAFewKeysKeepsLookupsRight;
    procedure TestCaseInsensitiveAndMissingKey;
    procedure TestForEachRefusesARemoveFromTheCallback;
    procedure TestADestructorMayRemoveAnotherKey;
    procedure TestADyingStoreFreesWhatADestructorAddsBack;
    procedure TestARaisingDestructorDoesNotLeakTheRest;
  end;

implementation

type
  // counts its own destruction into the test's counter
  TCountedItem = class
  private
    FFreed: PInteger;
  public
    constructor Create(aFreed: PInteger);
    destructor Destroy; override;
  end;

  // puts another object into the store while it is being freed
  TAddBackItem = class
  private
    FStore: TbpObjectStore;
    FLate: TObject;
  public
    constructor Create(aStore: TbpObjectStore; aLate: TObject);
    destructor Destroy; override;
  end;

  EbpObjectStoreTestError = class(Exception);

  // lives in a static buffer: a destructor that raises never releases its instance
  TRaisingItem = class
  public
    class function NewInstance: TObject; override;
    procedure FreeInstance; override;
    destructor Destroy; override;
  end;

  // removes a sibling key from the store while it is being freed
  TReachBackItem = class
  private
    FStore: TbpObjectStore;
    FSibling: string;
  public
    constructor Create(aStore: TbpObjectStore; const aSibling: string);
    destructor Destroy; override;
  end;

destructor TAddBackItem.Destroy;
begin
  FStore.Add('late', FLate);
  inherited Destroy;
end;

var
  gvRaisingItemBuffer: array[0..63] of Byte;

class function TRaisingItem.NewInstance: TObject;
begin
  Result := InitInstance(@gvRaisingItemBuffer);
end;

procedure TRaisingItem.FreeInstance;
begin
  CleanupInstance;
end;

destructor TRaisingItem.Destroy;
begin
  inherited Destroy;
  raise EbpObjectStoreTestError.Create('destructor failed');
end;

constructor TCountedItem.Create(aFreed: PInteger);
begin
  inherited Create;
  FFreed := aFreed;
end;

destructor TCountedItem.Destroy;
begin
  Inc(FFreed^);
  inherited Destroy;
end;

constructor TAddBackItem.Create(aStore: TbpObjectStore; aLate: TObject);
begin
  inherited Create;
  FStore := aStore;
  FLate := aLate;
end;

constructor TReachBackItem.Create(aStore: TbpObjectStore; const aSibling: string);
begin
  inherited Create;
  FStore := aStore;
  FSibling := aSibling;
end;

destructor TReachBackItem.Destroy;
begin
  FStore.Remove(FSibling);
  inherited Destroy;
end;

procedure TBpObjectStoreTests.SetUp;
begin
  FStore := TbpObjectStore.Create;
  FVisited := TStringList.Create;
  FFreed := 0;
end;

procedure TBpObjectStoreTests.TearDown;
begin
  FreeAndNil(FStore);
  FreeAndNil(FVisited);
end;

function TBpObjectStoreTests.NewItem: TObject;
begin
  Result := TCountedItem.Create(@FFreed);
end;

procedure TBpObjectStoreTests.CallClear;
begin
  FStore.Clear;
end;

procedure TBpObjectStoreTests.CallGetMissing;
begin
  FStore['missing'].Free;
end;

procedure TBpObjectStoreTests.CollectCallback(const aKey: string; aObject: TObject; var aStop: Boolean);
begin
  FVisited.Add(aKey);
end;

procedure TBpObjectStoreTests.RemoveInsideCallback(const aKey: string; aObject: TObject; var aStop: Boolean);
begin
  FStore.Remove(aKey);
end;

procedure TBpObjectStoreTests.TestRemoveReplaceClearAndDestroyFreeTheObject;
begin
  FStore.Add('a', NewItem);
  FStore.Add('b', NewItem);
  FStore.Add('c', NewItem);
  FStore.Add('d', NewItem);
  CheckTrue(FStore.Remove('a'));
  CheckEquals(1, FFreed, 'Remove');
  CheckFalse(FStore.Remove('a'), 'second Remove');
  FStore.AddOrSet('b', NewItem);
  CheckEquals(2, FFreed, 'replace');
  FStore['b'] := nil;
  CheckEquals(3, FFreed, 'replace by nil');
  CheckTrue(FStore.ContainsKey('b'), 'a nil object is still an entry');
  FStore.Clear;
  CheckEquals(5, FFreed, 'Clear');
  CheckEquals(0, FStore.Count);
  FStore.Add('e', NewItem);
  FreeAndNil(FStore);
  CheckEquals(6, FFreed, 'Destroy');
end;

procedure TBpObjectStoreTests.TestExtractAndSameInstanceDoNotFree;
var
  lvItem, lvOut: TObject;
begin
  lvItem := NewItem;
  FStore.Add('a', lvItem);
  FStore.AddOrSet('a', lvItem);
  CheckEquals(0, FFreed, 'same instance set again');
  CheckTrue(FStore.Extract('a', lvOut));
  CheckSame(lvItem, lvOut);
  CheckEquals(0, FFreed, 'Extract');
  CheckFalse(FStore.ContainsKey('a'));
  CheckFalse(FStore.Extract('a', lvOut), 'second Extract');
  lvItem.Free;
end;

procedure TBpObjectStoreTests.TestDuplicateAddLeavesTheObjectWithTheCaller;
var
  lvRejected: TObject;
begin
  FStore.Add('a', NewItem);
  lvRejected := NewItem;
  try
    FStore.Add('a', lvRejected);
    Fail('expected EbpObjectStore');
  except
    on E: EbpObjectStore do
      ;
  end;
  CheckEquals(0, FFreed, 'neither object was freed');
  CheckEquals(1, FStore.Count);
  CheckTrue(FStore['a'] <> lvRejected, 'the rejected object was not stored');
  lvRejected.Free;
  CheckEquals(1, FFreed, 'the caller still owned it');
end;

procedure TBpObjectStoreTests.TestInsertionOrderSurvivesRemovesAndGrowth;
var
  i: Integer;
  lvKeys, lvExpected: TStringList;
  lvObject: TObject;
begin
  lvKeys := TStringList.Create;
  lvExpected := TStringList.Create;
  try
    for i := 0 to 999 do
      FStore.Add('k' + IntToStr(i), NewItem);
    for i := 0 to 999 do
      if Odd(i) then
        FStore.Remove('k' + IntToStr(i))
      else
        lvExpected.Add('k' + IntToStr(i));
    // the growth that follows rebuilds over the dead rows
    for i := 1000 to 2999 do
    begin
      FStore.Add('k' + IntToStr(i), NewItem);
      lvExpected.Add('k' + IntToStr(i));
    end;
    CheckEquals(2500, FStore.Count);
    CheckEquals(500, FFreed);
    FStore.GetKeys(lvKeys);
    CheckEquals(lvExpected.Text, lvKeys.Text, 'GetKeys order');
    FStore.ForEach(CollectCallback);
    CheckEquals(lvExpected.Text, FVisited.Text, 'ForEach order');
    for i := 0 to 2999 do
      CheckEquals((i >= 1000) or not Odd(i), FStore.TryGet('k' + IntToStr(i), lvObject),
        'k' + IntToStr(i));
  finally
    lvExpected.Free;
    lvKeys.Free;
  end;
end;

procedure TBpObjectStoreTests.TestChurnOnAFewKeysKeepsLookupsRight;
var
  i: Integer;
begin
  // add and remove with a small live set: the index must shed deleted buckets, not fill up
  FStore.Add('keep', NewItem);
  for i := 0 to 9999 do
  begin
    FStore.Add('t' + IntToStr(i), NewItem);
    if i > 0 then
      CheckTrue(FStore.Remove('t' + IntToStr(i - 1)));
  end;
  CheckEquals(2, FStore.Count);
  CheckEquals(9999, FFreed);
  CheckTrue(FStore.ContainsKey('keep'));
  CheckTrue(FStore.ContainsKey('t9999'));
  CheckFalse(FStore.ContainsKey('t9998'));
end;

procedure TBpObjectStoreTests.TestCaseInsensitiveAndMissingKey;
var
  lvStore: TbpObjectStore;
  lvItem, lvOut: TObject;
begin
  lvItem := NewItem;
  FStore.Add('Key', lvItem);
  CheckFalse(FStore.TryGet('KEY', lvOut), 'case-sensitive by default');
  CheckNull(lvOut);
  CheckException(CallGetMissing, EbpObjectStore);
  lvStore := TbpObjectStore.Create(True);
  try
    lvStore.Add('Key', NewItem);
    lvStore.AddOrSet('KEY', NewItem);
    CheckEquals(1, lvStore.Count);
    CheckEquals(1, FFreed, 'the folded key replaced the first object');
    CheckTrue(lvStore.Remove('key'));
  finally
    lvStore.Free;
  end;
  CheckSame(lvItem, FStore['Key']);
end;

procedure TBpObjectStoreTests.TestForEachRefusesARemoveFromTheCallback;
begin
  FStore.Add('a', NewItem);
  try
    FStore.ForEach(RemoveInsideCallback);
    Fail('expected EbpObjectStore');
  except
    on E: EbpObjectStore do
      ;
  end;
  CheckEquals(0, FFreed);
  CheckTrue(FStore.Remove('a'), 'usable again after the refusal');
end;

procedure TBpObjectStoreTests.TestADestructorMayRemoveAnotherKey;
begin
  FStore.Add('sibling', NewItem);
  FStore.Add('owner', TReachBackItem.Create(FStore, 'sibling'));
  FStore.Add('other', NewItem);
  CheckTrue(FStore.Remove('owner'));
  CheckEquals(1, FFreed, 'the sibling went with its owner');
  CheckEquals(1, FStore.Count);
  CheckTrue(FStore.ContainsKey('other'));
  // Clear empties the store first, so the reach-back finds nothing and frees nothing twice
  FStore.Add('sibling', NewItem);
  FStore.Add('owner', TReachBackItem.Create(FStore, 'sibling'));
  FStore.Clear;
  CheckEquals(3, FFreed);
  CheckEquals(0, FStore.Count);
end;

procedure TBpObjectStoreTests.TestADyingStoreFreesWhatADestructorAddsBack;
begin
  FStore.Add('owner', TAddBackItem.Create(FStore, NewItem));
  FreeAndNil(FStore);
  CheckEquals(1, FFreed, 'the object added during Destroy was freed too');
end;

procedure TBpObjectStoreTests.TestARaisingDestructorDoesNotLeakTheRest;
begin
  FStore.Add('a', NewItem);
  FStore.Add('bad', TRaisingItem.Create);
  FStore.Add('c', NewItem);
  CheckException(CallClear, EbpObjectStoreTestError);
  CheckEquals(2, FFreed, 'the object after the raising one was freed');
  CheckEquals(0, FStore.Count);
end;

initialization
  RegisterTest(TBpObjectStoreTests.Suite);

end.
