unit BpIntObjectStoreTests;

{$TYPEINFO ON}

interface

uses
  TestFramework, SysUtils, BpIntDictionary, BpIntObjectStore;

type
  TBpIntObjectStoreTests = class(TTestCase)
  private
    FStore: TbpIntObjectStore;
    FFreed: Integer;
    function NewItem: TObject;
    procedure RemoveInsideCallback(aKey: Int64; aObject: TObject; var aStop: Boolean);
  public
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestOwnership;
    procedure TestInsertionOrderSurvivesRemovesAndGrowth;
    procedure TestForEachRefusesARemoveFromTheCallback;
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

procedure TBpIntObjectStoreTests.SetUp;
begin
  FStore := TbpIntObjectStore.Create;
  FFreed := 0;
end;

procedure TBpIntObjectStoreTests.TearDown;
begin
  FreeAndNil(FStore);
end;

function TBpIntObjectStoreTests.NewItem: TObject;
begin
  Result := TCountedItem.Create(@FFreed);
end;

procedure TBpIntObjectStoreTests.RemoveInsideCallback(aKey: Int64; aObject: TObject; var aStop: Boolean);
begin
  FStore.Remove(aKey);
end;

procedure TBpIntObjectStoreTests.TestOwnership;
var
  lvItem, lvOut, lvRejected: TObject;
begin
  lvItem := NewItem;
  FStore.Add(-1, lvItem);
  FStore.Add(0, NewItem);
  FStore.Add(High(Int64), NewItem);
  lvRejected := NewItem;
  try
    FStore.Add(-1, lvRejected);
    Fail('expected EbpIntObjectStore');
  except
    on E: EbpIntObjectStore do
      ;
  end;
  CheckTrue(FStore[-1] = lvItem, 'the rejected object was not stored');
  FStore.AddOrSet(-1, lvItem);
  CheckEquals(0, FFreed, 'a refused Add and the same instance set again free nothing');
  lvRejected.Free;
  FFreed := 0;
  CheckTrue(FStore.Extract(-1, lvOut));
  CheckSame(lvItem, lvOut);
  lvItem.Free;
  CheckEquals(1, FFreed, 'Extract left the free to the caller');
  CheckTrue(FStore.Remove(0));
  CheckFalse(FStore.Remove(0), 'second Remove');
  CheckEquals(2, FFreed, 'Remove');
  FStore[High(Int64)] := NewItem;
  CheckEquals(3, FFreed, 'replace');
  FStore.Clear;
  CheckEquals(4, FFreed, 'Clear');
  FStore.Add(5, NewItem);
  FreeAndNil(FStore);
  CheckEquals(5, FFreed, 'Destroy');
end;

procedure TBpIntObjectStoreTests.TestInsertionOrderSurvivesRemovesAndGrowth;
var
  i, lvOut: Integer;
  lvKeys: TbpInt64DynArray;
  lvObject: TObject;
begin
  // keys step by 2^32, so the low half alone tells none of them apart
  for i := 0 to 999 do
    FStore.Add(Int64(i) shl 32, NewItem);
  for i := 0 to 999 do
    if Odd(i) then
      FStore.Remove(Int64(i) shl 32);
  // the growth that follows rebuilds over the dead rows
  for i := 1000 to 2999 do
    FStore.Add(Int64(i) shl 32, NewItem);
  CheckEquals(2500, FStore.Count);
  CheckEquals(500, FFreed);
  lvKeys := FStore.GetKeys;
  CheckEquals(2500, Length(lvKeys));
  lvOut := 0;
  for i := 0 to 2999 do
  begin
    CheckEquals((i >= 1000) or not Odd(i), FStore.TryGet(Int64(i) shl 32, lvObject), IntToStr(i));
    if (i >= 1000) or not Odd(i) then
    begin
      CheckTrue(lvKeys[lvOut] = Int64(i) shl 32, 'order at ' + IntToStr(lvOut));
      Inc(lvOut);
    end;
  end;
end;

procedure TBpIntObjectStoreTests.TestForEachRefusesARemoveFromTheCallback;
begin
  FStore.Add(1, NewItem);
  try
    FStore.ForEach(RemoveInsideCallback);
    Fail('expected EbpIntObjectStore');
  except
    on E: EbpIntObjectStore do
      ;
  end;
  CheckEquals(0, FFreed);
  CheckTrue(FStore.Remove(1), 'usable again after the refusal');
end;

initialization
  RegisterTest(TBpIntObjectStoreTests.Suite);

end.
