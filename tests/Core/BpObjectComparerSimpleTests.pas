unit BpObjectComparerSimpleTests;

{$TYPEINFO ON}

interface

uses
  TestFramework, BpObjectComparer, BpObjectComparerSimpleClasses, Variants;

type
  TestTBpObjectComparer = class(TTestCase)
  private
    FObjA: TTestClassA;
    FObjB: TTestClassB;
    // helpers passed to CheckException
    procedure CompareOldNil;
    procedure CompareNewNil;
    procedure CompareBothNil;
    procedure CompareDifferentClasses;
    procedure CompareAsStringNewNil;
    procedure CompareNegativeTolerance;
    // a zero renders as '' so the empty placeholder shows, anything else carries the property name
    function MarkedValue(const aProp: string; const aValue: Variant): string;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestCompareObjectsWithNoDifferences;
    procedure TestCompareObjectsWithDifferences;
    procedure TestNilArgumentsRaise;
    procedure TestMismatchedClassesRaise;
    procedure TestChangedItemClassIsOneDifference;
    procedure TestCompareWideCharProperties;
    procedure TestCompareInt64Properties;
    procedure TestNestedObjectPropertiesAreWalked;
    procedure TestNilNestedObjectIsOneDifference;
    procedure TestComponentReferenceComparesByIdentity;
    procedure TestObjectCycleTerminates;
    procedure TestCollectionReachableFromItsItemTerminates;
    procedure TestCompareObjectsAsString;
    procedure TestLastBitFloatDifferenceIsExactByDefault;
    procedure TestFloatWithinToleranceIsNoDifference;
    procedure TestFloatBeyondToleranceIsADifference;
    procedure TestDateTimeIgnoresTolerance;
    procedure TestNegativeToleranceRaises;
    procedure TestExcludedNameIsSkippedAtAnyDepth;
    procedure TestExcludedPathIsSkippedOnlyThere;
    procedure TestExcludedPathIgnoresItemIndex;
    procedure TestExcludedObjectSkipsItsSubtree;
    procedure TestCompareObjectsAsStringWithOptions;
    procedure TestStringsPropertyComparesByText;
    procedure TestComponentRootsAreWalked;

    procedure TestCompareWithSameCollectionData;
    procedure TestCompareWithDifferentCollectionData;
    procedure TestCompareWithEmptyAndPopulatedCollection;
    procedure TestAddedAndRemovedItemFields;
    procedure TestNilCollectionProperty;
    procedure TestIncomparableVariantProperties;
    procedure TestCompareCollectionsWithDifferentNames;

    procedure TestCompareCollectionsWithDifferentCharProps;
    procedure TestCompareCollectionsWithDifferentFloatProps;
    procedure TestCompareCollectionsWithDifferentEnumProps;
    procedure TestCompareCollectionsWithMultipleDifferences;
    procedure TestCompareCollectionsWithItemsInDifferentOrder;
    procedure TestDuplicateIdsPairUpInOrder;
    procedure TestMixedCollectionPairsEachNewItemOnce;
    procedure TestCompareCollectionsWithSameIndexNoUniqueId;
    procedure TestCompareCollectionsWithDifferentLengthsNoUniqueId;
    procedure TestCompareEmptyAndPopulatedCollectionNoUniqueId;

    procedure TestStripIndexFromProperty_NoBrackets;
    procedure TestStripIndexFromProperty_WithBrackets;
    procedure TestStripIndexFromProperty_EmptyString;
    procedure TestStripIndexFromProperty_NestedBrackets;
    procedure TestStripIndexFromProperty_OnlyBrackets;
    procedure TestStripIndexFromProperty_BracketsAtEdges;

    procedure TestDiffEntriesFollowTheFieldList;
    procedure TestDiffEntriesValueCallback;
    procedure TestDiffEntriesIgnoreTheItemIndex;
    procedure TestDiffEntriesAppendTheUnlisted;
  end;

  TestTInterfacedCollectionItem = class(TTestCase)
  published
    procedure TestItemDoesNotPinARefCountedOwner;
    procedure TestItemReferenceKeepsTheOwnerAlive;
    procedure TestUncountedOwnerAndNoOwnerReturnMinusOne;
  end;

implementation

uses
  SysUtils, Classes, StrUtils, BpObjectComparerCollectionClasses;

procedure TestTBpObjectComparer.SetUp;
begin
  inherited;
  FObjA := TTestClassA.Create;
  FObjB := TTestClassB.Create;
end;

procedure TestTBpObjectComparer.TearDown;
begin
  FObjA.Free;
  FObjB.Free;
  inherited;
end;

procedure TestTBpObjectComparer.CompareOldNil;
begin
  TbpObjectComparer.CompareObjects(nil, FObjA);
end;

procedure TestTBpObjectComparer.CompareNewNil;
begin
  TbpObjectComparer.CompareObjects(FObjA, nil);
end;

procedure TestTBpObjectComparer.CompareBothNil;
begin
  TbpObjectComparer.CompareObjects(nil, nil);
end;

procedure TestTBpObjectComparer.CompareDifferentClasses;
begin
  TbpObjectComparer.CompareObjects(FObjA, FObjB);
end;

procedure TestTBpObjectComparer.CompareAsStringNewNil;
begin
  TbpObjectComparer.CompareObjectsAsString(FObjA, nil);
end;

procedure TestTBpObjectComparer.CompareNegativeTolerance;
begin
  TbpObjectComparer.CompareObjects(FObjA, FObjA, -0.001, []);
end;

// the next representable Double above aValue, the kind of gap a DB round trip leaves
function NextDouble(aValue: Double): Double;
var
  lvBits: Int64 absolute Result;
begin
  Result := aValue;
  Inc(lvBits);
end;

// nil used to be an access violation on aOld.ClassInfo or inside GetPropValue
procedure TestTBpObjectComparer.TestNilArgumentsRaise;
begin
  CheckException(CompareOldNil, EbpObjectComparer);
  CheckException(CompareNewNil, EbpObjectComparer);
  CheckException(CompareBothNil, EbpObjectComparer);
  CheckException(CompareAsStringNewNil, EbpObjectComparer);
end;

// aOld's property list read against aNew used to end in EPropertyError
procedure TestTBpObjectComparer.TestMismatchedClassesRaise;
begin
  CheckException(CompareDifferentClasses, EbpObjectComparer);
end;

