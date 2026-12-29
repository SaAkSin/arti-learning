{ Learns by trying: Q-learning with a table, and with a memory of what has happened. The program tells through events what can be seen and how good an action
  was, and the component finds out what to do in which situation. }
unit ArtiLearning.Learner;

{$ifdef FPC}{$mode delphi}{$H+}{$endif}

interface

uses
  SysUtils, Classes, ArtiLearning.Rules;

type
  { A number that is seen before a decision }
  TLearnInput = class(TCollectionItem)
  private
    FName, FCuts: string;
  protected
    function GetDisplayName: string; override;
  public
    procedure Assign(Source: TPersistent); override;
  published
    property Name: string read FName write FName;
    { Where a new level begins, such as "1, 3, 6". Empty finds limits from what random actions lead to. }
    property Cuts: string read FCuts write FCuts;
  end;

  { A number that is decided }
  TLearnChoice = class(TCollectionItem)
  private
    FName, FValues: string;
  protected
    function GetDisplayName: string; override;
  public
    procedure Assign(Source: TPersistent); override;
  published
    property Name: string read FName write FName;
    { What to choose from, such as "1..5" or "0, 0.5, 1" }
    property Values: string read FValues write FValues;
  end;

  TLearnInputs = class(TOwnedCollection)
  private
    function GetInput(Index: Integer): TLearnInput;
  public
    function Add(const Name: string; const Cuts: string = ''): TLearnInput; reintroduce;
    property Items[Index: Integer]: TLearnInput read GetInput; default;
  end;

  TLearnChoices = class(TOwnedCollection)
  private
    function GetChoice(Index: Integer): TLearnChoice;
  public
    function Add(const Name: string; const Values: string = ''): TLearnChoice; reintroduce;
    property Items[Index: Integer]: TLearnChoice read GetChoice; default;
  end;

  { Nothing to do; random actions to find limits; learning; comparing what was learned with always doing the same }
  TLearnPhase = (lpIdle, lpLooking, lpLearning, lpTesting);

  { Begins an episode. The same seed has to lead to the same chances. Seen has a number for every input. }
  TLearnStartEvent = procedure(Sender: TObject; Seed: Int64; var Seen: TNumbers; var IsOver: Boolean) of object;
  { Does this, with a value for every choice, and tells what is seen then. The larger the reward, the better. }
  TLearnStepEvent = procedure(Sender: TObject; const Action: TNumbers; var Seen: TNumbers; var Reward: Double;
    var IsOver: Boolean) of object;

  { Always the same action, for comparison }
  TLearnScore = record
    Action: Integer;
    { How many episodes it was tried in }
    Count: Integer;
    { The mean sum of rewards of an episode }
    Mean: Double;
  end;

  TQLearner = class(TComponent)
  private
    FInputs: TLearnInputs;
    FChoices: TLearnChoices;
    FEpisodes, FTrials, FMostStates: Integer;
    FSeed: Int64;
    FDiscount, FLeastCuriosity: Double;
    FRule: TLearnedRule;
    FOnStart: TLearnStartEvent;
    FOnStep: TLearnStepEvent;
    FOnProgress: TNotifyEvent;
    FPhase: TLearnPhase;
    FDone, FTotal: Integer;
    FIsStopped: Boolean;
    FChance: QWord;
    FActions: Integer;
    { For every situation and action: what it is worth, and how often it was tried }
    FWorth: array of Double;
    FCounts: array of Integer;
    { What has happened, the oldest replaced by the newest when it is full. Following is -1 at the end of an episode. }
    FMemory: array of record
      State, Action, Following: Integer;
      Reward: Double;
    end;
    FMemoryCount, FMemoryNext: Integer;
    FRecent: Double;
    FScores: array of TLearnScore;
    FLearnedScore, FGain, FGainError: Double;
    procedure SetInputs(Value: TLearnInputs);
    procedure SetChoices(Value: TLearnChoices);
    function GetScore(Index: Integer): TLearnScore;
    function NextChance(Count: Integer): Integer;
    function NextShare: Double;
    procedure Enter(Phase: TLearnPhase; Total: Integer);
    { After an episode. False when it has to end }
    function GoOn: Boolean;
    function BestOf(State: Integer): Integer;
    { What it is worth to have come here }
    function WorthOf(State: Integer): Double;
    procedure Update(State, Action: Integer; const Reward: Double; Following: Integer);
    procedure Remember(State, Action: Integer; const Reward: Double; Following: Integer);
    { Learns from everything that it remembers, until that changes nothing any more }
    procedure Think;
    procedure CheckSeen(const Seen: TNumbers);
    { One episode. Fixed is the action, or -1 for the rule, or -2 for chance }
    function RunFixed(Seed: Int64; Fixed: Integer): Double;
    function RunLearning(Seed: Int64; const Curiosity: Double): Double;
    function FindCuts: Boolean;
    function Compare: Boolean;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { Takes as long as its episodes. False when Stop was called; there is no rule then. What the events raise comes
      through, and also ELearning for something that cannot be learned. }
    function Learn: Boolean;
    { Ends Learn after this episode. OnProgress can call it. }
    procedure Stop;
    { What the learned rule says }
    function Choose(const Seen: TNumbers): TNumbers;
    { Without a table before the first Learn. It can be loaded from a file. }
    property Rule: TLearnedRule read FRule;
    property Phase: TLearnPhase read FPhase;
    { Episodes of this phase }
    property Done: Integer read FDone;
    property Total: Integer read FTotal;
    { The mean reward of the last episodes, a hundred or so }
    property Recent: Double read FRecent;
    { After Learn, in new episodes: the mean reward of the rule, how much more that is than the best action that is
      always the same, and the half width of the 95 % confidence interval of that difference }
    property LearnedScore: Double read FLearnedScore;
    property Gain: Double read FGain;
    property GainError: Double read FGainError;
    function ScoreCount: Integer;
    { Always the same action, the best one first }
    property Scores[Index: Integer]: TLearnScore read GetScore;
  published
    property Inputs: TLearnInputs read FInputs write SetInputs;
    property Choices: TLearnChoices read FChoices write SetChoices;
    { To learn from }
    property Episodes: Integer read FEpisodes write FEpisodes default 5000;
    { For the comparison afterwards }
    property Trials: Integer read FTrials write FTrials default 200;
    { The same seed learns the same rule. }
    property Seed: Int64 read FSeed write FSeed default 1;
    property MostStates: Integer read FMostStates write FMostStates default 60000;
    { What a reward is worth one step later. 1 counts all rewards of an episode alike. }
    property Discount: Double read FDiscount write FDiscount;
    { The share of random actions at the end. It begins with 1. }
    property LeastCuriosity: Double read FLeastCuriosity write FLeastCuriosity;
    property OnStart: TLearnStartEvent read FOnStart write FOnStart;
    property OnStep: TLearnStepEvent read FOnStep write FOnStep;
    { After every episode }
    property OnProgress: TNotifyEvent read FOnProgress write FOnProgress;
  end;

