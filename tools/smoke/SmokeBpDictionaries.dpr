program SmokeBpDictionaries;

// smoke test for dist\BpDictionaries.pas: one exercise per embedded piece,
// compiled against the bundle only (see tools\VerifyBundles.cmd)

{$APPTYPE CONSOLE}

uses
  SysUtils, BpDictionaries;

var
  lvStr: TbpStrDictionary;
  lvInt: TbpIntDictionary;
  lvStore: TbpObjectStore;
  lvIntStore: TbpIntObjectStore;
begin
  ExitCode := 1;
  lvStr := TbpStrDictionary.Create;
  lvInt := TbpIntDictionary.Create;
  lvStore := TbpObjectStore.Create(True);
  lvIntStore := TbpIntObjectStore.Create;
  try
    lvStore.Add('Owned', TObject.Create);
    lvIntStore.Add(1000000042, TObject.Create);
    lvStr.SetInt('answer', 42);
    lvStr.SetStr('name', 'boost');
    lvInt.SetStr(1000000042, 'answer');
    if lvStr.GetInt('answer') <> 42 then
      Writeln('FAIL: str dictionary int roundtrip')
    else if not lvStr.Remove('name') or lvStr.ContainsKey('name') then
      Writeln('FAIL: str dictionary remove')
    else if lvInt.GetStr(1000000042) <> 'answer' then
      Writeln('FAIL: int dictionary str roundtrip')
    else if BpHashInt64(12345) = BpHashInt64(12346) then
      Writeln('FAIL: BpHashInt64 collides on neighbors')
    else if not lvStore.Remove('OWNED') or (lvStore.Count <> 0) then
      Writeln('FAIL: object store remove')
    else if not lvIntStore.Remove(1000000042) or (lvIntStore.Count <> 0) then
      Writeln('FAIL: int object store remove')
    else
    begin
      Writeln('OK: BpDictionaries');
      ExitCode := 0;
    end;
  finally
    lvIntStore.Free;
    lvStore.Free;
    lvInt.Free;
    lvStr.Free;
  end;
end.
