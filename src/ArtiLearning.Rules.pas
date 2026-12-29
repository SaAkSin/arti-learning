{ A learned rule: a table that says for every situation which choice is the best one, or a neural network that says how
  good every choice is. It needs nothing but the units of Free Pascal, and a program that only uses a rule needs only this
  unit and ArtiLearning.Networks. }
unit ArtiLearning.Rules;

{$ifdef FPC}{$mode delphi}{$H+}{$endif}

interface

uses
  SysUtils, Classes, ArtiLearning.Networks;

type
  { Something that the user of the component has to write in another way }
  ELearning = class(Exception);

  TNumbers = ArtiLearning.Networks.TNumbers;

  { With a table, what is seen before every decision is divided into levels. A situation is one level of every input.
    A network sees the numbers themselves. }
  TLearnedRule = class
  private
    FInputNames, FChoiceNames: TStringList;
    FCuts, FValues: array of TNumbers;
    FTable: array of Integer;
    FNetwork: TNetwork;
    function GetCuts(Index: Integer): TNumbers;
    function GetValues(Index: Integer): TNumbers;
    function GetTable(State: Integer): Integer;
    procedure SetTable(State, Value: Integer);
    procedure SetNetwork(Value: TNetwork);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Clear;
    { Cuts grow. Two of them make three levels: below the first, from the first on, from the second on. }
    procedure AddInput(const Name: string; const Cuts: TNumbers);
    { What can be decided, and the values to choose from }
    procedure AddChoice(const Name: string; const Values: TNumbers);
    { Makes an empty table when all inputs and choices are there. Raises ELearning when it is larger than this }
    procedure MakeTable(MostStates: Integer);
    { Whether nothing has been learned yet }
    function IsEmpty: Boolean;
    { How many situations there are, and how many actions: every value of a choice with every one of the others }
    function StateCount: Integer;
    function ActionCount: Integer;
    { The situation of these numbers, one for every input }
    function StateOf(const Seen: TNumbers): Integer;
    { A value for every choice }
    function ActionValues(Action: Integer): TNumbers;
    { What the rule says, as an action or as its values }
    function ActionOf(const Seen: TNumbers): Integer;
    function Choose(const Seen: TNumbers): TNumbers;
    { JSON }
    function AsText: string;
    procedure LoadText(const Text: string);
    procedure SaveToFile(const FileName: string);
    procedure LoadFromFile(const FileName: string);
    property InputNames: TStringList read FInputNames;
    property ChoiceNames: TStringList read FChoiceNames;
    property Cuts[Index: Integer]: TNumbers read GetCuts;
    property Values[Index: Integer]: TNumbers read GetValues;
    { The action for a situation }
    property Table[State: Integer]: Integer read GetTable write SetTable;
    { Instead of a table, or nil. It has an output for every action, and the largest one wins. The rule frees it. }
    property Network: TNetwork read FNetwork write SetNetwork;
  end;

{ Numbers as people write them: "1, 3, 6" or "1..5" or both. Raises ELearning }
function NumbersOf(const Text: string): TNumbers;
function TextOfNumbers(const Numbers: TNumbers): string;
{ The shortest text that reads as the same number, with a point in every country }
function NumberText(const Value: Double): string;

implementation

uses
  Math, fpjson, jsonparser;

const
  { Of one item, so that a wrong key does not fill the memory }
  MostNumbers = 1000;

var
  Plain: TFormatSettings;

function NumberText(const Value: Double): string;
var
  Digits: Integer;
  Read: Double;
begin
  if (Frac(Value) = 0) and (Abs(Value) < 1E15) then Exit(IntToStr(Round(Value)));
  for Digits := 6 to 17 do
  begin
    Result := FloatToStrF(Value, ffGeneral, Digits, 0, Plain);
    { As a Double, because some processors read more digits than it has }
    Read := StrToFloat(Result, Plain);
    if Read = Value then Exit;
  end;
end;

