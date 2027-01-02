{ A small neural network: every neuron of a layer looks at all of the layer before. It needs nothing but the units of Free Pascal.
  With the one of Arti Studio (ARTI_FPC) ArtiMatrix, which comes with it, makes learning faster. }
unit ArtiLearning.Networks;

{$ifdef FPC}{$mode delphi}{$H+}{$endif}

interface

uses
  SysUtils;

type
  TNumbers = array of Double;
  TSizes = array of Integer;

  { The neurons between the first and the last layer let nothing below zero through. Numbers that come in are first made
    comparable: less the usual one, times the scale. }
  TNetwork = class
  private
    FSizes, FFirsts: TSizes;
    FWeights, FShifts, FScales: TNumbers;
    { Of the last question, for every layer }
    FValues: array of TNumbers;
    FErrors: array of TNumbers;
    { The same of many examples at a time, one after the other }
    FManyValues, FManyErrors: array of TNumbers;
    { Of the examples since the last Improve, and what Adam remembers }
    FSlopes, FSpeeds, FSquares: TNumbers;
    FExamples: Integer;
    FFirstPower, FSecondPower: Double;
    procedure Prepare;
    procedure Remember;
    { From one layer to the next one and back, for one example }
    procedure Forwards(Layer: Integer; Source, Target: PDouble);
    procedure Backwards(Layer: Integer; Source, Target, Wrongs, Error: PDouble);
  public
    { Every layer from the inputs to the outputs. Chance gives numbers from 0 to 1. }
    constructor Create(const Sizes: array of Integer);
    procedure Assign(Source: TNetwork);
    { Begins with small weights by chance. State is changed, and must not be 0. }
    procedure Shuffle(var State: QWord);
    { The outputs, which stay until the next question }
    function Ask(const Inputs: TNumbers): TNumbers;
    { After Ask: how much every output is wrong, as the slope of the error }
    procedure Teach(const Slopes: TNumbers);
    { The same for Count examples, whose numbers stand one after the other. The Free Pascal of Arti Studio does it
      with the vector instructions of the processor, which add in another order than Ask. }
    function AskMany(const Inputs: TNumbers; Count: Integer): PDouble;
    procedure TeachMany(const Slopes: TNumbers; Count: Integer);
    { Changes the weights for the mean of the examples since the last time (Adam) }
    procedure Improve(const Speed: Double);
    { Moves the weights this part of the way to those of the other one }
    procedure Follow(Other: TNetwork; const Share: Double);
    { Only the first outputs stay. }
    procedure KeepOutputs(Count: Integer);
    { Shorter numbers, so that the network can be written down }
    procedure RoundWeights(Digits: Integer);
    { For every neuron after the first layer: a weight for every one before, and then the one that is always added }
    property Weights: TNumbers read FWeights write FWeights;
    property Sizes: TSizes read FSizes;
    { For every input }
    property Shifts: TNumbers read FShifts write FShifts;
    property Scales: TNumbers read FScales write FScales;
  end;

{ Chances of their own (xorshift64*), so that a program can use Random for something else }
function NextOf(var State: QWord): QWord;
function FirstOf(Seed: Int64): QWord;
{ From 0 to less than 1 }
function ShareOf(var State: QWord): Double;

implementation

uses
  Math{$ifdef ARTI_FPC}, ArtiKernels, ArtiMatrix{$endif};

{$push}{$Q-}{$R-}
function NextOf(var State: QWord): QWord;
begin
  State := State xor (State shr 12);
  State := State xor (State shl 25);
  State := State xor (State shr 27);
  Result := State * QWord($2545F4914F6CDD1D);
end;

function FirstOf(Seed: Int64): QWord;
begin
  Result := QWord(Seed) * QWord($9E3779B97F4A7C15) + QWord($BF58476D1CE4E5B9);
  if Result = 0 then Result := 1;
end;
{$pop}

function ShareOf(var State: QWord): Double;
begin
  Result := (NextOf(State) shr 11) / 9007199254740992.0;
end;

constructor TNetwork.Create(const Sizes: array of Integer);
var
  I, Count: Integer;
