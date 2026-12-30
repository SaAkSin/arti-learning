{ Tests of ArtiLearning.Onnx with the real library, which ARTI_ONNXRUNTIME names, or without one }
program OnnxTests;

{$mode delphi}{$H+}

uses
  {$ifdef UNIX}cthreads,{$endif}
  SysUtils, Classes, Math, ArtiLearning.Onnx, ArtiLearning.Runner;

type
  TAsker = class(TThread)
  protected
    procedure Execute; override;
  public
    Model: TOnnxModel;
    Wrong: Integer;
  end;

var
  Checks, Failures: Integer;
  Models: string;

procedure Check(IsRight: Boolean; const Name: string);
begin
  Inc(Checks);
  if IsRight then Exit;
  Inc(Failures);
  WriteLn('FAILED: ', Name);
end;

function Same(const A, B: TNumbers): Boolean;
var
  I: Integer;
begin
  Result := Length(A) = Length(B);
  if Result then
    for I := 0 to High(A) do
      Result := Result and (A[I] = B[I]);
end;

procedure TAsker.Execute;
var
  I: Integer;
begin
  for I := 1 to 500 do
    if not Same(Model.Ask([I, 0, 0]), [I + 0.5, -1]) then
      Inc(Wrong);
end;

function ErrorOfOpening(const FileName: string): string;
begin
  Result := '';
  try
    TOnnxModel.Create(FileName).Free;
  except
    on E: EOnnx do Result := E.Message;
  end;
end;

function ErrorOf(Model: TOnnxModel; const Shape: array of Int64; const Numbers: TNumbers): string;
begin
  Result := '';
  try
    Model.Run([OnnxTensor(Shape, Numbers)]);
  except
    on E: EOnnx do Result := E.Message;
  end;
end;

procedure TestNothing;
var
  Problem: string;
begin
  Check(not HasOnnx(Problem), 'there is no library');
  Check(Pos('arti bundle', Problem) > 0, 'what to do: ' + Problem);
  Check(Pos('ONNX Runtime is not there', ErrorOfOpening(Models + 'rows.onnx')) > 0, 'also with a model');
end;

procedure TestRows;
var
  Model: TOnnxModel;
  Answers: TOnnxTensors;
  Data: TBytes;
  Stream: TFileStream;
  Askers: array[0..3] of TAsker;
  I: Integer;
begin
  Model := TOnnxModel.Create(Models + 'rows.onnx', 2);
  Check((Model.InputCount = 1) and (Model.OutputCount = 2), 'inputs and outputs');
  Check((Model.Inputs[0].Name = 'rows') and (Model.Inputs[0].Kind = okSingle), 'the input');
  Check((Length(Model.Inputs[0].Shape) = 2) and (Model.Inputs[0].Shape[0] = -1) and (Model.Inputs[0].Shape[1] = 3),
    'its shape');
  Check((Model.Outputs[1].Name = 'best') and (Model.Outputs[1].Kind = okInt64), 'the second output');
  Answers := Model.Run([OnnxTensor([2, 3], [1, 2, 3, 4, 0, -1])]);
  Check(Same(Answers[0].Numbers, [-1.5, 6, 5.5, -2]), 'the scores');
  Check((Answers[0].Name = 'scores') and (Answers[0].Shape[0] = 2) and (Answers[0].Shape[1] = 2), 'their shape');
  Check(Same(Answers[1].Numbers, [1, 0]), 'the best ones');
  Check(Same(Model.Ask([1, 2, 3]), [-1.5, 6]), 'one row');
  Check(Same(Model.Ask([1, 2, 3, 4, 0, -1]), [-1.5, 6, 5.5, -2]), 'two rows');
  Check(Length(Model.Ask([])) = 0, 'no row');
  Check(Pos('do not fill [2, 3]', ErrorOf(Model, [2, 3], [1, 2])) > 0, 'too few numbers');
  Check(Pos('ONNX Runtime:', ErrorOf(Model, [1, 2], [1, 2])) > 0, 'the wrong shape');
  Check(ErrorOf(Model, [-1, 3], [1, 2, 3]) <> '', 'an open shape');
  Check(ErrorOf(Model, [High(Int64), 3], [1, 2, 3]) <> '', 'far too many');

  for I := 0 to High(Askers) do
  begin
    Askers[I] := TAsker.Create(True);
    Askers[I].Model := Model;
    Askers[I].Start;
  end;
  for I := 0 to High(Askers) do
  begin
    Askers[I].WaitFor;
    Check((Askers[I].Wrong = 0) and (Askers[I].FatalException = nil), 'several threads');
    Askers[I].Free;
  end;
  Model.Free;

  Stream := TFileStream.Create(Models + 'rows.onnx', fmOpenRead);
  SetLength(Data, Stream.Size);
  Stream.ReadBuffer(Data[0], Length(Data));
  Stream.Free;
  Model := TOnnxModel.Create(Data);
  Data := nil;
  Check(Same(Model.Ask([1, 2, 3]), [-1.5, 6]), 'from memory');
  Model.Free;
end;

procedure TestKinds;
const
  Largest: array[0..10] of Double = (1.5, 255, 127, 65535, 32767, High(Integer), 9007199254740992.0, 1, 1e300,
    High(Cardinal), 9007199254740992.0);
  Least: array[0..10] of Double = (0, 0, -128, 0, -32768, Low(Integer), -9007199254740992.0, 0, -0.1, 0, 0);
var
  Model: TOnnxModel;
  Given: array of TOnnxTensor;
  Answers: TOnnxTensors;
  Before: TFPUExceptionMask;
  I: Integer;

  function ErrorWith(Index: Integer; const Value: Double): string;
  var
    Old: TOnnxTensor;
  begin
    Result := '';
    Old := Given[Index];
    Given[Index] := OnnxTensor([2], [0, Value]);
    try
      Model.Run(Given);
    except
      on E: EOnnx do Result := E.Message;
    end;
    Given[Index] := Old;
  end;