function NumbersOf(const Text: string): TNumbers;
var
  Parts: TStringArray;
  Part: string;
  Place, Count: Integer;
  First, Last: Double;

  function NumberIn(const Piece: string): Double;
  begin
    if not TryStrToFloat(Trim(Piece), Result, Plain) or IsNan(Result) or IsInfinite(Result) then
      raise ELearning.CreateFmt('"%s" is not a number.', [Trim(Piece)]);
  end;

  procedure Add(const Value: Double);
  begin
    if Count = MostNumbers then raise ELearning.CreateFmt('More than %d numbers are too many.', [MostNumbers]);
    if Count = Length(Result) then SetLength(Result, 2 * Count + 8);
    Result[Count] := Value;
    Inc(Count);
  end;

begin
  Result := nil;
  Count := 0;
  if Trim(Text) = '' then Exit;
  Parts := Text.Split([',']);
  for Part in Parts do
  begin
    Place := Pos('..', Part);
    if Place = 0 then
    begin
      Add(NumberIn(Part));
      Continue;
    end;
    First := NumberIn(Copy(Part, 1, Place - 1));
    Last := NumberIn(Copy(Part, Place + 2, MaxInt));
    if Last < First then raise ELearning.CreateFmt('"%s" does not grow.', [Trim(Part)]);
    { Stops at MostNumbers }
    while First <= Last do
    begin
      Add(First);
      First := First + 1;
    end;
  end;
  SetLength(Result, Count);
end;

function TextOfNumbers(const Numbers: TNumbers): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(Numbers) do
  begin
    if I > 0 then Result := Result + ', ';
    Result := Result + NumberText(Numbers[I]);
  end;
end;

{ TLearnedRule }

constructor TLearnedRule.Create;
begin
  inherited Create;
  FInputNames := TStringList.Create;
  FChoiceNames := TStringList.Create;
end;

destructor TLearnedRule.Destroy;
begin
  FNetwork.Free;
  FInputNames.Free;
  FChoiceNames.Free;
  inherited Destroy;
end;

procedure TLearnedRule.Clear;
begin
  FInputNames.Clear;
  FChoiceNames.Clear;
  FCuts := nil;
  FValues := nil;
  FTable := nil;
  FreeAndNil(FNetwork);
end;

function TLearnedRule.IsEmpty: Boolean;
begin
  Result := (FTable = nil) and (FNetwork = nil);
end;

function TLearnedRule.GetCuts(Index: Integer): TNumbers;
begin
  Result := FCuts[Index];
end;

function TLearnedRule.GetValues(Index: Integer): TNumbers;
begin
  Result := FValues[Index];
end;

function TLearnedRule.GetTable(State: Integer): Integer;
begin
  Result := FTable[State];
end;

procedure TLearnedRule.SetTable(State, Value: Integer);
begin
  if (Value < 0) or (Value >= ActionCount) then raise ELearning.CreateFmt('There is no action %d.', [Value]);
  FTable[State] := Value;
end;

procedure TLearnedRule.SetNetwork(Value: TNetwork);
begin
  if Value = FNetwork then Exit;
  if (Value <> nil) and ((Value.Sizes[0] <> Length(FCuts)) or (Value.Sizes[High(Value.Sizes)] <> ActionCount)) then
    raise ELearning.Create('The network does not fit the inputs and choices.');
  FNetwork.Free;
  FNetwork := Value;
  FTable := nil;
end;

procedure TLearnedRule.AddInput(const Name: string; const Cuts: TNumbers);
var
  I: Integer;
begin
  for I := 1 to High(Cuts) do
    if Cuts[I] <= Cuts[I - 1] then raise ELearning.CreateFmt('%s: the limits have to grow.', [Name]);
  FInputNames.Add(Name);
  SetLength(FCuts, Length(FCuts) + 1);
  FCuts[High(FCuts)] := Copy(Cuts);
end;

procedure TLearnedRule.AddChoice(const Name: string; const Values: TNumbers);
begin
  if Values = nil then raise ELearning.CreateFmt('%s: there is nothing to choose from.', [Name]);
  FChoiceNames.Add(Name);
  SetLength(FValues, Length(FValues) + 1);
  FValues[High(FValues)] := Copy(Values);
end;

