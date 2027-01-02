{ Tests of the package, with small worlds whose best rule is known }
program LearningTests;

{$mode delphi}{$H+}

uses
  SysUtils, Classes, Math, ArtiLearning.Networks, ArtiLearning.Rules, ArtiLearning.Learner;

type
  { A shelf for ten days. Every evening somebody orders, and every day some are sold. What is left and what is missing
    both cost something. }
  TShelf = class
    Learner: TQLearner;
    Stock, Day, StopAt, Episodes: Integer;
    Chance: Int64;
    Failure: string;
    constructor Create;
    destructor Destroy; override;
    procedure Start(Sender: TObject; Seed: Int64; var Seen: TNumbers; var IsOver: Boolean);
    procedure Step(Sender: TObject; const Action: TNumbers; var Seen: TNumbers; var Reward: Double; var IsOver: Boolean);
    procedure Progress(Sender: TObject);
  end;

  { Six lines with room for ten. At every step one is served and one or two arrive. Who finds no room is lost. The
    longest line is the best choice, which a table with few levels cannot see. }
  TLines = class
    Learner: TQLearner;
    Lines: array[0..5] of Integer;
    Time: Integer;
    Chance: QWord;
    constructor Create;
    destructor Destroy; override;
    function Look: TNumbers;
    procedure Start(Sender: TObject; Seed: Int64; var Seen: TNumbers; var IsOver: Boolean);
    procedure Step(Sender: TObject; const Action: TNumbers; var Seen: TNumbers; var Reward: Double; var IsOver: Boolean);
  end;

var
  Checks, Failures: Integer;

procedure Check(IsRight: Boolean; const Name: string);
begin
  Inc(Checks);
  if IsRight then Exit;
  Inc(Failures);
  WriteLn('FAILED: ', Name);
end;

constructor TShelf.Create;
begin
  Learner := TQLearner.Create(nil);
  Learner.OnStart := Start;
  Learner.OnStep := Step;
  Learner.OnProgress := Progress;
  Learner.Inputs.Add('stock');
  Learner.Choices.Add('order', '0..4');
  Learner.Episodes := 4000;
end;

destructor TShelf.Destroy;
begin
  Learner.Free;
end;

procedure TShelf.Start(Sender: TObject; Seed: Int64; var Seen: TNumbers; var IsOver: Boolean);
begin
  if Failure <> '' then raise Exception.Create(Failure);
  Chance := Seed;
  Stock := Seed mod 5;
  Day := 0;
  Seen := [Stock];
end;

procedure TShelf.Step(Sender: TObject; const Action: TNumbers; var Seen: TNumbers; var Reward: Double; var IsOver: Boolean);
begin
  Chance := (Chance * 1103515245 + 12345) and $7FFFFFFF;
  { Two or three are sold. }
  Stock := Min(8, Stock + Round(Action[0])) - 2 - (Chance shr 16) mod 2;
  if Stock < 0 then
  begin
    Reward := 5 * Stock;
    Stock := 0;
  end
  else Reward := -Stock;
  Inc(Day);
  IsOver := Day = 10;
  Seen := [Stock];
end;

procedure TShelf.Progress(Sender: TObject);
begin
  Inc(Episodes);
  if Episodes = StopAt then Learner.Stop;
end;

constructor TLines.Create;
var
  I: Integer;
begin
  Learner := TQLearner.Create(nil);
  Learner.OnStart := Start;
  Learner.OnStep := Step;
  for I := 0 to High(Lines) do Learner.Inputs.Add('line ' + IntToStr(I));
  Learner.Choices.Add('serve', '0..5');
end;

destructor TLines.Destroy;
begin
  Learner.Free;
end;

function TLines.Look: TNumbers;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(Lines));
  for I := 0 to High(Lines) do Result[I] := Lines[I];
end;

procedure TLines.Start(Sender: TObject; Seed: Int64; var Seen: TNumbers; var IsOver: Boolean);
var
  I: Integer;
