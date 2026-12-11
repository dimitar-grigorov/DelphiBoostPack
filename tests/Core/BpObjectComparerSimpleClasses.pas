unit BpObjectComparerSimpleClasses;

interface

uses
  Classes;

type
  TMyEnum = (meFirst, meSecond, meThird);

  TTestClassA = class(TPersistent)
  private
    FIntegerProp: Integer;
    FInt64Prop: Int64;
    FStringProp: string;
  published
    property IntegerProp: Integer read FIntegerProp write FIntegerProp;
    property Int64Prop: Int64 read FInt64Prop write FInt64Prop;
    property StringProp: string read FStringProp write FStringProp;
  end;

  TTestClassB = class(TPersistent)
  private
    FCharProp: Char;
    FFloatProp: Double;
    FWideCharProp: WideChar;
  published
    property CharProp: Char read FCharProp write FCharProp;
    property FloatProp: Double read FFloatProp write FFloatProp;
    property WideCharProp: WideChar read FWideCharProp write FWideCharProp;
  end;

  TTestClassC = class(TPersistent)
  private
    FEnumProp: TMyEnum;
    FVariantProp: Variant;
  published
    property EnumProp: TMyEnum read FEnumProp write FEnumProp;
    property VariantProp: Variant read FVariantProp write FVariantProp;
  end;

  // an owned sub-object, a link to another node that can close a cycle, and a component reference
  TTestNode = class(TPersistent)
  private
    FValue: Integer;
    FInner: TTestClassA;
    FNext: TTestNode;
    FRef: TComponent;
  public
    constructor Create;
    destructor Destroy; override;
  published
    property Value: Integer read FValue write FValue;
    property Inner: TTestClassA read FInner write FInner;
    property Next: TTestNode read FNext write FNext;
    property Ref: TComponent read FRef write FRef;
  end;

  // the shape of a saved record: an amount, an audit stamp and a nested part
  TTestAuditRecord = class(TPersistent)
  private
    FAmount: Double;
    FModifiedOn: TDateTime;
    FInner: TTestClassA;
  public
    constructor Create;
    destructor Destroy; override;
  published
    property Amount: Double read FAmount write FAmount;
    property ModifiedOn: TDateTime read FModifiedOn write FModifiedOn;
    property Inner: TTestClassA read FInner write FInner;
  end;

  // a text property, as a memo's Lines or a query's SQL
  TTestWithLines = class(TPersistent)
  private
    FLines: TStrings;
  public
    constructor Create;
    destructor Destroy; override;
  published
    property Lines: TStrings read FLines write FLines;
  end;

  // a component as the root of a comparison, as a form or a data module
  TTestRootComponent = class(TComponent)
  private
    FCaption: string;
  published
    property Caption: string read FCaption write FCaption;
  end;

implementation

constructor TTestNode.Create;
begin
  inherited Create;
  FInner := TTestClassA.Create;
end;

destructor TTestNode.Destroy;
begin
  FInner.Free;
  inherited Destroy;
end;

constructor TTestAuditRecord.Create;
begin
  inherited Create;
  FInner := TTestClassA.Create;
end;

destructor TTestAuditRecord.Destroy;
begin
  FInner.Free;
  inherited Destroy;
end;

constructor TTestWithLines.Create;
begin
  inherited Create;
  FLines := TStringList.Create;
end;

destructor TTestWithLines.Destroy;
begin
  FLines.Free;
  inherited Destroy;
end;

end.