implementation

uses
  Math;

const
  { Episodes with random actions before the limits are set }
  LookingEpisodes = 40;
  { Of the numbers that are seen in them, for every input }
  MostSamples = 20000;
  { Levels of an input whose limits are found, and situations altogether }
  MostLevels = 16;
  UsualStates = 4000;
  { The first part of learning, in which curiosity gets less }
  CuriousShare = 0.7;
  { How fast later experience counts less: 1 is the mean of all, less forgets the first ones }
  Forgetting = 0.7;
  { Episodes for the comparison have other seeds than those for learning. }
  TrialSeed = 1000000000;
  { All actions are tried this often, and then the best ones as often as the rule }
  FirstTrials = 20;
  Finalists = 5;
  { Steps that are remembered, and how often they are thought through }
  MostMemory = 1000000;
  Thoughts = 10;
  MostRounds = 100;
  { An action counts as tried in a situation when it was tried this often there, or no other one was. One try says
    little where chance decides. }
  EnoughTries = 5;
  { The table of values has not more numbers than this. }
  MostNumbers = 20000000;

{ TLearnInput }

function TLearnInput.GetDisplayName: string;
begin
  if FName <> '' then Result := FName else Result := inherited GetDisplayName;
end;

procedure TLearnInput.Assign(Source: TPersistent);
begin
  if Source is TLearnInput then
  begin
    FName := TLearnInput(Source).FName;
    FCuts := TLearnInput(Source).FCuts;
  end
  else inherited Assign(Source);