begin
  Chance := FirstOf(Seed);
  Time := 0;
  for I := 0 to High(Lines) do Lines[I] := Trunc(8 * ShareOf(Chance));
  Seen := Look;
end;

procedure TLines.Step(Sender: TObject; const Action: TNumbers; var Seen: TNumbers; var Reward: Double; var IsOver: Boolean);
var
  I: Integer;
begin
  I := Round(Action[0]);
  Lines[I] := Max(0, Lines[I] - 1);
  for I := 0 to High(Lines) do
    if ShareOf(Chance) < 0.175 then
      if Lines[I] < 10 then Inc(Lines[I]) else Reward := Reward - 1;
  Inc(Time);
  IsOver := Time = 100;
  Seen := Look;
end;

function ErrorOf(Learner: TQLearner): string;
begin
  Result := '';
  try
    Learner.Learn;
  except
    on E: Exception do Result := E.Message;
  end;
end;

function ErrorOfNumbers(const Text: string): string;
begin
  Result := '';
  try
    NumbersOf(Text);
  except
    on E: ELearning do Result := E.Message;
  end;
end;

procedure TestNumbers;
begin
  Check(TextOfNumbers(NumbersOf(' 1..3, 0.5 ,-2')) = '1, 2, 3, 0.5, -2', 'numbers');
  Check(NumbersOf('  ') = nil, 'no numbers');
  Check(TextOfNumbers([0.1, 1 / 3, 1E9]) = '0.1, ' + NumberText(1 / 3) + ', 1000000000', 'as short as possible');
  Check(ErrorOfNumbers('1, x') <> '', 'no number');
  Check(ErrorOfNumbers('5..1') <> '', 'the wrong way');
  Check(ErrorOfNumbers('1..1000000000') <> '', 'too many');
end;

procedure TestRule;
var
  Rule, Other: TLearnedRule;
  Wrong: string;
begin
  Rule := TLearnedRule.Create;
  Rule.AddInput('a', [1, 3]);
  Rule.AddInput('b', [0.5]);
  Rule.AddChoice('x', [10, 20]);
  Rule.AddChoice('y', [1, 2, 3]);
  Rule.MakeTable(6);
  Check((Rule.StateCount = 6) and (Rule.ActionCount = 6), 'sizes');
  Check((Rule.StateOf([0, 0]) = 0) and (Rule.StateOf([1, 0.4]) = 2) and (Rule.StateOf([99, 0.5]) = 5), 'situations');
  Check(TextOfNumbers(Rule.ActionValues(4)) = '20, 2', 'an action');
  Rule.Table[5] := 4;
  Other := TLearnedRule.Create;
  Other.LoadText(Rule.AsText);
  Check((TextOfNumbers(Other.Choose([3, 1])) = '20, 2') and (Other.AsText = Rule.AsText), 'saved and read');
  Wrong := '';
  try
    Other.LoadText('{"inputs": [], "choices": [{"name": "x", "values": [1]}], "table": [7]}');
  except
    on E: ELearning do Wrong := E.Message;
  end;
  Check((Wrong <> '') and (Other.StateCount = 0), 'a wrong file');
  Wrong := '';
  try
    Rule.MakeTable(5);
  except
    on E: ELearning do Wrong := E.Message;
  end;
  Check(Wrong <> '', 'too large');
  Rule.Free;
  Other.Free;
end;

{ The slopes that it learns from are those of its outputs. }
procedure TestNetwork;
var
  Network: TNetwork;
  Rule, Read: TLearnedRule;
  Chance: QWord;
  Before, After: Double;
  Kept, Moved: TNumbers;
  I, Turn: Integer;
  Wrong: string;

  { Half of the squares of the errors, for outputs that should be 1 and -2 }
  function ErrorNow: Double;
  var
    Outputs: TNumbers;
  begin
    Outputs := Network.Ask([0.7, -1.2, 3]);
    Result := (Sqr(Outputs[0] - 1) + Sqr(Outputs[1] + 2)) / 2;
  end;