begin
  inherited Create;
  SetLength(FSizes, Length(Sizes));
  Count := 0;
  SetLength(FFirsts, Length(Sizes));
  for I := 0 to High(Sizes) do
  begin
    FSizes[I] := Sizes[I];
    if I = 0 then Continue;
    FFirsts[I] := Count;
    Inc(Count, (Sizes[I - 1] + 1) * Sizes[I]);
  end;
  SetLength(FWeights, Count);
  SetLength(FShifts, Sizes[0]);
  SetLength(FScales, Sizes[0]);
  for I := 0 to High(FScales) do FScales[I] := 1;
  Prepare;
end;

procedure TNetwork.Prepare;
var
  I: Integer;
begin
  SetLength(FValues, Length(FSizes));
  SetLength(FErrors, Length(FSizes));
  for I := 0 to High(FSizes) do
  begin
    SetLength(FValues[I], FSizes[I]);
    SetLength(FErrors[I], FSizes[I]);
  end;
  FManyValues := nil;
  FManyErrors := nil;
  FSlopes := nil;
  FSpeeds := nil;
  FSquares := nil;
  FExamples := 0;
  FFirstPower := 1;
  FSecondPower := 1;
end;

procedure TNetwork.Assign(Source: TNetwork);
begin
  FSizes := Copy(Source.FSizes);
  FFirsts := Copy(Source.FFirsts);
  FWeights := Copy(Source.FWeights);
  FShifts := Copy(Source.FShifts);
  FScales := Copy(Source.FScales);
  Prepare;
end;

procedure TNetwork.Shuffle(var State: QWord);
var
  Layer, Neuron, I, Place: Integer;
  Limit: Double;