end;

{ TLearnChoice }

function TLearnChoice.GetDisplayName: string;
begin
  if FName <> '' then Result := FName else Result := inherited GetDisplayName;
end;

procedure TLearnChoice.Assign(Source: TPersistent);
begin
  if Source is TLearnChoice then
  begin
    FName := TLearnChoice(Source).FName;
    FValues := TLearnChoice(Source).FValues;
  end
  else inherited Assign(Source);
end;

{ TLearnInputs }

function TLearnInputs.GetInput(Index: Integer): TLearnInput;
begin
  Result := TLearnInput(inherited Items[Index]);
end;

function TLearnInputs.Add(const Name, Cuts: string): TLearnInput;
begin
  Result := TLearnInput(inherited Add);
  Result.Name := Name;
  Result.Cuts := Cuts;
end;

{ TLearnChoices }

function TLearnChoices.GetChoice(Index: Integer): TLearnChoice;
begin
  Result := TLearnChoice(inherited Items[Index]);
end;

function TLearnChoices.Add(const Name, Values: string): TLearnChoice;
begin
  Result := TLearnChoice(inherited Add);
  Result.Name := Name;
  Result.Values := Values;
end;

{ TQLearner }

constructor TQLearner.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FInputs := TLearnInputs.Create(Self, TLearnInput);
  FChoices := TLearnChoices.Create(Self, TLearnChoice);
  FRule := TLearnedRule.Create;
  FEpisodes := 5000;
  FTrials := 200;
  FSeed := 1;
  FMostStates := 60000;
  FDiscount := 1;
  FLeastCuriosity := 0.02;
end;

destructor TQLearner.Destroy;
begin
  FInputs.Free;
  FChoices.Free;
  FRule.Free;
  inherited Destroy;
end;

procedure TQLearner.SetInputs(Value: TLearnInputs);
begin
  FInputs.Assign(Value);
end;

procedure TQLearner.SetChoices(Value: TLearnChoices);
begin
  FChoices.Assign(Value);
end;

function TQLearner.ScoreCount: Integer;
begin
  Result := Length(FScores);
end;

function TQLearner.GetScore(Index: Integer): TLearnScore;
begin
  Result := FScores[Index];
end;

{ Its own chances (xorshift64*), so that the program can use Random for something else }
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

function TQLearner.NextShare: Double;
begin
  Result := (NextOf(FChance) shr 11) / 9007199254740992.0;
end;

function TQLearner.NextChance(Count: Integer): Integer;
begin
  Result := Min(Count - 1, Trunc(NextShare * Count));
end;

procedure TQLearner.Enter(Phase: TLearnPhase; Total: Integer);
begin
  FPhase := Phase;
  FDone := 0;
  FTotal := Total;
end;

function TQLearner.GoOn: Boolean;
begin
  Inc(FDone);
  if Assigned(FOnProgress) then FOnProgress(Self);
  Result := not FIsStopped;
end;

procedure TQLearner.Stop;
begin
  FIsStopped := True;
end;

function TQLearner.Choose(const Seen: TNumbers): TNumbers;
begin
  Result := FRule.Choose(Seen);
end;