begin
  Chance := FirstOf(5);
  Network := TNetwork.Create([3, 5, 7, 2]);
  Check(Length(Network.Weights) = 4 * 5 + 6 * 7 + 8 * 2, 'the weights of a network');
  Network.Shuffle(Chance);
  { One that all inputs reach, with numbers of all sizes }
  for I := 0 to High(Network.Weights) do Network.Weights[I] := ShareOf(Chance) - 0.4;
  Network.Shifts := [0.5, 0, 1];
  Network.Scales := [2, 1, 0.5];
  Kept := Copy(Network.Weights);
  { The first step of Adam goes against the slope. A little more of one weight shows where that is. }
  Before := ErrorNow;
  Network.Teach([Network.Ask([0.7, -1.2, 3])[0] - 1, Network.Ask([0.7, -1.2, 3])[1] + 2]);
  Network.Improve(1E-6);
  Moved := Copy(Network.Weights);
  Turn := 0;
  for I := 0 to High(Kept) do
  begin
    Network.Weights := Copy(Kept);
    Network.Weights[I] := Kept[I] + 1E-6;
    After := ErrorNow;
    if Abs(After - Before) < 1E-13 then
    begin
      if Abs(Moved[I] - Kept[I]) > 1E-12 then Inc(Turn);
    end
    else if (After > Before) <> (Moved[I] < Kept[I]) then Inc(Turn);
  end;
  Check(Turn = 0, Format('%d weights go the wrong way', [Turn]));
  { It can learn what no straight line can: whether two are different }
  Network.Free;
  Network := TNetwork.Create([2, 16, 16, 1]);
  Network.Shuffle(Chance);
  for Turn := 1 to 2000 do
  begin
    for I := 0 to 3 do Network.Teach([Network.Ask([I div 2, I mod 2])[0] - Ord(I in [1, 2])]);
    Network.Improve(0.003);
  end;
  for I := 0 to 3 do
    Check(Abs(Network.Ask([I div 2, I mod 2])[0] - Ord(I in [1, 2])) < 0.05, 'different or not ' + IntToStr(I));
  Network.Free;
  Network := TNetwork.Create([2, 4, 3]);
  Network.Shuffle(Chance);
  Network.Shifts := [1, 2];
  Rule := TLearnedRule.Create;
  Rule.AddInput('a', nil);
  Rule.AddInput('b', nil);
  Rule.AddChoice('x', [1, 2, 3]);
  Check(Rule.IsEmpty, 'no rule yet');
  Rule.Network := Network;
  Check(not Rule.IsEmpty and (Rule.StateCount = 0), 'a rule without a table');
  Read := TLearnedRule.Create;
  Read.LoadText(Rule.AsText);
  Turn := 0;
  for I := 0 to 99 do
    if Read.ActionOf([I mod 10, I div 10]) <> Rule.ActionOf([I mod 10, I div 10]) then Inc(Turn);
  Check((Turn = 0) and (Read.AsText = Rule.AsText), 'a network saved and read');
  Wrong := '';
  try
    Read.LoadText('{"inputs": [{"name": "a", "cuts": []}], "choices": [{"name": "x", "values": [1, 2]}], '
      + '"network": {"sizes": [1, 2], "shifts": [0], "scales": [1], "weights": [1, 2, 3]}}');
  except
    on E: ELearning do Wrong := E.Message;
  end;
  Check((Wrong <> '') and Read.IsEmpty, 'half of a network');
  Wrong := '';
  try
    Read.LoadText('{"inputs": [{"name": "a", "cuts": []}], "choices": [{"name": "x", "values": [1, 2]}], '
      + '"network": {"sizes": [1, 3], "shifts": [0], "scales": [1], "weights": [1, 2, 3, 4, 5, 6]}}');
  except
    on E: ELearning do Wrong := E.Message;
  end;
  Check((Wrong <> '') and Read.IsEmpty, 'a network of another rule');
  Rule.Free;
  Read.Free;
end;

{ Many examples at a time teach the same as one after the other. }
procedure TestManyExamples;
const
  Count = 11;