// inside a collection a changed item class is data, so it is reported and not walked
procedure TestTBpObjectComparer.TestChangedItemClassIsOneDifference;
var
  Obj1, Obj2: TTestClassWithCollection;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassWithCollection.Create;
  Obj2 := TTestClassWithCollection.Create;
  try
    Obj1.MyCollection.Add.Name := 'same';
    with TSimpleTestItemSub.Create(Obj2.MyCollection) do
    begin
      Name := 'changed';
      Extra := 5;
    end;

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(1, Length(Diffs), 'the class change is the whole difference');
    CheckEquals('MyCollection[0]', Diffs[0].OldPropPath, 'old path');
    CheckEquals('MyCollection[0]', Diffs[0].NewPropPath, 'new path');
    CheckEquals('TSimpleTestItem', VarToStr(Diffs[0].OldValue), 'old class');
    CheckEquals('TSimpleTestItemSub', VarToStr(Diffs[0].NewValue), 'new class');
    CheckEquals('0', Diffs[0].Idx, 'the item index');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestCompareObjectsWithNoDifferences;
var
  Obj1, Obj2: TTestClassA;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassA.Create;
  Obj2 := TTestClassA.Create;
  try
    Obj1.IntegerProp := 10;
    Obj2.IntegerProp := 10;
    Obj1.StringProp := 'Test';
    Obj2.StringProp := 'Test';

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(0, Length(Diffs), 'There should be no differences');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestCompareObjectsWithDifferences;
var
  Obj1, Obj2: TTestClassB;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassB.Create;
  Obj2 := TTestClassB.Create;
  try
    Obj1.CharProp := 'A';
    Obj2.CharProp := 'B';
    Obj1.FloatProp := 1.1;
    Obj2.FloatProp := 1.2;

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(2, Length(Diffs), 'There should be two differences');

    CheckEquals('CharProp', Diffs[0].OldPropPath, 'First difference should be in CharProp');
    CheckEquals('A', VarToStr(Diffs[0].OldValue), 'Old value of CharProp should be A');
    CheckEquals('B', VarToStr(Diffs[0].NewValue), 'New value of CharProp should be B');

    CheckEquals('FloatProp', Diffs[1].OldPropPath, 'Second difference should be in FloatProp');
    CheckTrue(VarIsFloat(Diffs[1].OldValue) and VarIsFloat(Diffs[1].NewValue), 'Old and New values of FloatProp should be floats');
    CheckEquals(1.1, Diffs[1].OldValue, 0.001, 'Old value of FloatProp should be 1.1');
    CheckEquals(1.2, Diffs[1].NewValue, 0.001, 'New value of FloatProp should be 1.2');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

// two WideChars sharing a low byte used to compare equal on a pre-2009 Char
procedure TestTBpObjectComparer.TestCompareWideCharProperties;
var
  Obj1, Obj2: TTestClassB;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassB.Create;
  Obj2 := TTestClassB.Create;
  try
    Obj1.WideCharProp := WideChar($0041);
    Obj2.WideCharProp := WideChar($0141);

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(1, Length(Diffs), 'the two wide chars differ');
    CheckEquals('WideCharProp', Diffs[0].OldPropPath, 'property path');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

// tkInt64 was missing from the handled kinds, so an Int64 property was never compared
procedure TestTBpObjectComparer.TestCompareInt64Properties;
var
  Obj2: TTestClassA;
  Diffs: TPropDifferences;
  OldValue, NewValue: Int64;
begin
  Obj2 := TTestClassA.Create;
  try
    FObjA.Int64Prop := $100000000;
    Obj2.Int64Prop := $100000000;
    Diffs := TbpObjectComparer.CompareObjects(FObjA, Obj2);
    CheckEquals(0, Length(Diffs), 'equal values');

    Obj2.Int64Prop := $200000000;
    Diffs := TbpObjectComparer.CompareObjects(FObjA, Obj2);
    CheckEquals(1, Length(Diffs), 'the values differ above the low 32 bits only');
    CheckEquals('Int64Prop', Diffs[0].OldPropPath, 'property path');
    OldValue := Diffs[0].OldValue;
    NewValue := Diffs[0].NewValue;
    CheckEquals($100000000, OldValue, 'old value');
    CheckEquals($200000000, NewValue, 'new value');
  finally
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestNestedObjectPropertiesAreWalked;
var
  Node1, Node2: TTestNode;
  Diffs: TPropDifferences;
begin
  Node1 := TTestNode.Create;
  Node2 := TTestNode.Create;
  try
    Node1.Inner.StringProp := 'before';
    Node2.Inner.StringProp := 'after';

    Diffs := TbpObjectComparer.CompareObjects(Node1, Node2);
    CheckEquals(1, Length(Diffs), 'the nested change is found');
    CheckEquals('Inner.StringProp', Diffs[0].OldPropPath, 'old path');
    CheckEquals('Inner.StringProp', Diffs[0].NewPropPath, 'new path');
    CheckEquals('before', VarToStr(Diffs[0].OldValue), 'old value');
    CheckEquals('after', VarToStr(Diffs[0].NewValue), 'new value');
  finally
    Node1.Free;
    Node2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestNilNestedObjectIsOneDifference;
var
  Node1, Node2: TTestNode;
  Diffs: TPropDifferences;
begin
  Node1 := TTestNode.Create;
  Node2 := TTestNode.Create;
  try
    Node1.Inner.StringProp := 'kept';
    Node2.Inner.Free;
    Node2.Inner := nil;

    Diffs := TbpObjectComparer.CompareObjects(Node1, Node2);
    CheckEquals(1, Length(Diffs), 'the vanished object is one difference, its properties are not walked');
    CheckEquals('Inner', Diffs[0].OldPropPath, 'property path');
    CheckEquals('Exists in old', VarToStr(Diffs[0].OldValue), 'old value');
    CheckEquals('Missing in new', VarToStr(Diffs[0].NewValue), 'new value');

    Diffs := TbpObjectComparer.CompareObjects(Node2, Node1);
    CheckEquals(1, Length(Diffs), 'and one the other way round');
    CheckEquals('Missing in old', VarToStr(Diffs[0].OldValue), 'old value');
    CheckEquals('Exists in new', VarToStr(Diffs[0].NewValue), 'new value');
  finally
    Node1.Free;
    Node2.Free;
  end;
end;

// a component is a reference, as in streaming, so its own properties are not diffed
procedure TestTBpObjectComparer.TestComponentReferenceComparesByIdentity;
var
  Node1, Node2: TTestNode;
  Shared, Other: TComponent;
  Diffs: TPropDifferences;
begin
  Node1 := TTestNode.Create;
  Node2 := TTestNode.Create;
  Shared := TComponent.Create(nil);
  Other := TComponent.Create(nil);
  try
    Shared.Name := 'Shared';
    Node1.Ref := Shared;
    Node2.Ref := Shared;
    Diffs := TbpObjectComparer.CompareObjects(Node1, Node2);
    CheckEquals(0, Length(Diffs), 'the same component on both sides');

    Node2.Ref := Other;
    Diffs := TbpObjectComparer.CompareObjects(Node1, Node2);
    CheckEquals(1, Length(Diffs), 'a different component is one difference');
    CheckEquals('Ref', Diffs[0].OldPropPath, 'property path');
    CheckEquals('Shared', VarToStr(Diffs[0].OldValue), 'the name when it has one');
    CheckEquals('TComponent', VarToStr(Diffs[0].NewValue), 'the class when it has none');
  finally
    Node1.Free;
    Node2.Free;
    Shared.Free;
    Other.Free;
  end;