procedure TQLearner.CheckSeen(const Seen: TNumbers);
var
  I: Integer;
begin
  if Length(Seen) <> FInputs.Count then
    raise ELearning.CreateFmt('There are %d inputs, but %d numbers were seen.', [FInputs.Count, Length(Seen)]);
  for I := 0 to High(Seen) do
    if IsNan(Seen[I]) then raise ELearning.CreateFmt('%s is not a number.', [FInputs[I].Name]);
end;

{ The best action that was tried here often enough, or else at all, or -1 }
function TQLearner.BestOf(State: Integer): Integer;
var
  I, First: Integer;
  IsSure, IsBestSure: Boolean;
begin
  Result := -1;
  IsBestSure := False;
  First := State * FActions;
  for I := 0 to FActions - 1 do
  begin
    if FCounts[First + I] = 0 then Continue;
    IsSure := FCounts[First + I] >= EnoughTries;
    if (Result < 0) or IsSure and not IsBestSure
      or (IsSure = IsBestSure) and (FWorth[First + I] > FWorth[First + Result]) then
    begin
      Result := I;
      IsBestSure := IsSure;
    end;
  end;
end;

function TQLearner.WorthOf(State: Integer): Double;
var
  Best: Integer;
begin
  if State < 0 then Exit(0);
  Best := BestOf(State);
  if Best < 0 then Result := 0 else Result := FWorth[State * FActions + Best];
end;

procedure TQLearner.Update(State, Action: Integer; const Reward: Double; Following: Integer);
var
  Place: Integer;
begin
  Place := State * FActions + Action;
  Inc(FCounts[Place]);
  FWorth[Place] := FWorth[Place] + (Reward + FDiscount * WorthOf(Following) - FWorth[Place])
    / Power(FCounts[Place], Forgetting);
end;

procedure TQLearner.Remember(State, Action: Integer; const Reward: Double; Following: Integer);
begin
  if (FMemoryCount = Length(FMemory)) and (FMemoryCount < MostMemory) then
    SetLength(FMemory, Min(MostMemory, 2 * FMemoryCount + 1024));
  if FMemoryNext = Length(FMemory) then FMemoryNext := 0;
  FMemory[FMemoryNext].State := State;
  FMemory[FMemoryNext].Action := Action;
  FMemory[FMemoryNext].Reward := Reward;
  FMemory[FMemoryNext].Following := Following;
  Inc(FMemoryNext);
  FMemoryCount := Max(FMemoryCount, FMemoryNext);
end;

procedure TQLearner.Think;
var
  Sums, Best: TNumbers;
  Counts: array of Integer;
  I, Place, Round_: Integer;
  Value, Change, Largest: Double;
begin
  Sums := nil;
  Counts := nil;
  Best := nil;
  SetLength(Best, FRule.StateCount);
  for Round_ := 1 to MostRounds do
  begin
    { SetLength would keep the old numbers. }
    Sums := nil;
    Counts := nil;
    SetLength(Sums, Length(FWorth));
    SetLength(Counts, Length(FWorth));
    for I := 0 to High(Best) do Best[I] := WorthOf(I);
    { From the end to the start of the episodes }
    for I := FMemoryCount - 1 downto 0 do
    begin
      Place := FMemory[I].State * FActions + FMemory[I].Action;
      Value := FMemory[I].Reward;
      if FMemory[I].Following >= 0 then Value := Value + FDiscount * Best[FMemory[I].Following];
      Sums[Place] := Sums[Place] + Value;
      Inc(Counts[Place]);
    end;
    Change := 0;
    Largest := 0;
    for I := 0 to High(Sums) do
      if Counts[I] > 0 then
      begin
        Value := Sums[I] / Counts[I];
        Change := Max(Change, Abs(Value - FWorth[I]));
        Largest := Max(Largest, Abs(Value));
        FWorth[I] := Value;
      end;
    if Change <= 1E-4 * Largest then Exit;
  end;
end;