var
  One, Many: TNetwork;
  Chance: QWord;
  Inputs, Slopes, Outputs: TNumbers;
  Answers: PDouble;
  Turn, Row, I: Integer;
  Apart: Double;
begin
  Chance := FirstOf(9);
  One := TNetwork.Create([5, 16, 9, 3]);
  Many := TNetwork.Create([5, 16, 9, 3]);
  One.Shuffle(Chance);
  One.Shifts := [0.5, 0, 1, -1, 0.1];
  One.Scales := [2, 1, 0.5, 1, 3];
  Many.Assign(One);
  Inputs := nil;
  Slopes := nil;
  SetLength(Inputs, Count * 5);
  SetLength(Slopes, Count * 3);
  Apart := 0;
  for Turn := 1 to 100 do
  begin
    for I := 0 to High(Inputs) do Inputs[I] := 2 * ShareOf(Chance) - 1;
    Answers := Many.AskMany(Inputs, Count);
    for Row := 0 to Count - 1 do
    begin
      Outputs := Copy(One.Ask(Copy(Inputs, Row * 5, 5)));
      for I := 0 to 2 do
      begin
        Apart := Max(Apart, Abs(Outputs[I] - Answers[I]));
        { The sum, the product and the larger one of the first two }
        case I of
          0: Outputs[I] := Outputs[I] - Inputs[Row * 5] - Inputs[Row * 5 + 1];
          1: Outputs[I] := Outputs[I] - Inputs[Row * 5] * Inputs[Row * 5 + 1];
          2: Outputs[I] := Outputs[I] - Max(Inputs[Row * 5], Inputs[Row * 5 + 1]);
        end;
        Slopes[Row * 3 + I] := Outputs[I];
      end;
      One.Teach(Outputs);
      Inc(Answers, 3);
    end;
    Many.TeachMany(Slopes, Count);
    One.Improve(0.01);
    Many.Improve(0.01);
  end;
  Check(Apart < 1E-9, 'the answers to many questions at a time are ' + FloatToStr(Apart) + ' apart');
  Apart := 0;
  for I := 0 to High(One.Weights) do Apart := Max(Apart, Abs(One.Weights[I] - Many.Weights[I]));
  Check(Apart < 1E-9, 'the weights after many examples at a time are ' + FloatToStr(Apart) + ' apart');
  One.Free;
  Many.Free;
end;

procedure TestLines;
var
  World: TLines;
  Table, First: Double;
  Text: string;
begin
  World := TLines.Create;
  World.Learner.Episodes := 400;
  World.Learner.Trials := 50;
  Check(World.Learner.Learn, 'a table for six lines');
  Table := World.Learner.LearnedScore;
  World.Learner.Method := lmNetwork;
  Check(World.Learner.Learn, 'a network for six lines');
  First := World.Learner.LearnedScore;
  Check(First > Table, Format('the network loses %.2f and the table %.2f', [-First, -Table]));
  Check(TextOfNumbers(World.Learner.Choose([2, 1, 9, 1, 2, 1])) = '2', 'the longest line');
  Check(World.Learner.Gain > World.Learner.GainError, 'better than always the same line');
  Text := World.Learner.Rule.AsText;
  World.Learner.Episodes := 20;
  World.Learner.Learn;
  Check(World.Learner.Rule.AsText <> Text, 'less experience');
  Text := World.Learner.Rule.AsText;
  World.Learner.Learn;
  Check(World.Learner.Rule.AsText = Text, 'the same seed learns the same network');
  World.Learner.Neurons := 0;
  Check(ErrorOf(World.Learner) <> '', 'no neurons');
  World.Free;
end;

procedure TestShelf;
var
  Shelf: TShelf;
  First: string;
  I: Integer;