end;

// a node whose Next points back at it used to be an unbounded descent
procedure TestTBpObjectComparer.TestObjectCycleTerminates;
var
  Head1, Tail1, Head2, Tail2: TTestNode;
  Diffs: TPropDifferences;
begin
  Head1 := TTestNode.Create;
  Tail1 := TTestNode.Create;
  Head2 := TTestNode.Create;
  Tail2 := TTestNode.Create;
  try
    Head1.Next := Tail1;
    Tail1.Next := Head1;
    Head2.Next := Tail2;
    Tail2.Next := Head2;
    Tail1.Value := 1;
    Tail2.Value := 2;

    Diffs := TbpObjectComparer.CompareObjects(Head1, Head2);
    CheckEquals(1, Length(Diffs), 'the tail is compared once, the way back is not followed');
    CheckEquals('Next.Value', Diffs[0].OldPropPath, 'property path');
  finally
    Head1.Free;
    Tail1.Free;
    Head2.Free;
    Tail2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestCollectionReachableFromItsItemTerminates;
var
  Obj1, Obj2: TTestClassWithSelfRefCollection;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassWithSelfRefCollection.Create;
  Obj2 := TTestClassWithSelfRefCollection.Create;
  try
    TSelfRefItem(Obj1.Items.Add).Value := 1;
    TSelfRefItem(Obj2.Items.Add).Value := 2;

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(1, Length(Diffs), 'the item is compared once');
    CheckEquals('Items[0].Value', Diffs[0].OldPropPath, 'property path');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestCompareObjectsAsString;
var
  Obj1, Obj2: TTestClassC;
  DiffStr: string;
begin
  Obj1 := TTestClassC.Create;
  Obj2 := TTestClassC.Create;
  try
    Obj1.EnumProp := meFirst;
    Obj2.EnumProp := meSecond;
    Obj1.VariantProp := 'Variant1';
    Obj2.VariantProp := 'Variant2';

    DiffStr := TbpObjectComparer.CompareObjectsAsString(Obj1, Obj2);
    CheckNotEquals('', DiffStr, 'The difference string should not be empty');

    CheckTrue(AnsiContainsStr(DiffStr, 'EnumProp; OldValue: meFirst; NewValue: meSecond'), 'Difference in EnumProp should be correctly formatted in DiffStr');
    CheckTrue(AnsiContainsStr(DiffStr, 'VariantProp; OldValue: Variant1; NewValue: Variant2'), 'Difference in VariantProp should be correctly formatted in DiffStr');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestCompareWithSameCollectionData;
var
  Obj1, Obj2: TTestClassWithCollectionUnique;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassWithCollectionUnique.Create;
  Obj2 := TTestClassWithCollectionUnique.Create;
  try
    Obj1.MyCollection.Add.ID := 2;
    Obj2.MyCollection.Add.ID := 2;

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(0, Length(Diffs), 'Collections are identical, no differences should be found');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestCompareWithDifferentCollectionData;
var
  Obj1, Obj2: TTestClassWithCollectionUnique;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassWithCollectionUnique.Create;
  Obj2 := TTestClassWithCollectionUnique.Create;
  try
    Obj1.MyCollection.Add.ID := 1;
    Obj2.MyCollection.Add.ID := 2;

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(2, Length(Diffs), 'Should find differences in collections for each item');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestCompareWithEmptyAndPopulatedCollection;
var
  Obj1, Obj2: TTestClassWithCollectionUnique;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassWithCollectionUnique.Create;
  Obj2 := TTestClassWithCollectionUnique.Create;
  try
    Obj2.MyCollection.Add.ID := 1;

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(2, Length(Diffs), 'Should find differences for count and the missing item');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

// a nil collection on one side used to be an access violation
procedure TestTBpObjectComparer.TestNilCollectionProperty;
var
  Obj1, Obj2: TTestClassWithCollectionUnique;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassWithCollectionUnique.Create;
  Obj2 := TTestClassWithCollectionUnique.Create;
  try
    Obj1.MyCollection.Add.ID := 1;
    Obj2.MyCollection.Free;
    Obj2.MyCollection := nil;

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(1, Length(Diffs), 'the vanished collection is one difference');
    CheckEquals('MyCollection', Diffs[0].OldPropPath, 'property path');
    CheckEquals('Exists in old', VarToStr(Diffs[0].OldValue), 'old value');
    CheckEquals('Missing in new', VarToStr(Diffs[0].NewValue), 'new value');

    Diffs := TbpObjectComparer.CompareObjects(Obj2, Obj1);
    CheckEquals(1, Length(Diffs), 'and one the other way round');
    CheckEquals('Missing in old', VarToStr(Diffs[0].OldValue), 'old value');
    CheckEquals('Exists in new', VarToStr(Diffs[0].NewValue), 'new value');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

// a string against a number used to abort the whole comparison
procedure TestTBpObjectComparer.TestIncomparableVariantProperties;
var
  Obj1, Obj2: TTestClassC;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassC.Create;
  Obj2 := TTestClassC.Create;
  try
    Obj1.VariantProp := 'not a number';
    Obj2.VariantProp := 42;
    // the premise: this pair really is incomparable, or the test guards nothing
    try
      Check(Obj1.VariantProp <> Obj2.VariantProp);
      Fail('expected EVariantError from the bare comparison');
    except
      on E: ETestFailure do
        raise;
      on E: EVariantError do
        Check(True);
    end;

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(1, Length(Diffs), 'the pair is reported, not raised');
    CheckEquals('VariantProp', Diffs[0].OldPropPath, 'property path');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

// the marker text used to land in NewPropPath and shift every later argument
procedure TestTBpObjectComparer.TestAddedAndRemovedItemFields;
var
  Obj1, Obj2: TTestClassWithCollectionUnique;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassWithCollectionUnique.Create;
  Obj2 := TTestClassWithCollectionUnique.Create;
  try
    Obj1.MyCollection.Add.ID := 7;

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(2, Length(Diffs), 'count plus the removed item');
    CheckEquals('MyCollection[0]', Diffs[1].OldPropPath, 'old path');
    CheckEquals('MyCollection[0]', Diffs[1].NewPropPath, 'new path');
    CheckEquals('Exists in old', VarToStr(Diffs[1].OldValue), 'old value');
    CheckEquals('Missing in new', VarToStr(Diffs[1].NewValue), 'new value');
    CheckEquals('7', Diffs[1].Idx, 'the unique id is the index');

    Diffs := TbpObjectComparer.CompareObjects(Obj2, Obj1);
    CheckEquals(2, Length(Diffs), 'count plus the added item');
    CheckEquals('MyCollection[0]', Diffs[1].OldPropPath, 'old path');
    CheckEquals('MyCollection[0]', Diffs[1].NewPropPath, 'new path');
    CheckEquals('Missing in old', VarToStr(Diffs[1].OldValue), 'old value');
    CheckEquals('Exists in new', VarToStr(Diffs[1].NewValue), 'new value');
    CheckEquals('0', Diffs[1].Idx, 'the item index');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestCompareCollectionsWithDifferentNames;
var
  Obj1, Obj2: TTestClassWithCollectionUnique;
  Item1, Item2: TSimpleTestItemUnique;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassWithCollectionUnique.Create;
  Obj2 := TTestClassWithCollectionUnique.Create;
  try
    Item1 := Obj1.MyCollection.Add;
    Item1.ID := 5;
    Item1.Name := 'Item1';

    Item2 := Obj2.MyCollection.Add;
    Item2.ID := 5;
    Item2.Name := 'Item2';

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(1, Length(Diffs), 'One difference expected');
    CheckEquals('MyCollection[0].Name', Diffs[0].OldPropPath, 'Property path should match');
    CheckEquals('Item1', Diffs[0].OldValue, 'Old value should match');
    CheckEquals('Item2', Diffs[0].NewValue, 'New value should match');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestCompareCollectionsWithDifferentCharProps;
var
  Obj1, Obj2: TTestClassWithCollectionUnique;
  Item1, Item2: TSimpleTestItemUnique;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassWithCollectionUnique.Create;
  Obj2 := TTestClassWithCollectionUnique.Create;
  try
    Item1 := Obj1.MyCollection.Add;
    Item1.ID := 5;
    Item1.CharProp := 'A';

    Item2 := Obj2.MyCollection.Add;
    Item2.ID := 5;
    Item2.CharProp := 'B';

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(1, Length(Diffs), 'One difference expected');
    CheckEquals('MyCollection[0].CharProp', Diffs[0].OldPropPath, 'Property path should match');
    CheckEquals('A', Diffs[0].OldValue, 'Old value should match');
    CheckEquals('B', Diffs[0].NewValue, 'New value should match');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestCompareCollectionsWithDifferentFloatProps;
var
  Obj1, Obj2: TTestClassWithCollectionUnique;
  Item1, Item2: TSimpleTestItemUnique;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassWithCollectionUnique.Create;
  Obj2 := TTestClassWithCollectionUnique.Create;
  try
    Item1 := Obj1.MyCollection.Add;
    Item1.ID := 5;
    Item1.FloatProp := 1.0;

    Item2 := Obj2.MyCollection.Add;
    Item2.ID := 5;
    Item2.FloatProp := 2.0;

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(1, Length(Diffs), 'One difference expected');
    CheckEquals('MyCollection[0].FloatProp', Diffs[0].OldPropPath, 'Property path should match');
    CheckEquals(1.0, VarAsType(Diffs[0].OldValue, varDouble), 0.001, 'Old value should match');
    CheckEquals(2.0, VarAsType(Diffs[0].NewValue, varDouble), 0.001, 'New value should match');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestCompareCollectionsWithDifferentEnumProps;
var
  Obj1, Obj2: TTestClassWithCollectionUnique;
  Item1, Item2: TSimpleTestItemUnique;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassWithCollectionUnique.Create;
  Obj2 := TTestClassWithCollectionUnique.Create;
  try
    Item1 := Obj1.MyCollection.Add;
    Item1.ID := 5;
    Item1.EnumProp := meValueOne;

    Item2 := Obj2.MyCollection.Add;
    Item2.ID := 5;
    Item2.EnumProp := meValueTwo;

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(1, Length(Diffs), 'One difference expected');
    CheckEquals('MyCollection[0].EnumProp', Diffs[0].OldPropPath, 'Property path should match');

    CheckEquals('meValueOne', Diffs[0].OldValue, 'Old value should match');
    CheckEquals('meValueTwo', Diffs[0].NewValue, 'New value should match');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestCompareCollectionsWithMultipleDifferences;
var
  Obj1, Obj2: TTestClassWithCollectionUnique;
  Item1, Item2: TSimpleTestItemUnique;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassWithCollectionUnique.Create;
  Obj2 := TTestClassWithCollectionUnique.Create;
  try
    Item1 := Obj1.MyCollection.Add;
    Item1.ID := 5;
    Item1.Name := 'Item1';
    Item1.CharProp := 'A';
    Item1.FloatProp := 1.0;
    Item1.EnumProp := meValueOne;

    Item2 := Obj2.MyCollection.Add;
    Item2.ID := 5;
    Item2.Name := 'Item2';
    Item2.CharProp := 'B';
    Item2.FloatProp := 2.0;
    Item2.EnumProp := meValueTwo;

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(4, Length(Diffs), 'Four differences expected');

    CheckEquals('MyCollection[0].CharProp', Diffs[0].OldPropPath);
    CheckEquals('A', Diffs[0].OldValue);
    CheckEquals('B', Diffs[0].NewValue);

    CheckEquals('MyCollection[0].EnumProp', Diffs[1].OldPropPath);
    CheckEquals('meValueOne', Diffs[1].OldValue);
    CheckEquals('meValueTwo', Diffs[1].NewValue);

    CheckEquals('MyCollection[0].FloatProp', Diffs[2].OldPropPath);
    CheckEquals(1.0, VarAsType(Diffs[2].OldValue, varDouble), 0.001);
    CheckEquals(2.0, VarAsType(Diffs[2].NewValue, varDouble), 0.001);

    CheckEquals('MyCollection[0].Name', Diffs[3].OldPropPath);
    CheckEquals('Item1', Diffs[3].OldValue);
    CheckEquals('Item2', Diffs[3].NewValue);
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestCompareCollectionsWithItemsInDifferentOrder;
var
  Obj1, Obj2: TTestClassWithCollectionUnique;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassWithCollectionUnique.Create;
  Obj2 := TTestClassWithCollectionUnique.Create;
  try
    with Obj1.MyCollection.Add do
    begin
      ID := 77;
      Name := 'Item1';
    end;
    with Obj1.MyCollection.Add do
    begin
      ID := 33;
      Name := 'Item2';
    end;

    with Obj2.MyCollection.Add do
    begin
      ID := 33;
      Name := 'Item2';
    end;
    with Obj2.MyCollection.Add do
    begin
      ID := 77;
      Name := 'Item1';
    end;

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(0, Length(Diffs), 'No differences should be found if order is not considered');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