procedure TLearnedRule.MakeTable(MostStates: Integer);
var
  I: Integer;
  Count: Double;
begin
  if FValues = nil then raise ELearning.Create('There is nothing to decide.');
  Count := 1;
  for I := 0 to High(FCuts) do Count := Count * (Length(FCuts[I]) + 1);
  if Count > MostStates then
    raise ELearning.CreateFmt('%.0f situations are too many. The limit is %d.', [Count, MostStates]);
  FTable := nil;
  SetLength(FTable, Round(Count));
end;

function TLearnedRule.StateCount: Integer;
begin
  Result := Length(FTable);
end;

function TLearnedRule.ActionCount: Integer;
var
  I: Integer;
  Count: Double;
begin
  Count := Ord(FValues <> nil);
  for I := 0 to High(FValues) do Count := Count * Length(FValues[I]);
  if Count > 1000000 then raise ELearning.Create('There are too many choices.');
  Result := Round(Count);
end;

function TLearnedRule.StateOf(const Seen: TNumbers): Integer;
var
  I, Low, High_, Middle: Integer;
begin
  if Length(Seen) <> Length(FCuts) then
    raise ELearning.CreateFmt('The rule needs %d numbers and got %d.', [Length(FCuts), Length(Seen)]);
  Result := 0;
  for I := 0 to High(FCuts) do
  begin
    { How many limits the number has reached }
    Low := 0;
    High_ := Length(FCuts[I]);
    while Low < High_ do
    begin
      Middle := (Low + High_) div 2;
      if Seen[I] >= FCuts[I][Middle] then Low := Middle + 1 else High_ := Middle;
    end;
    Result := Result * (Length(FCuts[I]) + 1) + Low;
  end;
end;

function TLearnedRule.ActionValues(Action: Integer): TNumbers;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(FValues));
  for I := High(FValues) downto 0 do
  begin
    Result[I] := FValues[I][Action mod Length(FValues[I])];
    Action := Action div Length(FValues[I]);
  end;
end;

function TLearnedRule.ActionOf(const Seen: TNumbers): Integer;
var
  I: Integer;
  Worth: TNumbers;
begin
  if IsEmpty then raise ELearning.Create('Nothing has been learned yet.');
  if FNetwork = nil then Exit(FTable[StateOf(Seen)]);
  if Length(Seen) <> Length(FCuts) then
    raise ELearning.CreateFmt('The rule needs %d numbers and got %d.', [Length(FCuts), Length(Seen)]);
  Worth := FNetwork.Ask(Seen);
  Result := 0;
  for I := 1 to High(Worth) do
    if Worth[I] > Worth[Result] then Result := I;
end;

function TLearnedRule.Choose(const Seen: TNumbers): TNumbers;
begin
  Result := ActionValues(ActionOf(Seen));
end;

function TLearnedRule.AsText: string;
var
  Root, Item: TJSONObject;
  List, Numbers: TJSONArray;
  I: Integer;

  function ArrayOf(const Source: TNumbers): TJSONArray;
  var
    Value: Double;
  begin
    Result := TJSONArray.Create;
    for Value in Source do Result.Add(Value);
  end;

begin
  Root := TJSONObject.Create;
  try
    List := TJSONArray.Create;
    Root.Add('inputs', List);
    for I := 0 to High(FCuts) do
    begin
      Item := TJSONObject.Create;
      List.Add(Item);
      Item.Add('name', FInputNames[I]);
      Item.Add('cuts', ArrayOf(FCuts[I]));
    end;
    List := TJSONArray.Create;
    Root.Add('choices', List);
    for I := 0 to High(FValues) do
    begin
      Item := TJSONObject.Create;
      List.Add(Item);
      Item.Add('name', FChoiceNames[I]);
      Item.Add('values', ArrayOf(FValues[I]));
    end;
    Numbers := TJSONArray.Create;
    if FNetwork <> nil then
    begin
      for I := 0 to High(FNetwork.Sizes) do Numbers.Add(FNetwork.Sizes[I]);
      Item := TJSONObject.Create;
      Root.Add('network', Item);
      Item.Add('sizes', Numbers);
      Item.Add('shifts', ArrayOf(FNetwork.Shifts));
      Item.Add('scales', ArrayOf(FNetwork.Scales));
      Item.Add('weights', ArrayOf(FNetwork.Weights));
    end
    else
    begin
      Root.Add('table', Numbers);
      for I := 0 to High(FTable) do Numbers.Add(FTable[I]);
    end;
    Result := Root.AsJSON;
  finally
    Root.Free;
  end;