begin
  Shelf := TShelf.Create;
  Check(Shelf.Learner.Learn, 'learns');
  { Three are there every morning: then at most one is left and none is missing. }
  Check(TextOfNumbers(Shelf.Learner.Choose([0])) = '3', 'an empty shelf: ' + TextOfNumbers(Shelf.Learner.Choose([0])));
  Check(TextOfNumbers(Shelf.Learner.Choose([1])) = '2', 'one is left: ' + TextOfNumbers(Shelf.Learner.Choose([1])));
  Check(TextOfNumbers(Shelf.Learner.Choose([4])) = '0', 'enough: ' + TextOfNumbers(Shelf.Learner.Choose([4])));
  Check((Shelf.Learner.Gain > Shelf.Learner.GainError) and (Shelf.Learner.GainError > 0), 'better than always the same');
  Check(Shelf.Learner.ScoreCount = 5, 'every action was tried');
  for I := 1 to 4 do Check(Shelf.Learner.Scores[I - 1].Mean >= Shelf.Learner.Scores[I].Mean, 'the best one first');
  Check(Shelf.Learner.Phase = lpIdle, 'ready again');
  First := Shelf.Learner.Rule.AsText;
  Random(1000);
  Shelf.Learner.Learn;
  Check(Shelf.Learner.Rule.AsText = First, 'the same seed learns the same');
  Shelf.Learner.Method := lmNetwork;
  Check(Shelf.Learner.Learn, 'learns with a network');
  First := '';
  for I := 0 to 4 do First := First + TextOfNumbers(Shelf.Learner.Choose([I]));
  Check(First = '32100', 'three are there every morning: ' + First);
  Shelf.Episodes := 0;
  Shelf.StopAt := 100;
  Check(not Shelf.Learner.Learn and Shelf.Learner.Rule.IsEmpty, 'stopped with a network');
  Shelf.StopAt := 0;
  Shelf.Learner.Method := lmTable;
  Shelf.Learner.Inputs[0].Cuts := '1, 2, 3';
  Check(Shelf.Learner.Learn and (Shelf.Learner.Rule.StateCount = 4), 'with my limits');
  Shelf.Episodes := 0;
  Shelf.StopAt := 100;
  Check(not Shelf.Learner.Learn and (Shelf.Episodes = 100) and (Shelf.Learner.Rule.StateCount = 0), 'stopped');
  Shelf.Failure := 'broken';
  Check(ErrorOf(Shelf.Learner) = 'broken', 'an error of the world comes through');
  Shelf.Failure := '';
  Shelf.StopAt := 0;
  Shelf.Learner.Inputs[0].Cuts := '3, 1';
  Check(Pos('stock', ErrorOf(Shelf.Learner)) = 1, 'limits that do not grow');
  Shelf.Learner.Inputs[0].Cuts := '';
  Shelf.Learner.Choices[0].Values := 'many';
  Check(Pos('order', ErrorOf(Shelf.Learner)) = 1, 'a wrong value');
  Shelf.Learner.Choices.Clear;
  Check(ErrorOf(Shelf.Learner) <> '', 'nothing to decide');
  Shelf.Free;
end;

{ What a form does with the component }
procedure TestStream;
var
  First, Second: TQLearner;
  Stream: TMemoryStream;
begin
  First := TQLearner.Create(nil);
  Second := TQLearner.Create(nil);
  Stream := TMemoryStream.Create;
  First.Inputs.Add('stock', '1, 2');
  First.Choices.Add('order', '0..4');
  First.Discount := 0.9;
  First.Episodes := 77;
  First.Method := lmNetwork;
  First.Neurons := 9;
  Stream.WriteComponent(First);
  Stream.Position := 0;
  Stream.ReadComponent(Second);
  Check((Second.Inputs.Count = 1) and (Second.Inputs[0].Cuts = '1, 2') and (Second.Choices[0].Values = '0..4')
    and (Second.Discount = First.Discount) and (Second.Episodes = 77)
    and (Second.Method = lmNetwork) and (Second.Neurons = 9), 'saved in a form');
  Stream.Free;
  First.Free;
  Second.Free;
end;

begin
  TestNumbers;
  TestRule;
  TestNetwork;
  TestManyExamples;
  TestShelf;
  TestLines;
  TestStream;
  WriteLn(Format('LearningTests: %d of %d checks passed', [Checks - Failures, Checks]));
  if Failures > 0 then ExitCode := 1;
end.
