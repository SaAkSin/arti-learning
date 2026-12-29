{ Tests of the package, with small worlds whose best rule is known }
program LearningTests;

{$mode delphi}{$H+}

uses
  SysUtils, Classes, Math, ArtiLearning.Rules, ArtiLearning.Learner;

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
  Stream.WriteComponent(First);
  Stream.Position := 0;
  Stream.ReadComponent(Second);
  Check((Second.Inputs.Count = 1) and (Second.Inputs[0].Cuts = '1, 2') and (Second.Choices[0].Values = '0..4')
    and (Second.Discount = First.Discount) and (Second.Episodes = 77), 'saved in a form');
  Stream.Free;
  First.Free;
  Second.Free;
end;

begin
  TestNumbers;
  TestRule;
  TestShelf;
  TestStream;
  WriteLn(Format('LearningTests: %d of %d checks passed', [Checks - Failures, Checks]));
  if Failures > 0 then ExitCode := 1;
end.