begin
  Place := 0;
  for Layer := 1 to High(FSizes) do
  begin
    { He's rule for neurons that stop at zero, and little at the end, so that no output begins with an advantage }
    Limit := Sqrt(6 / FSizes[Layer - 1]);
    if Layer = High(FSizes) then Limit := 0.01 * Limit;
    for Neuron := 1 to FSizes[Layer] do
    begin
      for I := 1 to FSizes[Layer - 1] do
      begin
        FWeights[Place] := Limit * (2 * ShareOf(State) - 1);
        Inc(Place);
      end;
      FWeights[Place] := 0;
      Inc(Place);
    end;
  end;
end;

{ The loops that take the time. Everything has the right length. }
{$push}{$R-}{$Q-}
procedure TNetwork.Forwards(Layer: Integer; Source, Target: PDouble);
var
  Neuron, I, Before: Integer;
  Weight: PDouble;
  Sum, Second, Third, Fourth: Double;
begin
  Before := FSizes[Layer - 1];
  Weight := PDouble(FWeights) + FFirsts[Layer];
  for Neuron := 0 to FSizes[Layer] - 1 do
  begin
    { Four sums at a time are three times as fast. Whoever writes the network in another language has to add in this
      order too, to get the same numbers to the last digit. }
    Sum := Weight[Before];
    Second := 0;
    Third := 0;
    Fourth := 0;
    I := 0;
    while I + 3 < Before do
    begin
      Sum := Sum + Weight[I] * Source[I];
      Second := Second + Weight[I + 1] * Source[I + 1];
      Third := Third + Weight[I + 2] * Source[I + 2];
      Fourth := Fourth + Weight[I + 3] * Source[I + 3];
      Inc(I, 4);
    end;
    while I < Before do
    begin
      Sum := Sum + Weight[I] * Source[I];
      Inc(I);
    end;
    Sum := (Sum + Second) + (Third + Fourth);
    if (Sum < 0) and (Layer < High(FSizes)) then Sum := 0;
    Target[Neuron] := Sum;
    Inc(Weight, Before + 1);
  end;
end;

procedure TNetwork.Backwards(Layer: Integer; Source, Target, Wrongs, Error: PDouble);
var
  Neuron, I, Before: Integer;
  Weight, Slope: PDouble;
  Wrong: Double;
begin
  Before := FSizes[Layer - 1];
  Weight := PDouble(FWeights) + FFirsts[Layer];
  Slope := PDouble(FSlopes) + FFirsts[Layer];
  if Layer > 1 then
    for I := 0 to Before - 1 do Error[I] := 0;
  for Neuron := 0 to FSizes[Layer] - 1 do
  begin
    Wrong := Wrongs[Neuron];
    { A neuron that let nothing through has no part in it. }
    if (Wrong <> 0) and ((Layer = High(FSizes)) or (Target[Neuron] > 0)) then
    begin
      for I := 0 to Before - 1 do Slope[I] := Slope[I] + Wrong * Source[I];
      Slope[Before] := Slope[Before] + Wrong;
      if Layer > 1 then
        for I := 0 to Before - 1 do Error[I] := Error[I] + Wrong * Weight[I];
    end;
    Inc(Weight, Before + 1);
    Inc(Slope, Before + 1);
  end;
end;

procedure TNetwork.Remember;
begin
  if FSlopes <> nil then Exit;
  SetLength(FSlopes, Length(FWeights));
  SetLength(FSpeeds, Length(FWeights));
  SetLength(FSquares, Length(FWeights));
end;

function TNetwork.Ask(const Inputs: TNumbers): TNumbers;
var
  Layer, I: Integer;
begin
  if Length(Inputs) <> FSizes[0] then
    raise EArgumentException.CreateFmt('The network needs %d numbers and got %d.', [FSizes[0], Length(Inputs)]);
  for I := 0 to High(Inputs) do FValues[0][I] := (Inputs[I] - FShifts[I]) * FScales[I];
  for Layer := 1 to High(FSizes) do Forwards(Layer, PDouble(FValues[Layer - 1]), PDouble(FValues[Layer]));
  Result := FValues[High(FValues)];
end;

procedure TNetwork.Teach(const Slopes: TNumbers);
var
  Layer, I: Integer;
begin
  Remember;
  for I := 0 to High(Slopes) do FErrors[High(FErrors)][I] := Slopes[I];
  for Layer := High(FSizes) downto 1 do
    Backwards(Layer, PDouble(FValues[Layer - 1]), PDouble(FValues[Layer]), PDouble(FErrors[Layer]),
      PDouble(FErrors[Layer - 1]));
  Inc(FExamples);
end;

function TNetwork.AskMany(const Inputs: TNumbers; Count: Integer): PDouble;
var
  Layer, Row, I, Before, Size: Integer;
  Source, Target: PDouble;
{$ifdef ARTI_FPC}
  Weight: PDouble;
{$endif}
begin
  if Length(Inputs) < Count * FSizes[0] then
    raise EArgumentException.CreateFmt('The network needs %d numbers and got %d.',
      [Count * FSizes[0], Length(Inputs)]);
  SetLength(FManyValues, Length(FSizes));
  SetLength(FManyErrors, Length(FSizes));
  for Layer := 0 to High(FSizes) do
    if Length(FManyValues[Layer]) < Count * FSizes[Layer] then
    begin
      SetLength(FManyValues[Layer], Count * FSizes[Layer]);
      SetLength(FManyErrors[Layer], Count * FSizes[Layer]);
    end;
  Size := FSizes[0];
  for Row := 0 to Count - 1 do
    for I := 0 to Size - 1 do
      FManyValues[0][Row * Size + I] := (Inputs[Row * Size + I] - FShifts[I]) * FScales[I];
  for Layer := 1 to High(FSizes) do
  begin
    Before := FSizes[Layer - 1];
    Size := FSizes[Layer];
    Source := PDouble(FManyValues[Layer - 1]);
    Target := PDouble(FManyValues[Layer]);
{$ifdef ARTI_FPC}
    { On a processor without vector instructions one after the other is faster. }
    if VectorLevel <> vlPascal then
    begin
      { The one that is always added is the last one of every row, so the matrix leaves it out. }
      Weight := PDouble(FWeights) + FFirsts[Layer];
      MatMul(Count, Size, Before, 1, Source, Before, Weight, Before + 1, 0, Target, Size, Normal, Transposed);
      for Row := 0 to Count - 1 do
      begin
        for I := 0 to Size - 1 do
        begin
          Target[I] := Target[I] + Weight[I * (Before + 1) + Before];
          if (Target[I] < 0) and (Layer < High(FSizes)) then Target[I] := 0;
        end;
        Inc(Target, Size);
      end;
      Continue;
    end;
{$endif}
    for Row := 0 to Count - 1 do Forwards(Layer, Source + Row * Before, Target + Row * Size);
  end;
  Result := PDouble(FManyValues[High(FSizes)]);
end;

procedure TNetwork.TeachMany(const Slopes: TNumbers; Count: Integer);
var
  Layer, Row, I, Before, Size: Integer;
  Source, Target, Wrongs, Error: PDouble;
{$ifdef ARTI_FPC}
  Weight, Slope: PDouble;
{$endif}
begin
  Remember;
  for I := 0 to Count * FSizes[High(FSizes)] - 1 do FManyErrors[High(FSizes)][I] := Slopes[I];
  for Layer := High(FSizes) downto 1 do
  begin
    Before := FSizes[Layer - 1];
    Size := FSizes[Layer];
    Source := PDouble(FManyValues[Layer - 1]);
    Target := PDouble(FManyValues[Layer]);
    Wrongs := PDouble(FManyErrors[Layer]);
    Error := PDouble(FManyErrors[Layer - 1]);
{$ifdef ARTI_FPC}
    if VectorLevel <> vlPascal then
    begin
      Weight := PDouble(FWeights) + FFirsts[Layer];
      Slope := PDouble(FSlopes) + FFirsts[Layer];
      { A neuron that let nothing through has no part in it. }
      if Layer < High(FSizes) then
        for I := 0 to Count * Size - 1 do
          if Target[I] <= 0 then Wrongs[I] := 0;
      MatMul(Size, Before, Count, 1, Wrongs, Size, Source, Before, 1, Slope, Before + 1, Transposed, Normal);
      for Row := 0 to Count - 1 do
        for I := 0 to Size - 1 do
          Slope[I * (Before + 1) + Before] := Slope[I * (Before + 1) + Before] + Wrongs[Row * Size + I];
      if Layer > 1 then MatMul(Count, Before, Size, 1, Wrongs, Size, Weight, Before + 1, 0, Error, Before);
      Continue;
    end;
{$endif}
    for Row := 0 to Count - 1 do
      Backwards(Layer, Source + Row * Before, Target + Row * Size, Wrongs + Row * Size, Error + Row * Before);
  end;
  Inc(FExamples, Count);
end;

procedure TNetwork.Improve(const Speed: Double);
const
  First = 0.9;
  Second = 0.999;
var
  I: Integer;
  Slope, Rate, Tiny: Double;
begin
  if FExamples = 0 then Exit;
  FFirstPower := FFirstPower * First;
  FSecondPower := FSecondPower * Second;
  Rate := Speed * Sqrt(1 - FSecondPower) / (1 - FFirstPower);
  Tiny := 1E-8 * Sqrt(1 - FSecondPower);
  for I := 0 to High(FWeights) do
  begin
    Slope := FSlopes[I] / FExamples;
    FSlopes[I] := 0;
    FSpeeds[I] := First * FSpeeds[I] + (1 - First) * Slope;
    FSquares[I] := Second * FSquares[I] + (1 - Second) * Slope * Slope;
    FWeights[I] := FWeights[I] - Rate * FSpeeds[I] / (Sqrt(FSquares[I]) + Tiny);
  end;
  FExamples := 0;
end;

procedure TNetwork.Follow(Other: TNetwork; const Share: Double);
var
  I: Integer;
begin
  for I := 0 to High(FWeights) do FWeights[I] := FWeights[I] + Share * (Other.FWeights[I] - FWeights[I]);
end;
{$pop}

procedure TNetwork.KeepOutputs(Count: Integer);
begin
  FSizes[High(FSizes)] := Count;
  { Those of the last layer are at the end. }
  SetLength(FWeights, FFirsts[High(FSizes)] + (FSizes[High(FSizes) - 1] + 1) * Count);
  Prepare;
end;

procedure TNetwork.RoundWeights(Digits: Integer);

  procedure Shorten(var Numbers: TNumbers);
  var
    I: Integer;
    Text: string;
    Format: TFormatSettings;
  begin
    Format := DefaultFormatSettings;
    Format.DecimalSeparator := '.';
    Format.ThousandSeparator := #0;
    for I := 0 to High(Numbers) do
    begin
      Text := FloatToStrF(Numbers[I], ffExponent, Digits, 0, Format);
      Numbers[I] := StrToFloat(Text, Format);
    end;
  end;

begin
  Shorten(FWeights);
  Shorten(FShifts);
  Shorten(FScales);
end;

end.