function TQLearner.RunFixed(Seed: Int64; Fixed: Integer): Double;
var
  Seen: TNumbers;
  IsOver: Boolean;
  Action: Integer;
  Reward: Double;
begin
  Result := 0;
  Seen := nil;
  IsOver := False;
  FOnStart(Self, Seed, Seen, IsOver);
  while not IsOver do
  begin
    CheckSeen(Seen);
    Action := Fixed;
    if Fixed < 0 then Action := FRule.Table[FRule.StateOf(Seen)];
    Reward := 0;
    FOnStep(Self, FRule.ActionValues(Action), Seen, Reward, IsOver);
    Result := Result + Reward;
  end;
end;

function TQLearner.RunLearning(Seed: Int64; const Curiosity: Double): Double;
var
  Seen: TNumbers;
  IsOver: Boolean;
  State, Action, Following: Integer;
  Reward: Double;
begin
  Result := 0;
  Seen := nil;
  IsOver := False;
  FOnStart(Self, Seed, Seen, IsOver);
  if IsOver then Exit;
  CheckSeen(Seen);
  State := FRule.StateOf(Seen);
  while not IsOver do
  begin
    Action := -1;
    if NextShare >= Curiosity then Action := BestOf(State);
    if Action < 0 then Action := NextChance(FActions);
    Reward := 0;
    FOnStep(Self, FRule.ActionValues(Action), Seen, Reward, IsOver);
    if IsNan(Reward) or IsInfinite(Reward) then raise ELearning.Create('The reward is not a number.');
    Result := Result + Reward;
    Following := -1;
    if not IsOver then
    begin
      CheckSeen(Seen);
      Following := FRule.StateOf(Seen);
    end;
    Update(State, Action, Reward, Following);
    Remember(State, Action, Reward, Following);
    State := Following;
  end;
end;

procedure SortNumbers(var Items: TNumbers; First, Last: Integer);
var
  I, J: Integer;
  Middle, Kept: Double;
begin
  while First < Last do
  begin
    I := First;
    J := Last;
    Middle := Items[(First + Last) div 2];
    repeat
      while Items[I] < Middle do Inc(I);
      while Items[J] > Middle do Dec(J);
      if I <= J then
      begin
        Kept := Items[I];
        Items[I] := Items[J];
        Items[J] := Kept;
        Inc(I);
        Dec(J);
      end;
    until I > J;
    { The smaller part first, so that this never goes deep }
    if J - First < Last - I then
    begin
      SortNumbers(Items, First, J);
      First := I;
    end
    else
    begin
      SortNumbers(Items, I, Last);
      Last := J;
    end;
  end;
end;

{ Limits that divide these numbers into levels that come about equally often }
function LimitsOf(Items: TNumbers; Levels: Integer): TNumbers;
var
  I, Count, Distinct: Integer;
begin
  Result := nil;
  if Length(Items) < 2 then Exit;
  SortNumbers(Items, 0, High(Items));
  Distinct := 1;
  for I := 1 to High(Items) do
    if Items[I] > Items[I - 1] then Inc(Distinct);
  SetLength(Result, Levels + 1);
  Count := 0;
  if Distinct <= Levels then
  begin
    for I := 1 to High(Items) do
      if Items[I] > Items[I - 1] then
      begin
        Result[Count] := Items[I];
        Inc(Count);
      end;
  end
  else
    for I := 1 to Levels - 1 do
      if (Items[Int64(Length(Items)) * I div Levels] > Items[0])
        and ((Count = 0) or (Items[Int64(Length(Items)) * I div Levels] > Result[Count - 1])) then
      begin
        Result[Count] := Items[Int64(Length(Items)) * I div Levels];
        Inc(Count);
      end;
  SetLength(Result, Count);
end;