begin
  Model := TOnnxModel.Create(Models + 'kinds.onnx');
  SetLength(Given, 11);
  for I := 0 to 10 do
  begin
    Check(Ord(Model.Inputs[I].Kind) = I + 1, Model.Inputs[I].Name);
    Given[I] := OnnxTensor([2], [Least[I], Largest[I]]);
  end;
  Before := GetExceptionMask;
  Answers := Model.Run(Given);
  Check(GetExceptionMask = Before, 'the exceptions are as before');
  for I := 0 to 10 do
    Check(Same(Answers[I].Numbers, [Least[I], Largest[I]]), Answers[I].Name);
  Check(IsInfinite(Answers[11].Numbers[0]), 'one by zero raises nothing');
  Check(Pos('256 is no Byte', ErrorWith(1, 256)) > 0, 'too large: ' + ErrorWith(1, 256));
  Check(Pos('no Integer', ErrorWith(5, 0.5)) > 0, 'a part');
  Check(Pos('no Int64', ErrorWith(6, 1e30)) > 0, 'far too large');
  Check(Pos('no Int64', ErrorWith(6, NaN)) > 0, 'not a number');
  Model.Free;
end;

procedure TestWrong;
var
  Model: TOnnxModel;
  Other: TFileStream;
begin
  Check(Pos('There is no file', ErrorOfOpening(Models + 'none.onnx')) > 0, 'no model');
  Other := TFileStream.Create(ChangeFileExt(ParamStr(0), '.txt'), fmCreate);
  Other.WriteBuffer('text', 4);
  Other.Free;
  Check(Pos('ONNX Runtime:', ErrorOfOpening(ChangeFileExt(ParamStr(0), '.txt'))) > 0, 'no model in it');
  Model := TOnnxModel.Create(Models + 'text.onnx');
  Check(Model.Inputs[0].Kind = okOther, 'a text');
  Check(Pos('takes no numbers', ErrorOf(Model, [1], [1])) > 0, 'which cannot be given');
  Model.Free;
end;

procedure TestRunner;
var
  Runner, Other: TOnnxRunner;
  Stream: TMemoryStream;
  Data: TBytes;
  Problem: string;
begin
  Runner := TOnnxRunner.Create(nil);
  Runner.Name := 'Flowers';
  Problem := '';
  try
    Runner.Open;
  except
    on E: EOnnx do Problem := E.Message;
  end;
  Check(Problem = 'Flowers has no FileName.', 'without a file');
  Runner.FileName := 'rows.onnx';
  Check(Runner.FullName = ExtractFilePath(ExpandFileName(ParamStr(0))) + 'rows.onnx', 'next to the program');
  Check(not Runner.IsOpen, 'nothing is opened before it is needed');
  Problem := '';
  try
    Runner.Ask([1, 2, 3]);
  except
    on E: EOnnx do Problem := E.Message;
  end;
  Check((Pos('There is no file', Problem) > 0) and not Runner.IsOpen, 'which is not there');
  Runner.FileName := ExpandFileName(Models + 'rows.onnx');
  Runner.Labels.Text := 'low'#10'high';
  Check(Same(Runner.Ask([1, 2, 3]), [-1.5, 6]) and Runner.IsOpen, 'the answer');
  Check((Runner.Best([1, 2, 3]) = 1) and (Runner.BestLabel([1, 2, 3]) = 'high'), 'the best answer');
  Check(Runner.BestLabel([4, 0, -1]) = 'low', 'another one');
  Check(Same(Runner.Run([OnnxTensor([1, 3], [1, 2, 3])])[1].Numbers, [1]), 'the second output');
  Check(Runner.Description = 'input rows: Single [?, 3]' + LineEnding + 'output scores: Single [?, 2]' + LineEnding +
    'output best: Int64 [?]', 'what is in the model: ' + Runner.Description);
  Runner.Labels.Delete(1);
  Check(Runner.BestLabel([1, 2, 3]) = '1', 'without a label');

  { What a form keeps }
  Runner.Threads := 2;
  Check(not Runner.IsOpen, 'other settings close the model');
  Stream := TMemoryStream.Create;
  Stream.WriteComponent(Runner);
  Stream.Position := 0;
  Other := TOnnxRunner.Create(nil);
  Stream.ReadComponent(Other);
  Check((Other.FileName = Runner.FileName) and (Other.Threads = 2) and (Other.Labels.Text = Runner.Labels.Text),
    'from a form');
  Check(Same(Other.Ask([1, 2, 3]), [-1.5, 6]), 'and it answers');
  Other.Free;
  Stream.LoadFromFile(Runner.FileName);
  Stream.Position := 0;
  SetLength(Data, Stream.Size);
  Stream.ReadBuffer(Data[0], Length(Data));
  Stream.Free;
  Runner.FileName := '';
  Runner.OpenData(Data);
  Check(Runner.Best([1, 2, 3]) = 1, 'a model from memory');
  Runner.Free;
end;

begin
  Models := IncludeTrailingPathDelimiter(ParamStr(1));
  if GetEnvironmentVariable(OnnxVariable) = '' then
    TestNothing
  else
  begin
    WriteLn('ONNX Runtime ', OnnxVersion);
    TestRows;
    TestKinds;
    TestWrong;
    TestRunner;
  end;
  WriteLn(Format('OnnxTests: %d of %d checks passed', [Checks - Failures, Checks]));
  if Failures > 0 then ExitCode := 1;
end.
