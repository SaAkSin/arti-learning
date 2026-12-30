{ A component that answers with a model in the ONNX format. It names the file and what the answers mean in the form, so a
  program only has to ask. ArtiLearning.Onnx does the work. }
unit ArtiLearning.Runner;

{$mode delphi}{$H+}

interface

uses
  SysUtils, Classes, ArtiLearning.Onnx;

type
  TNumbers = ArtiLearning.Onnx.TNumbers;

  TOnnxRunner = class(TComponent)
  private
    FFileName: string;
    FLabels: TStringList;
    FThreads: Integer;
    FModel: TOnnxModel;
    procedure SetFileName(const Value: string);
    function GetLabels: TStrings;
    procedure SetLabels(Value: TStrings);
    procedure SetThreads(Value: Integer);
    function GetIsOpen: Boolean;
    function GetModel: TOnnxModel;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { Opens the model now. Otherwise the first question does that. Call it before several threads ask. }
    procedure Open;
    { Opens a model that is not in a file }
    procedure OpenData(const Data: TBytes);
    procedure Close;
    { Where the model is looked for }
    function FullName: string;
    { For a model with one input: what its first output says }
    function Ask(const Numbers: TNumbers): TNumbers;
    { The place of the largest number in the answer, from 0. Ask for one row at a time. }
    function Best(const Numbers: TNumbers): Integer;
    { The label of the best place, or its number when there is no label }
    function BestLabel(const Numbers: TNumbers): string;
    { For models with several inputs }
    function Run(const Inputs: array of TOnnxTensor): TOnnxTensors;
    { The inputs and outputs, one in a line, such as "input features: Single [?, 4]" }
    function Description: string;
    property IsOpen: Boolean read GetIsOpen;
    { Opens the model when it is not open yet. It belongs to the component. }
    property Model: TOnnxModel read GetModel;
  published
    { Without a folder the file is next to the program. In an app of a Mac it may also be in Contents/Resources. }
    property FileName: string read FFileName write SetFileName;
    { What the numbers of the first output stand for, one in a line }
    property Labels: TStrings read GetLabels write SetLabels;
    { How many cores one question may use. 0 takes all. }
    property Threads: Integer read FThreads write SetThreads default 0;
  end;

implementation

const
  KindNames: array[TOnnxKind] of string = ('?', 'Single', 'Byte', 'ShortInt', 'Word', 'SmallInt', 'Integer', 'Int64',
    'Boolean', 'Double', 'Cardinal', 'QWord');

{ TOnnxRunner }

constructor TOnnxRunner.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FLabels := TStringList.Create;
end;

destructor TOnnxRunner.Destroy;
begin
  Close;
  FLabels.Free;
  inherited Destroy;
end;

procedure TOnnxRunner.SetFileName(const Value: string);
begin
  if FFileName = Value then Exit;
  Close;
  FFileName := Value;
end;

function TOnnxRunner.GetLabels: TStrings;
begin
  Result := FLabels;
end;

procedure TOnnxRunner.SetLabels(Value: TStrings);
begin
  FLabels.Assign(Value);
end;

procedure TOnnxRunner.SetThreads(Value: Integer);
begin
  if Value < 0 then
    Value := 0;
  if FThreads = Value then Exit;
  Close;
  FThreads := Value;
end;

function TOnnxRunner.GetIsOpen: Boolean;
begin
  Result := FModel <> nil;
end;

function TOnnxRunner.GetModel: TOnnxModel;
begin
  Open;
  Result := FModel;
end;

function TOnnxRunner.FullName: string;
var
  Dir: string;
  {$ifdef DARWIN}
  Contents: string;
  {$endif}
begin
  Result := FFileName;
  DoDirSeparators(Result);
  if (Result = '') or (ExpandFileName(Result) = Result) then Exit;
  Dir := ExtractFilePath(ExpandFileName(ParamStr(0)));
  {$ifdef DARWIN}
  { <program>.app/Contents/MacOS }
  Contents := ExtractFilePath(ExcludeTrailingPathDelimiter(Dir));
  if ExtractFileExt(ExcludeTrailingPathDelimiter(ExtractFilePath(ExcludeTrailingPathDelimiter(Contents)))) = '.app' then
  begin
    if FileExists(Contents + 'Resources/' + Result) then Exit(Contents + 'Resources/' + Result);
    { Next to the app, where the program is on other systems }
    if not FileExists(Dir + Result) then
      Dir := ExtractFilePath(ExcludeTrailingPathDelimiter(ExtractFilePath(ExcludeTrailingPathDelimiter(Contents))));
  end;
  {$endif}
  Result := Dir + Result;
end;

procedure TOnnxRunner.Open;
begin
  if FModel <> nil then Exit;
  if FFileName = '' then
    raise EOnnx.CreateFmt('%s has no FileName.', [Name]);
  FModel := TOnnxModel.Create(FullName, FThreads);
end;

procedure TOnnxRunner.OpenData(const Data: TBytes);
begin
  Close;
  FModel := TOnnxModel.Create(Data, FThreads);
end;

procedure TOnnxRunner.Close;
begin
  FreeAndNil(FModel);
end;

function TOnnxRunner.Ask(const Numbers: TNumbers): TNumbers;
begin
  Result := Model.Ask(Numbers);
end;

function TOnnxRunner.Best(const Numbers: TNumbers): Integer;
var
  Answer: TNumbers;
  I: Integer;
begin
  Answer := Ask(Numbers);
  if Answer = nil then
    raise EOnnx.Create('The answer of the model has no numbers.');
  Result := 0;
  for I := 1 to High(Answer) do
    if Answer[I] > Answer[Result] then
      Result := I;
end;

function TOnnxRunner.BestLabel(const Numbers: TNumbers): string;
var
  Place: Integer;
begin
  Place := Best(Numbers);
  if Place < FLabels.Count then
    Result := FLabels[Place]
  else
    Result := IntToStr(Place);
end;

function TOnnxRunner.Run(const Inputs: array of TOnnxTensor): TOnnxTensors;
begin
  Result := Model.Run(Inputs);
end;

function TOnnxRunner.Description: string;

  procedure Add(const Role: string; const Place: TOnnxPlace);
  var
    I: Integer;
    Sizes: string;
  begin
    Sizes := '';
    for I := 0 to High(Place.Shape) do
    begin
      if I > 0 then
        Sizes := Sizes + ', ';
      if Place.Shape[I] < 0 then
        Sizes := Sizes + '?'
      else
        Sizes := Sizes + IntToStr(Place.Shape[I]);
    end;
    if Result <> '' then
      Result := Result + LineEnding;
    Result := Result + Format('%s %s: %s [%s]', [Role, Place.Name, KindNames[Place.Kind], Sizes]);
  end;

var
  I: Integer;
begin
  Result := '';
  for I := 0 to Model.InputCount - 1 do
    Add('input', Model.Inputs[I]);
  for I := 0 to Model.OutputCount - 1 do
    Add('output', Model.Outputs[I]);
end;

end.