{ Makes the inputs of the rule. The choices are there already. }
function TQLearner.FindCuts: Boolean;
var
  Limits, Samples: array of TNumbers;
  I, Episode, Count, Open, Levels: Integer;
  Fixed: Double;
  Seen: TNumbers;
  Reward: Double;
  IsOver: Boolean;

  procedure Keep;
  var
    I: Integer;
  begin
    CheckSeen(Seen);
    if Count = MostSamples then Exit;
    for I := 0 to High(Samples) do
    begin
      if Count = Length(Samples[I]) then SetLength(Samples[I], 2 * Count + 256);
      Samples[I][Count] := Seen[I];
    end;
    Inc(Count);
  end;

begin
  Limits := nil;
  Samples := nil;
  SetLength(Limits, FInputs.Count);
  SetLength(Samples, FInputs.Count);
  Open := 0;
  Fixed := 1;
  for I := 0 to High(Limits) do
  begin
    try
      Limits[I] := NumbersOf(FInputs[I].Cuts);
    except
      on E: ELearning do raise ELearning.CreateFmt('%s: %s', [FInputs[I].Name, E.Message]);
    end;
    if Trim(FInputs[I].Cuts) = '' then Inc(Open) else Fixed := Fixed * (Length(Limits[I]) + 1);
  end;
  if Open > 0 then
  begin
    Enter(lpLooking, LookingEpisodes);
    Count := 0;
    for Episode := 0 to LookingEpisodes - 1 do
    begin
      Seen := nil;
      IsOver := False;
      FOnStart(Self, FSeed + Episode, Seen, IsOver);
      while not IsOver do
      begin
        Keep;
        FOnStep(Self, FRule.ActionValues(NextChance(FActions)), Seen, Reward, IsOver);
      end;
      if not GoOn then Exit(False);
    end;
    if Count = 0 then raise ELearning.Create('No action was asked for in any episode.');
    Levels := EnsureRange(Trunc(Power(Max(1, UsualStates / Fixed), 1 / Open) + 1E-9), 2, MostLevels);
    for I := 0 to High(Limits) do
      if Trim(FInputs[I].Cuts) = '' then
      begin
        SetLength(Samples[I], Count);
        Limits[I] := LimitsOf(Samples[I], Levels);
      end;
  end;
  for I := 0 to High(Limits) do FRule.AddInput(FInputs[I].Name, Limits[I]);
  Result := True;
end;

{ In the same new episodes for all of them }
function TQLearner.Compare: Boolean;
var
  I, J, State, Best, Last, First: Integer;
  Kept: TLearnScore;
  Sums, Difference, Squares: Double;
  Results: TNumbers;

  { One more action goes on until it was tried this often. }
  function Go(Index, Count: Integer): Boolean;
  var
    Total: Double;
  begin
    Total := FScores[Index].Mean * FScores[Index].Count;
    while FScores[Index].Count < Count do
    begin
      Total := Total + RunFixed(FSeed + TrialSeed + FScores[Index].Count, FScores[Index].Action);
      Inc(FScores[Index].Count);
      if not GoOn then Exit(False);
    end;
    FScores[Index].Mean := Total / FScores[Index].Count;
    Result := True;
  end;

  procedure Sort(Count: Integer);
  var
    I, J: Integer;
  begin
    for I := 1 to Count - 1 do
    begin
      Kept := FScores[I];
      J := I;
      while (J > 0) and (FScores[J - 1].Mean < Kept.Mean) do
      begin
        FScores[J] := FScores[J - 1];
        Dec(J);
      end;
      FScores[J] := Kept;
    end;
  end;