// the second item with a repeated id used to match the first one again, leaving the real twin unmatched
procedure TestTBpObjectComparer.TestDuplicateIdsPairUpInOrder;
var
  Obj1, Obj2: TTestClassWithCollectionUnique;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassWithCollectionUnique.Create;
  Obj2 := TTestClassWithCollectionUnique.Create;
  try
    Obj1.MyCollection.Add.Name := 'A';
    Obj1.MyCollection.Add.Name := 'B';
    Obj2.MyCollection.Add.Name := 'A';
    Obj2.MyCollection.Add.Name := 'B';

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(0, Length(Diffs), 'two items sharing an id are still the same two items');

    Obj2.MyCollection[1].Name := 'C';
    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(1, Length(Diffs), 'the twins pair up in order');
    CheckEquals('MyCollection[1].Name', Diffs[0].OldPropPath, 'old path');
    CheckEquals('MyCollection[1].Name', Diffs[0].NewPropPath, 'new path');
    CheckEquals('B', VarToStr(Diffs[0].OldValue), 'old value');
    CheckEquals('C', VarToStr(Diffs[0].NewValue), 'new value');
    CheckEquals('0', Diffs[0].Idx, 'the shared id');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

type
  // TCollection takes only its ItemClass and descendants, so a mixed collection needs one with an id
  TIdTestItem = class(TSimpleTestItem, IUniqueId)
  protected
    function QueryInterface(const IID: TGUID; out Obj): HResult; stdcall;
    function _AddRef: Integer; stdcall;
    function _Release: Integer; stdcall;
  public
    function GetUniqueId: string;
  end;

function TIdTestItem.QueryInterface(const IID: TGUID; out Obj): HResult;
begin
  if GetInterface(IID, Obj) then Result := S_OK else Result := E_NOINTERFACE;
end;

function TIdTestItem._AddRef: Integer;
begin
  Result := -1;
end;

function TIdTestItem._Release: Integer;
begin
  Result := -1;
end;

function TIdTestItem.GetUniqueId: string;
begin
  Result := IntToStr(ID);
end;

// a plain item took an id item's slot by position, and that id item was then paired a second time
procedure TestTBpObjectComparer.TestMixedCollectionPairsEachNewItemOnce;
var
  Obj1, Obj2: TTestClassWithCollection;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassWithCollection.Create;
  Obj2 := TTestClassWithCollection.Create;
  try
    Obj1.MyCollection.Add.Name := 'plain';
    TIdTestItem.Create(Obj1.MyCollection).ID := 7;
    TIdTestItem.Create(Obj2.MyCollection).ID := 7;
    Obj2.MyCollection.Add.Name := 'plain';

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(2, Length(Diffs), 'the plain item moved; the id item is unchanged');
    CheckEquals('MyCollection[0]', Diffs[0].OldPropPath, 'old plain item');
    CheckEquals('Missing in new', VarToStr(Diffs[0].NewValue), 'not paired with the id item');
    CheckEquals('MyCollection[1]', Diffs[1].NewPropPath, 'new plain item');
    CheckEquals('Exists in new', VarToStr(Diffs[1].NewValue), 'reported once');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestCompareCollectionsWithSameIndexNoUniqueId;
var
  Obj1, Obj2: TTestClassWithCollection;
  Diffs: TPropDifferences;
  Item1, Item2: TSimpleTestItem;
begin
  Obj1 := TTestClassWithCollection.Create;
  Obj2 := TTestClassWithCollection.Create;
  try
    Item1 := Obj1.MyCollection.Add;
    Item1.ID := 1;
    Item1.Name := 'Item1';
    Item1.CharProp := 'A';
    Item1.FloatProp := 1.1;
    Item1.EnumProp := meValueOne;

    Item2 := Obj2.MyCollection.Add;
    Item2.ID := 1;
    Item2.Name := 'Item2';
    Item2.CharProp := 'B';
    Item2.FloatProp := 2.2;
    Item2.EnumProp := meValueTwo;

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(4, Length(Diffs), 'Four differences expected');

    CheckEquals('MyCollection[0].CharProp', Diffs[0].OldPropPath, 'Property path should match');
    CheckEquals('A', Diffs[0].OldValue, 'Old value should match');
    CheckEquals('B', Diffs[0].NewValue, 'New value should match');

    CheckEquals('MyCollection[0].EnumProp', Diffs[1].OldPropPath, 'Property path should match');
    CheckEquals('meValueOne', Diffs[1].OldValue, 'Old value should match');
    CheckEquals('meValueTwo', Diffs[1].NewValue, 'New value should match');

    CheckEquals('MyCollection[0].FloatProp', Diffs[2].OldPropPath, 'Property path should match');
    CheckEquals(1.1, Diffs[2].OldValue, 0.001, 'Old value should match');
    CheckEquals(2.2, Diffs[2].NewValue, 0.001, 'New value should match');

    CheckEquals('MyCollection[0].Name', Diffs[3].OldPropPath, 'Property path should match');
    CheckEquals('Item1', Diffs[3].OldValue, 'Old value should match');
    CheckEquals('Item2', Diffs[3].NewValue, 'New value should match');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestCompareCollectionsWithDifferentLengthsNoUniqueId;
var
  Obj1, Obj2: TTestClassWithCollection;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassWithCollection.Create;
  Obj2 := TTestClassWithCollection.Create;
  try
    Obj1.MyCollection.Add.Name := 'a';
    Obj1.MyCollection.Add.Name := 'b';
    Obj1.MyCollection.Add.Name := 'c';
    Obj2.MyCollection.Add.Name := 'a';

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(3, Length(Diffs), 'the count and the two surplus items');
    CheckEquals('MyCollection.Count', Diffs[0].OldPropPath, 'count path');
    CheckEquals(3, Integer(Diffs[0].OldValue), 'old count');
    CheckEquals(1, Integer(Diffs[0].NewValue), 'new count');

    CheckEquals('MyCollection[1]', Diffs[1].OldPropPath, 'old path');
    CheckEquals('MyCollection[1]', Diffs[1].NewPropPath, 'new path');
    CheckEquals('Exists in old', VarToStr(Diffs[1].OldValue), 'old value');
    CheckEquals('Missing in new', VarToStr(Diffs[1].NewValue), 'new value');
    CheckEquals('1', Diffs[1].Idx, 'the item index');

    CheckEquals('MyCollection[2]', Diffs[2].OldPropPath, 'old path');
    CheckEquals('Exists in old', VarToStr(Diffs[2].OldValue), 'old value');
    CheckEquals('2', Diffs[2].Idx, 'the item index');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestCompareEmptyAndPopulatedCollectionNoUniqueId;