end;

procedure TLearnedRule.LoadText(const Text: string);
var
  Data: TJSONData;
  Root: TJSONObject;
  List: TJSONArray;
  I: Integer;

  function NumbersIn(Source: TJSONArray): TNumbers;
  var
    I: Integer;
  begin
    Result := nil;
    SetLength(Result, Source.Count);
    for I := 0 to Source.Count - 1 do Result[I] := Source.Floats[I];
  end;

  procedure LoadNetwork(Source: TJSONObject);
  var
    Sizes: array of Integer;
    Made: TNetwork;
    Count: Double;
    I: Integer;
  begin
    Sizes := nil;
    SetLength(Sizes, Source.Arrays['sizes'].Count);
    for I := 0 to High(Sizes) do Sizes[I] := Source.Arrays['sizes'].Integers[I];
    Count := 0;
    for I := 0 to High(Sizes) do
    begin
      if Sizes[I] < 1 then raise ELearning.Create('The network of the rule has an empty layer.');
      if I > 0 then Count := Count + (Sizes[I - 1] + 1.0) * Sizes[I];
    end;
    if (Length(Sizes) < 2) or (Count <> Source.Arrays['weights'].Count) or (Source.Arrays['shifts'].Count <> Sizes[0])
      or (Source.Arrays['scales'].Count <> Sizes[0]) then
      raise ELearning.Create('The network of the rule is not complete.');
    Made := TNetwork.Create(Sizes);
    try
      Made.Weights := NumbersIn(Source.Arrays['weights']);
      Made.Shifts := NumbersIn(Source.Arrays['shifts']);
      Made.Scales := NumbersIn(Source.Arrays['scales']);
      Network := Made;
    except
      Made.Free;
      raise;
    end;
  end;

begin
  Clear;
  Data := nil;
  try
    try
      Data := GetJSON(Text);
      if not (Data is TJSONObject) then raise ELearning.Create('This is no learned rule.');
      Root := TJSONObject(Data);
      List := Root.Arrays['inputs'];
      for I := 0 to List.Count - 1 do AddInput(List.Objects[I].Strings['name'], NumbersIn(List.Objects[I].Arrays['cuts']));
      List := Root.Arrays['choices'];
      for I := 0 to List.Count - 1 do AddChoice(List.Objects[I].Strings['name'], NumbersIn(List.Objects[I].Arrays['values']));
      if Root.Find('network') <> nil then
      begin
        LoadNetwork(Root.Objects['network']);
        Exit;
      end;
      List := Root.Arrays['table'];
      MakeTable(List.Count);
      if StateCount <> List.Count then raise ELearning.Create('The table of the rule is not complete.');
      for I := 0 to List.Count - 1 do Table[I] := List.Integers[I];
    except
      on E: Exception do
      begin
        { Not half of a rule }
        Clear;
        if E is ELearning then raise;
        raise ELearning.CreateFmt('This is no learned rule: %s', [E.Message]);
      end;
    end;
  finally
    Data.Free;
  end;
end;

procedure TLearnedRule.SaveToFile(const FileName: string);
var
  Lines: TStringList;
begin
  Lines := TStringList.Create;
  try
    Lines.Text := AsText;
    Lines.SaveToFile(FileName);
  finally
    Lines.Free;
  end;
end;

procedure TLearnedRule.LoadFromFile(const FileName: string);
var
  Lines: TStringList;
begin
  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(FileName);
    LoadText(Lines.Text);
  finally
    Lines.Free;
  end;
end;

initialization
  Plain := DefaultFormatSettings;
  Plain.DecimalSeparator := '.';
  Plain.ThousandSeparator := #0;
end.