begin
  First := Min(FirstTrials, FTrials);
  Last := Min(Finalists, FActions);
  Enter(lpTesting, FActions * First + Last * (FTrials - First) + 2 * FTrials);
  SetLength(FScores, FActions);
  for I := 0 to FActions - 1 do
  begin
    FScores[I].Action := I;
    FScores[I].Count := 0;
    FScores[I].Mean := 0;
    if not Go(I, First) then Exit(False);
  end;
  Sort(FActions);
  for I := 0 to Last - 1 do
    if not Go(I, FTrials) then Exit(False);
  Sort(Last);
  { Where it has never been: what is best without looking }
  for State := 0 to FRule.StateCount - 1 do
  begin
    Best := BestOf(State);
    if Best < 0 then Best := FScores[0].Action;
    FRule.Table[State] := Best;
  end;
  { The same days as the best action, one by one }
  Results := nil;
  SetLength(Results, FTrials);
  Sums := 0;
  for J := 0 to FTrials - 1 do
  begin
    Results[J] := RunFixed(FSeed + TrialSeed + J, -1);
    Sums := Sums + Results[J];
    if not GoOn then Exit(False);
  end;
  FLearnedScore := Sums / FTrials;
  FGain := FLearnedScore - FScores[0].Mean;
  Squares := 0;
  for J := 0 to FTrials - 1 do
  begin
    Difference := Results[J] - RunFixed(FSeed + TrialSeed + J, FScores[0].Action) - FGain;
    Squares := Squares + Sqr(Difference);
    if not GoOn then Exit(False);
  end;
  if FTrials > 1 then FGainError := 1.96 * Sqrt(Squares / (FTrials - 1) / FTrials) else FGainError := Infinity;
  Result := True;
end;

function TQLearner.Learn: Boolean;
var
  I: Integer;

  function LearnAll: Boolean;
  var
    I: Integer;
    Reward: Double;
  begin
    if not FindCuts then Exit(False);
    FRule.MakeTable(FMostStates);
    if Int64(FRule.StateCount) * FActions > MostNumbers then
      raise ELearning.CreateFmt('%d situations with %d actions are too many.', [FRule.StateCount, FActions]);
    SetLength(FWorth, FRule.StateCount * FActions);
    SetLength(FCounts, FRule.StateCount * FActions);
    Enter(lpLearning, FEpisodes);
    for I := 0 to FEpisodes - 1 do
    begin
      { Only random actions at first, and later more and more of what it has learned }
      Reward := RunLearning(FSeed + LookingEpisodes + I, Max(FLeastCuriosity, 1 - I / (CuriousShare * FEpisodes)));
      FRecent := FRecent + (Reward - FRecent) / Min(I + 1, 100);
      if ((I + 1) mod Max(1, FEpisodes div Thoughts) = 0) or (I = FEpisodes - 1) then Think;
      if not GoOn then Exit(False);
    end;
    Result := Compare;
  end;

begin
  if FPhase <> lpIdle then raise ELearning.Create('It is learning already.');
  if not Assigned(FOnStart) or not Assigned(FOnStep) then raise ELearning.Create('OnStart and OnStep are needed.');
  if (FEpisodes < 1) or (FTrials < 1) then raise ELearning.Create('Episodes and Trials have to be at least 1.');
  Result := False;
  FIsStopped := False;
  FChance := FirstOf(FSeed);
  FScores := nil;
  FWorth := nil;
  FCounts := nil;
  FMemory := nil;
  FMemoryCount := 0;
  FMemoryNext := 0;
  FRecent := 0;
  FLearnedScore := 0;
  FGain := 0;
  FGainError := 0;
  FRule.Clear;
  try
    for I := 0 to FChoices.Count - 1 do
      try
        FRule.AddChoice(FChoices[I].Name, NumbersOf(FChoices[I].Values));
      except
        on E: ELearning do
          if Pos(FChoices[I].Name + ':', E.Message) = 1 then raise
          else raise ELearning.CreateFmt('%s: %s', [FChoices[I].Name, E.Message]);
      end;
    FActions := FRule.ActionCount;
    if FActions = 0 then raise ELearning.Create('There is nothing to decide.');
    Result := LearnAll;
  finally
    FPhase := lpIdle;
    FWorth := nil;
    FCounts := nil;
    FMemory := nil;
    { Not half of a rule }
    if not Result then FRule.Clear;
  end;
end;

end.