var
  Obj1, Obj2: TTestClassWithCollection;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassWithCollection.Create;
  Obj2 := TTestClassWithCollection.Create;
  try
    Obj2.MyCollection.Add.Name := 'new';

    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(2, Length(Diffs), 'the count and the added item');
    CheckEquals('MyCollection.Count', Diffs[0].OldPropPath, 'count path');
    CheckEquals(0, Integer(Diffs[0].OldValue), 'old count');
    CheckEquals(1, Integer(Diffs[0].NewValue), 'new count');
    CheckEquals('MyCollection[0]', Diffs[1].OldPropPath, 'old path');
    CheckEquals('MyCollection[0]', Diffs[1].NewPropPath, 'new path');
    CheckEquals('Missing in old', VarToStr(Diffs[1].OldValue), 'old value');
    CheckEquals('Exists in new', VarToStr(Diffs[1].NewValue), 'new value');
    CheckEquals('0', Diffs[1].Idx, 'the item index');

    Diffs := TbpObjectComparer.CompareObjects(Obj2, Obj1);
    CheckEquals(2, Length(Diffs), 'the count and the removed item');
    CheckEquals(1, Integer(Diffs[0].OldValue), 'old count');
    CheckEquals(0, Integer(Diffs[0].NewValue), 'new count');
    CheckEquals('MyCollection[0]', Diffs[1].OldPropPath, 'old path');
    CheckEquals('Exists in old', VarToStr(Diffs[1].OldValue), 'old value');
    CheckEquals('Missing in new', VarToStr(Diffs[1].NewValue), 'new value');
    CheckEquals('0', Diffs[1].Idx, 'the item index');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestStripIndexFromProperty_NoBrackets;
var
  lvResult: string;
begin
  lvResult := TbpObjectComparer.StripIndexFromProperty('SomeProperty');
  CheckEquals('SomeProperty', lvResult);
end;

procedure TestTBpObjectComparer.TestStripIndexFromProperty_WithBrackets;
var
  lvResult: string;
begin
  lvResult := TbpObjectComparer.StripIndexFromProperty('SomeProperty[Index]');
  CheckEquals('SomeProperty', lvResult);
end;

procedure TestTBpObjectComparer.TestStripIndexFromProperty_EmptyString;
var
  lvResult: string;
begin
  lvResult := TbpObjectComparer.StripIndexFromProperty('');
  CheckEquals('', lvResult);
end;

procedure TestTBpObjectComparer.TestStripIndexFromProperty_NestedBrackets;
var
  lvResult: string;
begin
  lvResult := TbpObjectComparer.StripIndexFromProperty('SomeProperty[Outer[Inner]]');
  CheckEquals('SomeProperty', lvResult);
end;

procedure TestTBpObjectComparer.TestStripIndexFromProperty_OnlyBrackets;
var
  lvResult: string;
begin
  lvResult := TbpObjectComparer.StripIndexFromProperty('[Index]');
  CheckEquals('', lvResult);
end;

procedure TestTBpObjectComparer.TestStripIndexFromProperty_BracketsAtEdges;
var
  lvResult: string;
begin
  lvResult := TbpObjectComparer.StripIndexFromProperty('[Start]Property[End]');
  CheckEquals('Property', lvResult);
end;

function TestTBpObjectComparer.MarkedValue(const aProp: string; const aValue: Variant): string;
begin
  if VarToStr(aValue) = '0' then
    Result := ''
  else
    Result := aProp + '#' + VarToStr(aValue);
end;

procedure TestTBpObjectComparer.TestDiffEntriesFollowTheFieldList;
var
  Obj2: TTestClassA;
  Diffs: TPropDifferences;
  Entries: TbpDiffEntries;
begin
  Obj2 := TTestClassA.Create;
  try
    FObjA.IntegerProp := 1;
    FObjA.Int64Prop := 5;
    FObjA.StringProp := 'a';
    Obj2.IntegerProp := 2;
    Obj2.Int64Prop := 6;
    Diffs := TbpObjectComparer.CompareObjects(FObjA, Obj2);
    CheckEquals(3, Length(Diffs), 'three properties changed');

    Entries := TbpObjectComparer.DiffEntries(Diffs, ['StringProp', 'Name', 'IntegerProp', 'Count'], '(empty)');
    CheckEquals(2, Length(Entries), 'Int64Prop is not listed');
    CheckEquals('StringProp', Entries[0].Prop, 'the list order, not the RTTI order');
    CheckEquals('(empty)', Entries[0].NewText, 'the placeholder');
    CheckEquals('IntegerProp', Entries[1].Diff.OldPropPath, 'the difference itself');
    CheckEquals('Name: a -> (empty); Count: 1 -> 2',
      TbpObjectComparer.FormatDiffs(Entries, '%0:s: %1:s -> %2:s', '; '), 'one line');
    CheckEquals('Name:a Count:1', TbpObjectComparer.FormatDiffs(Entries, '%0:s:%1:s', ' '), 'the old column');
    CheckEquals('Name:(empty) Count:2', TbpObjectComparer.FormatDiffs(Entries, '%0:s:%2:s', ' '),
      'the new column');

    Entries := TbpObjectComparer.DiffEntries(Diffs, ['IntegerProp', 'int_prop', 'Missing', 'missing']);
    CheckEquals('int_prop = :IntegerProp', TbpObjectComparer.FormatDiffs(Entries, '%0:s = :%4:s', ', '),
      'the SET list of an update that writes only what changed');
    CheckEquals('', TbpObjectComparer.FormatDiffs(TbpObjectComparer.DiffEntries(Diffs, ['Missing', 'X']),
      '%0:s', ' '), 'nothing listed changed');
  finally
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestDiffEntriesValueCallback;
var
  Obj2: TTestClassA;
  Entries: TbpDiffEntries;
begin
  Obj2 := TTestClassA.Create;
  try
    Obj2.IntegerProp := 2;
    Entries := TbpObjectComparer.DiffEntries(TbpObjectComparer.CompareObjects(FObjA, Obj2),
      ['integerProp', 'Count'], '-', MarkedValue);
    CheckEquals(1, Length(Entries), 'one entry');
    CheckEquals('-', Entries[0].OldText, 'the callback''s empty result takes the placeholder');
    CheckEquals('integerProp#2', Entries[0].NewText, 'the callback sees the listed name');
  finally
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestDiffEntriesIgnoreTheItemIndex;
var
  Obj1, Obj2: TTestClassWithCollectionUnique;
  Entries: TbpDiffEntries;
begin
  Obj1 := TTestClassWithCollectionUnique.Create;
  Obj2 := TTestClassWithCollectionUnique.Create;
  try
    with Obj1.MyCollection.Add do
    begin
      ID := 77;
      Name := 'Item1';
    end;
    with Obj1.MyCollection.Add do
      ID := 33;
    with Obj2.MyCollection.Add do
      ID := 33;
    with Obj2.MyCollection.Add do
    begin
      ID := 77;
      Name := 'Renamed';
    end;

    Entries := TbpObjectComparer.DiffEntries(TbpObjectComparer.CompareObjects(Obj1, Obj2),
      ['mycollection.NAME', 'Item', 'MyCollection.ID', 'Id']);
    CheckEquals(1, Length(Entries), 'found without the index and whatever the case, the id is unchanged');
    CheckEquals('MyCollection[1].Name', Entries[0].Diff.NewPropPath, 'the moved item');
    CheckEquals('Item 77: Item1 -> Renamed', TbpObjectComparer.FormatDiffs(Entries,
      '%0:s %3:s: %1:s -> %2:s', '; '), 'the item id in the text');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestDiffEntriesAppendTheUnlisted;
var
  Obj2: TTestClassA;
  Coll1, Coll2: TTestClassWithCollectionUnique;
  Diffs: TPropDifferences;
  Entries: TbpDiffEntries;
begin
  Obj2 := TTestClassA.Create;
  try
    FObjA.IntegerProp := 1;
    FObjA.Int64Prop := 5;
    FObjA.StringProp := 'a';
    Obj2.IntegerProp := 2;
    Obj2.Int64Prop := 6;
    Diffs := TbpObjectComparer.CompareObjects(FObjA, Obj2);

    Entries := TbpObjectComparer.DiffEntries(Diffs, ['StringProp', 'Name'], '(empty)', nil, True);
    CheckEquals(3, Length(Entries), 'the listed one and both unlisted');
    CheckEquals('Name', Entries[0].Caption, 'the listed one first');
    CheckEquals('Name: a -> (empty); Int64Prop: 5 -> 6; IntegerProp: 1 -> 2',
      TbpObjectComparer.FormatDiffs(Entries, '%0:s: %1:s -> %2:s', '; '),
      'the unlisted follow in the order of the differences, captioned with their path');
    CheckEquals('IntegerProp', Entries[2].Prop, 'the path is the property too');

    Entries := TbpObjectComparer.DiffEntries(Diffs, ['StringProp', 'Name'], '(empty)', nil, False);
    CheckEquals(1, Length(Entries), 'without the flag only the listed one');
  finally
    Obj2.Free;
  end;

  Coll1 := TTestClassWithCollectionUnique.Create;
  Coll2 := TTestClassWithCollectionUnique.Create;
  try
    with Coll1.MyCollection.Add do
    begin
      ID := 77;
      Name := 'Item1';
    end;
    with Coll2.MyCollection.Add do
    begin
      ID := 77;
      Name := 'Renamed';
    end;
    Entries := TbpObjectComparer.DiffEntries(TbpObjectComparer.CompareObjects(Coll1, Coll2),
      ['MyCollection.ID', 'Id'], '', nil, True);
    CheckEquals(1, Length(Entries), 'the renamed item');
    CheckEquals('MyCollection.Name', Entries[0].Caption, 'an item''s caption drops the index');
  finally
    Coll1.Free;
    Coll2.Free;
  end;
end;

// the item used to hold a counted reference to its owner, a cycle no outside release could break
procedure TestTInterfacedCollectionItem.TestItemDoesNotPinARefCountedOwner;
var
  Owner: TRefCountedOwner;
  OwnerIntf: IInterface;
  Destroyed: Boolean;
begin
  Destroyed := False;
  Owner := TRefCountedOwner.Create(@Destroyed);
  OwnerIntf := Owner;
  CheckEquals(1, Owner.RefCount, 'the test holds the only reference');

  Owner.Items.Add;
  CheckEquals(1, Owner.RefCount, 'adding an item adds no reference');

  OwnerIntf := nil;
  CheckTrue(Destroyed, 'the last outside reference frees the owner, items and all');
end;

procedure TestTInterfacedCollectionItem.TestItemReferenceKeepsTheOwnerAlive;
var
  Owner: TRefCountedOwner;
  OwnerIntf, ItemIntf: IInterface;
  Destroyed: Boolean;
begin
  Destroyed := False;
  Owner := TRefCountedOwner.Create(@Destroyed);
  OwnerIntf := Owner;

  CheckTrue(Supports(Owner.Items.Add, IInterface, ItemIntf), 'the item is interfaced');
  CheckEquals(2, Owner.RefCount, 'the item reference counts on the owner');

  OwnerIntf := nil;
  CheckFalse(Destroyed, 'the item reference alone keeps the owner alive');
  ItemIntf := nil;
  CheckTrue(Destroyed, 'and releasing it frees the owner');
end;

procedure TestTInterfacedCollectionItem.TestUncountedOwnerAndNoOwnerReturnMinusOne;
var
  Component: TComponent;
  Owned: TOwnedCollection;
  Orphan: TSimpleTestCollectionUnique;
  Item: TCollectionItem;
  ItemIntf: IInterface;
begin
  Component := TComponent.Create(nil);
  Orphan := TSimpleTestCollectionUnique.Create;
  try
    Owned := TOwnedCollection.Create(Component, TSimpleTestItemUnique);
    try
      Item := Owned.Add;
      CheckTrue(Supports(Item, IInterface, ItemIntf), 'the item is interfaced');
      CheckEquals(-1, ItemIntf._AddRef, 'a TComponent owner does not count');
      CheckEquals(-1, ItemIntf._Release, 'a TComponent owner does not count');
      ItemIntf := nil;
      CheckEquals(1, Owned.Count, 'the item outlives its last interface reference');
    finally
      Owned.Free;
    end;

    Item := Orphan.Add;
    CheckTrue(Supports(Item, IInterface, ItemIntf), 'the item is interfaced');
    CheckEquals(-1, ItemIntf._AddRef, 'no owner, no count');
    ItemIntf := nil;
    CheckEquals(1, Orphan.Count, 'the item outlives its last interface reference');
  finally
    Orphan.Free;
    Component.Free;
  end;
end;

procedure TestTBpObjectComparer.TestLastBitFloatDifferenceIsExactByDefault;
var
  Obj1, Obj2: TTestAuditRecord;
begin
  Obj1 := TTestAuditRecord.Create;
  Obj2 := TTestAuditRecord.Create;
  try
    Obj1.Amount := 12.34;
    Obj2.Amount := NextDouble(12.34);
    CheckEquals(1, Length(TbpObjectComparer.CompareObjects(Obj1, Obj2)), 'the old overload still compares exactly');
    CheckEquals(1, Length(TbpObjectComparer.CompareObjects(Obj1, Obj2, 0, [])), 'a zero tolerance compares exactly');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestFloatWithinToleranceIsNoDifference;
var
  Obj1, Obj2: TTestAuditRecord;
begin
  Obj1 := TTestAuditRecord.Create;
  Obj2 := TTestAuditRecord.Create;
  try
    Obj1.Amount := 12.34;
    Obj2.Amount := NextDouble(12.34);
    CheckEquals(0, Length(TbpObjectComparer.CompareObjects(Obj1, Obj2, 0.0005, [])), 'last bit');
    Obj2.Amount := 12.3404;
    CheckEquals(0, Length(TbpObjectComparer.CompareObjects(Obj1, Obj2, 0.0005, [])), 'inside the tolerance');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestFloatBeyondToleranceIsADifference;
var
  Obj1, Obj2: TTestAuditRecord;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestAuditRecord.Create;
  Obj2 := TTestAuditRecord.Create;
  try
    Obj1.Amount := 12.34;
    Obj2.Amount := 12.35;
    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2, 0.0005, []);
    CheckEquals(1, Length(Diffs), 'a cent is a change');
    CheckEquals('Amount', Diffs[0].OldPropPath, 'property path');
    CheckEquals(12.34, Diffs[0].OldValue, 0.0001, 'old value as read');
    CheckEquals(12.35, Diffs[0].NewValue, 0.0001, 'new value as read');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

// a tolerance on a TDateTime would be days, so a date keeps the exact compare
procedure TestTBpObjectComparer.TestDateTimeIgnoresTolerance;
var
  Obj1, Obj2: TTestAuditRecord;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestAuditRecord.Create;
  Obj2 := TTestAuditRecord.Create;
  try
    Obj1.ModifiedOn := EncodeDate(2026, 9, 26) + EncodeTime(10, 0, 0, 0);
    Obj2.ModifiedOn := Obj1.ModifiedOn + EncodeTime(0, 0, 1, 0);
    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2, 0.5, []);
    CheckEquals(1, Length(Diffs), 'a second apart is a change under any tolerance');
    CheckEquals('ModifiedOn', Diffs[0].OldPropPath, 'property path');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestNegativeToleranceRaises;
begin
  CheckException(CompareNegativeTolerance, EbpObjectComparer);
end;

procedure TestTBpObjectComparer.TestExcludedNameIsSkippedAtAnyDepth;
var
  Obj1, Obj2: TTestAuditRecord;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestAuditRecord.Create;
  Obj2 := TTestAuditRecord.Create;
  try
    Obj2.ModifiedOn := Now;
    Obj2.Amount := 1;
    Obj2.Inner.StringProp := 'changed';
    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2, 0, ['modifiedon', 'StringProp']);
    CheckEquals(1, Length(Diffs), 'only the amount is left, names match case-insensitively');
    CheckEquals('Amount', Diffs[0].OldPropPath, 'property path');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestExcludedPathIsSkippedOnlyThere;
var
  Obj1, Obj2: TTestAuditRecord;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestAuditRecord.Create;
  Obj2 := TTestAuditRecord.Create;
  try
    Obj2.Inner.IntegerProp := 1;
    Obj2.Inner.StringProp := 'changed';
    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2, 0, ['Inner.IntegerProp', 'StringProp.Inner']);
    CheckEquals(1, Length(Diffs), 'the path skips one property, a path that does not exist skips nothing');
    CheckEquals('Inner.StringProp', Diffs[0].OldPropPath, 'property path');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestExcludedPathIgnoresItemIndex;
var
  Obj1, Obj2: TTestClassWithCollection;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestClassWithCollection.Create;
  Obj2 := TTestClassWithCollection.Create;
  try
    with Obj1.MyCollection.Add do
    begin
      Name := 'old';
      ID := 1;
    end;
    with Obj2.MyCollection.Add do
    begin
      Name := 'new';
      ID := 2;
    end;
    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2, 0, ['MyCollection.Name']);
    CheckEquals(1, Length(Diffs), 'the name of every item is skipped');
    CheckEquals('MyCollection[0].ID', Diffs[0].OldPropPath, 'property path');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestExcludedObjectSkipsItsSubtree;
var
  Obj1, Obj2: TTestClassWithCollection;
begin
  Obj1 := TTestClassWithCollection.Create;
  Obj2 := TTestClassWithCollection.Create;
  try
    Obj1.MyCollection.Add.Name := 'old';
    Obj2.MyCollection.Add.Name := 'new';
    Obj2.MyCollection.Add;
    CheckEquals(0, Length(TbpObjectComparer.CompareObjects(Obj1, Obj2, 0, ['MyCollection'])),
      'neither the items nor the count are compared');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

procedure TestTBpObjectComparer.TestCompareObjectsAsStringWithOptions;
var
  Obj1, Obj2: TTestAuditRecord;
  Text: string;
begin
  Obj1 := TTestAuditRecord.Create;
  Obj2 := TTestAuditRecord.Create;
  try
    Obj1.Amount := 12.34;
    Obj2.Amount := NextDouble(12.34);
    Obj2.ModifiedOn := Now;
    Obj2.Inner.IntegerProp := 7;
    Text := TbpObjectComparer.CompareObjectsAsString(Obj1, Obj2, 0.0005, ['ModifiedOn']);
    CheckTrue(Pos('Inner.IntegerProp', Text) > 0, 'the real change is listed');
    CheckFalse(Pos('Amount', Text) > 0, 'the last-bit amount is not');
    CheckFalse(Pos('ModifiedOn', Text) > 0, 'the excluded stamp is not');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

// TStrings publishes nothing, so its text is the value
procedure TestTBpObjectComparer.TestStringsPropertyComparesByText;
var
  Obj1, Obj2: TTestWithLines;
  Diffs: TPropDifferences;
begin
  Obj1 := TTestWithLines.Create;
  Obj2 := TTestWithLines.Create;
  try
    Obj1.Lines.Text := 'select 1';
    Obj2.Lines.Text := 'select 1';
    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(0, Length(Diffs), 'the same text');

    Obj2.Lines.Add('from t');
    Diffs := TbpObjectComparer.CompareObjects(Obj1, Obj2);
    CheckEquals(1, Length(Diffs), 'a changed text is one difference');
    CheckEquals('Lines', Diffs[0].OldPropPath, 'property path');
    CheckEquals(Obj1.Lines.Text, VarToStr(Diffs[0].OldValue), 'old text');
    CheckEquals(Obj2.Lines.Text, VarToStr(Diffs[0].NewValue), 'new text');
  finally
    Obj1.Free;
    Obj2.Free;
  end;
end;

// a component is a reference only where a property points at it; as the root it is the subject
procedure TestTBpObjectComparer.TestComponentRootsAreWalked;
var
  Root1, Root2: TTestRootComponent;
  Diffs: TPropDifferences;
begin
  Root1 := TTestRootComponent.Create(nil);
  Root2 := TTestRootComponent.Create(nil);
  try
    Root1.Caption := 'Before';
    Root2.Caption := 'Before';
    Diffs := TbpObjectComparer.CompareObjects(Root1, Root2);
    CheckEquals(0, Length(Diffs), 'two components with equal properties');

    Root2.Caption := 'After';
    Diffs := TbpObjectComparer.CompareObjects(Root1, Root2);
    CheckEquals(1, Length(Diffs), 'the changed property is the one difference');
    CheckEquals('Caption', Diffs[0].OldPropPath, 'property path');
    CheckEquals('After', VarToStr(Diffs[0].NewValue), 'new value');
  finally
    Root1.Free;
    Root2.Free;
  end;
end;

initialization
  TestFramework.RegisterTest(TestTBpObjectComparer.Suite);
  TestFramework.RegisterTest(TestTInterfacedCollectionItem.Suite);

end.

