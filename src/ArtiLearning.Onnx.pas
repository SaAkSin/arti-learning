{ Runs models in the ONNX format, which other programs have trained, with ONNX Runtime on the processor. arti and Arti
  Studio put its library into a program that uses this unit. It is opened with the first model, so a program without the
  library starts, and only the models do not work. }
unit ArtiLearning.Onnx;

{$mode delphi}{$H+}

interface

uses
  SysUtils, ArtiLearning.Networks;

type
  { Something is wrong with the model, with what it was given, or with the library }
  EOnnx = class(Exception);

  TNumbers = ArtiLearning.Networks.TNumbers;
  TOnnxShape = array of Int64;

  { What the model works with. okOther stands for texts and all else that this unit does not know. }
  TOnnxKind = (okOther, okSingle, okByte, okShortInt, okWord, okSmallInt, okInteger, okInt64, okBoolean, okDouble,
    okCardinal, okQWord);

  { An input or an output of a model. A size in the shape is -1 when it may be any. }
  TOnnxPlace = record
    Name: string;
    Kind: TOnnxKind;
    Shape: TOnnxShape;
  end;

  { Numbers in rows and columns: with the shape [2, 3] these are two rows of three, one after the other. They become what
    the model works with. Whole numbers are exact up to 2^53. }
  TOnnxTensor = record
    { Only for outputs. The inputs go in their order. }
    Name: string;
    Shape: TOnnxShape;
    Numbers: TNumbers;
  end;
  TOnnxTensors = array of TOnnxTensor;

  { A model. More than one thread may call Run at the same time. }
  TOnnxModel = class
  private
    FSession: Pointer;
    FInputs, FOutputs: array of TOnnxPlace;
    procedure Open(const FileName: string; Data: Pointer; Size: NativeUInt; Threads: Integer);
    function PlaceAt(Index: Integer; IsInput: Boolean): TOnnxPlace;
    function GetInput(Index: Integer): TOnnxPlace;
    function GetOutput(Index: Integer): TOnnxPlace;
    function GetInputCount: Integer;
    function GetOutputCount: Integer;
  public
    { Threads is how many cores one Run may use. 0 takes all. }
    constructor Create(const FileName: string; Threads: Integer = 0); overload;
    { From the content of a file }
    constructor Create(const Data: TBytes; Threads: Integer = 0); overload;
    destructor Destroy; override;
    { A tensor for every input, in their order. Returns one for every output. }
    function Run(const Inputs: array of TOnnxTensor): TOnnxTensors;
    { For a model with one input, whose first output matters. The size that may be any comes from how many numbers
      there are. }
    function Ask(const Numbers: TNumbers): TNumbers;
    property InputCount: Integer read GetInputCount;
    property OutputCount: Integer read GetOutputCount;
    property Inputs[Index: Integer]: TOnnxPlace read GetInput;
    property Outputs[Index: Integer]: TOnnxPlace read GetOutput;
  end;

const
  { A variable with the full name of another library to use }
  OnnxVariable = 'ARTI_ONNXRUNTIME';

function OnnxTensor(const Shape: array of Int64; const Numbers: TNumbers): TOnnxTensor;
{ The version of the library. Raises EOnnx when there is none. }
function OnnxVersion: string;
{ False when there is no library that works, and Problem says why }
function HasOnnx(out Problem: string): Boolean;

implementation

uses
  Math, dynlibs, SyncObjs;

const
  { The version of the interface. A newer library also has it. }
  ApiVersion = 23;
  {$if defined(DARWIN)}
  LibraryName = 'libonnxruntime.dylib';
  {$elseif defined(MSWINDOWS)}
  LibraryName = 'onnxruntime.dll';
  {$else}
  LibraryName = 'libonnxruntime.so';
  {$endif}
  { The places of the functions in OrtApi, from onnxruntime_c_api.h. They never change. }
  fnGetErrorMessage = 2;
  fnCreateEnv = 3;
  fnDisableTelemetryEvents = 6;
  fnCreateSession = 7;
  fnCreateSessionFromArray = 8;
  fnRun = 9;
  fnCreateSessionOptions = 10;
  fnSetIntraOpNumThreads = 24;
  fnSessionGetInputCount = 30;
  fnSessionGetOutputCount = 31;
  fnSessionGetInputTypeInfo = 33;
  fnSessionGetOutputTypeInfo = 34;
  fnSessionGetInputName = 36;
  fnSessionGetOutputName = 37;
  fnCreateTensorWithData = 49;
  fnIsTensor = 50;
  fnGetTensorMutableData = 51;
  fnCastTypeInfoToTensorInfo = 55;
  fnGetTensorElementType = 60;
  fnGetDimensionsCount = 61;
  fnGetDimensions = 62;
  fnGetTensorTypeAndShape = 65;
  fnCreateCpuMemoryInfo = 69;
  fnAllocatorFree = 76;
  fnGetAllocatorWithDefaultOptions = 78;
  fnReleaseStatus = 93;
  fnReleaseSession = 95;
  fnReleaseValue = 96;
  fnReleaseTypeInfo = 98;
  fnReleaseTensorTypeAndShapeInfo = 99;
  fnReleaseSessionOptions = 100;

  { ONNXTensorElementDataType, by its number }
  KindOfElement: array[0..13] of TOnnxKind = (okOther, okSingle, okByte, okShortInt, okWord, okSmallInt, okInteger,
    okInt64, okOther, okBoolean, okOther, okDouble, okCardinal, okQWord);
  ElementOfKind: array[TOnnxKind] of Integer = (0, 1, 2, 3, 4, 5, 6, 7, 9, 11, 12, 13);
  SizeOfKind: array[TOnnxKind] of Integer = (0, 4, 1, 1, 2, 2, 4, 8, 1, 8, 4, 8);
  KindNames: array[TOnnxKind] of string = ('', 'Single', 'Byte', 'ShortInt', 'Word', 'SmallInt', 'Integer', 'Int64',
    'Boolean', 'Double', 'Cardinal', 'QWord');

type
  {$ifdef MSWINDOWS}
  TPathChar = WideChar;
  PPathChar = PWideChar;
  {$else}
  TPathChar = AnsiChar;
  PPathChar = PAnsiChar;
  {$endif}
  TFunctions = array[0..100] of Pointer;
  PFunctions = ^TFunctions;
  PApiBase = ^TApiBase;
  TApiBase = record
    GetApi: function(Version: Cardinal): PFunctions; cdecl;
    GetVersionString: function: PAnsiChar; cdecl;
  end;
  TGetBase = function: PApiBase; cdecl;
  { Most functions return a status, which is nil when all is well. }
  TCreateEnv = function(Level: Integer; Name: PAnsiChar; out Env: Pointer): Pointer; cdecl;
  TCreateSession = function(Env: Pointer; FileName: PPathChar; Options: Pointer; out Session: Pointer): Pointer; cdecl;
  TCreateSessionFromArray = function(Env, Data: Pointer; Size: NativeUInt; Options: Pointer;
    out Session: Pointer): Pointer; cdecl;
  TRun = function(Session, Options: Pointer; InputNames: PPAnsiChar; Inputs: PPointer; InputCount: NativeUInt;
    OutputNames: PPAnsiChar; OutputCount: NativeUInt; Outputs: PPointer): Pointer; cdecl;
  { What makes or gives one thing }
  TGet = function(out Value: Pointer): Pointer; cdecl;
  TGetOf = function(Source: Pointer; out Value: Pointer): Pointer; cdecl;
  TGetInteger = function(Source: Pointer; out Value: Integer): Pointer; cdecl;
  TGetSize = function(Source: Pointer; out Value: NativeUInt): Pointer; cdecl;
  TGetAt = function(Source: Pointer; Index: NativeUInt; out Value: Pointer): Pointer; cdecl;
  TGetName = function(Source: Pointer; Index: NativeUInt; Allocator: Pointer; out Value: PAnsiChar): Pointer; cdecl;
  TGetDimensions = function(Source: Pointer; Values: PInt64; Count: NativeUInt): Pointer; cdecl;
  TSetInteger = function(Target: Pointer; Value: Integer): Pointer; cdecl;
  TDo = function(Target: Pointer): Pointer; cdecl;
  TFree = function(Allocator, Value: Pointer): Pointer; cdecl;
  TCreateMemoryInfo = function(Allocator, Memory: Integer; out Value: Pointer): Pointer; cdecl;
  TCreateTensor = function(Memory, Data: Pointer; Size: NativeUInt; Shape: PInt64; Rank: NativeUInt;
    Element: Integer; out Value: Pointer): Pointer; cdecl;
  TText = function(Status: Pointer): PAnsiChar; cdecl;
  TRelease = procedure(Value: Pointer); cdecl;

var
  Lock: TCriticalSection;
  { nil until the library is open. It stays open until the program ends, because its threads may still be there. }
  Api: PFunctions = nil;
  Version: string;
  Environment, Memory, Allocator: Pointer;

{ The library calculates with infinity and with what is no number, which raises exceptions in Pascal. Its threads take
  this setting from the one that starts them. }
function MaskAll: TFPUExceptionMask;
begin
  Result := GetExceptionMask;
  SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow, exUnderflow, exPrecision]);
end;

procedure Check(Status: Pointer);
var
  Text: string;
begin
  if Status = nil then Exit;
  Text := TText(Api[fnGetErrorMessage])(Status);
  TRelease(Api[fnReleaseStatus])(Status);
  raise EOnnx.Create('ONNX Runtime: ' + Trim(Text));
end;

procedure Release(Number: Integer; Value: Pointer);
begin
  if Value <> nil then
    TRelease(Api[Number])(Value);
end;

{ The library in the bundle of a Mac, or next to the program }
function FindLibrary: string;
var
  Dir: string;
begin
  Result := GetEnvironmentVariable(OnnxVariable);
  if Result <> '' then Exit;
  Dir := ExtractFilePath(ExpandFileName(ParamStr(0)));
  {$ifdef DARWIN}
  Result := ExpandFileName(Dir + '../Frameworks/' + LibraryName);
  if FileExists(Result) then Exit;
  {$endif}
  Result := Dir + LibraryName;
end;

procedure LoadApi;
var
  FileName, Hint: string;
  Handle: TLibHandle;
  GetBase: TGetBase;
  Base: PApiBase;
  Functions: PFunctions;
  Mask: TFPUExceptionMask;
begin
  Lock.Enter;
  Mask := MaskAll;
  try
    if Api <> nil then Exit;
    FileName := FindLibrary;
    if not FileExists(FileName) then
      raise EOnnx.CreateFmt('ONNX Runtime is not there: %s. Arti Studio puts it next to the program when it builds it, and ' +
        'so does "arti bundle <program>".', [FileName]);
    {$ifdef MSWINDOWS}
    Handle := LoadLibrary(UTF8Decode(FileName));
    Hint := ' It needs the Microsoft Visual C++ Redistributable (x64).';
    {$else}
    Handle := LoadLibrary(FileName);
    Hint := '';
    {$endif}
    if Handle = NilHandle then
      raise EOnnx.CreateFmt('%s cannot be opened: %s.%s', [FileName, GetLoadErrorStr, Hint]);
    Functions := nil;
    @GetBase := GetProcAddress(Handle, 'OrtGetApiBase');
    if Assigned(GetBase) then
    begin
      Base := GetBase();
      Functions := Base.GetApi(ApiVersion);
    end;
    if Functions = nil then
    begin
      UnloadLibrary(Handle);
      raise EOnnx.CreateFmt('%s is older than ONNX Runtime 1.%d, or something else.', [FileName, ApiVersion]);
    end;
    Version := Base.GetVersionString();
    { Check needs it. }
    Api := Functions;
    try
      { Only errors }
      Check(TCreateEnv(Api[fnCreateEnv])(3, 'ArtiLearning', Environment));
      { The Windows version would send how it is used to Microsoft. }
      Check(TDo(Api[fnDisableTelemetryEvents])(Environment));
      { The allocator with an arena, and the usual memory }
      Check(TCreateMemoryInfo(Api[fnCreateCpuMemoryInfo])(1, 0, Memory));
      Check(TGet(Api[fnGetAllocatorWithDefaultOptions])(Allocator));
    except
      Api := nil;
      raise;
    end;
  finally
    SetExceptionMask(Mask);
    Lock.Leave;
  end;
end;

function OnnxVersion: string;
begin
  LoadApi;
  Result := Version;
end;

function HasOnnx(out Problem: string): Boolean;
begin
  Problem := '';
  try
    LoadApi;
  except
    on E: EOnnx do
      Problem := E.Message;
  end;
  Result := Problem = '';
end;

function OnnxTensor(const Shape: array of Int64; const Numbers: TNumbers): TOnnxTensor;
var
  I: Integer;
begin
  Result.Name := '';
  SetLength(Result.Shape, Length(Shape));
  for I := 0 to High(Shape) do
    Result.Shape[I] := Shape[I];
  Result.Numbers := Numbers;
end;

function TextOfShape(const Shape: TOnnxShape): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(Shape) do
  begin
    if I > 0 then
      Result := Result + ', ';
    if Shape[I] < 0 then
      Result := Result + '?'
    else
      Result := Result + IntToStr(Shape[I]);
  end;
  Result := '[' + Result + ']';
end;

{ How many numbers there are. Raises EOnnx when that cannot be }
function CountOf(const Shape: TOnnxShape): Int64;
var
  Size: Int64;
begin
  Result := 1;
  for Size in Shape do
  begin
    if (Size < 0) or (Size > 0) and (Result > MaxInt div Size) then
      raise EOnnx.CreateFmt('%s is no shape for numbers.', [TextOfShape(Shape)]);
    Result := Result * Size;
  end;
end;

procedure ReadInfo(Info: Pointer; out Kind: TOnnxKind; out Shape: TOnnxShape);
var
  Element: Integer;
  Rank: NativeUInt;
begin
  Check(TGetInteger(Api[fnGetTensorElementType])(Info, Element));
  Kind := okOther;
  if (Element >= 0) and (Element <= High(KindOfElement)) then
    Kind := KindOfElement[Element];
  Check(TGetSize(Api[fnGetDimensionsCount])(Info, Rank));
  Shape := nil;
  SetLength(Shape, Rank);
  if Rank > 0 then
    Check(TGetDimensions(Api[fnGetDimensions])(Info, @Shape[0], Rank));
end;

{ The numbers as the model wants them }
function BytesOf(const Tensor: TOnnxTensor; const Place: TOnnxPlace): TBytes;
var
  I: Integer;
  P: PByte;
  Value: Double;

  function Whole(const Least, Most: Double): Int64;
  begin
    { This is also False for what is no number. }
    if not ((Value >= Least) and (Value <= Most)) or (Frac(Value) <> 0) then
      raise EOnnx.CreateFmt('%s: %g is no %s.', [Place.Name, Value, KindNames[Place.Kind]]);
    Result := Trunc(Value);
  end;

const
  { Beyond this, not every whole number is a Double. }
  Exact = 9007199254740992.0;
begin
  Result := nil;
  { One more, because there has to be an address also without numbers }
  SetLength(Result, Length(Tensor.Numbers) * SizeOfKind[Place.Kind] + 1);
  P := @Result[0];
  for I := 0 to High(Tensor.Numbers) do
  begin
    Value := Tensor.Numbers[I];
    case Place.Kind of
      okSingle: PSingle(P)^ := Value;
      okDouble: PDouble(P)^ := Value;
      okByte: P^ := Whole(0, 255);
      okShortInt: PShortInt(P)^ := Whole(-128, 127);
      okWord: PWord(P)^ := Whole(0, 65535);
      okSmallInt: PSmallInt(P)^ := Whole(-32768, 32767);
      okInteger: PInteger(P)^ := Whole(Low(Integer), High(Integer));
      okCardinal: PCardinal(P)^ := Whole(0, High(Cardinal));
      okInt64: PInt64(P)^ := Whole(-Exact, Exact);
      okQWord: PQWord(P)^ := Whole(0, Exact);
      okBoolean: P^ := Ord(Value <> 0);
    end;
    Inc(P, SizeOfKind[Place.Kind]);
  end;
end;

function NumbersAt(P: PByte; Kind: TOnnxKind; Count: Integer): TNumbers;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Count);
  for I := 0 to Count - 1 do
  begin
    case Kind of
      okSingle: Result[I] := PSingle(P)^;
      okDouble: Result[I] := PDouble(P)^;
      okByte, okBoolean: Result[I] := P^;
      okShortInt: Result[I] := PShortInt(P)^;
      okWord: Result[I] := PWord(P)^;
      okSmallInt: Result[I] := PSmallInt(P)^;
      okInteger: Result[I] := PInteger(P)^;
      okCardinal: Result[I] := PCardinal(P)^;
      okInt64: Result[I] := PInt64(P)^;
      okQWord: Result[I] := PQWord(P)^;
    end;
    Inc(P, SizeOfKind[Kind]);
  end;
end;

{ TOnnxModel }

constructor TOnnxModel.Create(const FileName: string; Threads: Integer);
begin
  inherited Create;
  if not FileExists(FileName) then
    raise EOnnx.CreateFmt('There is no file %s.', [FileName]);
  Open(FileName, nil, 0, Threads);
end;

constructor TOnnxModel.Create(const Data: TBytes; Threads: Integer);
begin
  inherited Create;
  if Data = nil then
    raise EOnnx.Create('The model is empty.');
  Open('', @Data[0], Length(Data), Threads);
end;

destructor TOnnxModel.Destroy;
begin
  Release(fnReleaseSession, FSession);
  inherited Destroy;
end;

procedure TOnnxModel.Open(const FileName: string; Data: Pointer; Size: NativeUInt; Threads: Integer);
var
  Options: Pointer;
  Count: NativeUInt;
  I: Integer;
  Mask: TFPUExceptionMask;
  {$ifdef MSWINDOWS}
  Path: UnicodeString;
  {$else}
  Path: string;
  {$endif}
begin
  LoadApi;
  Options := nil;
  Mask := MaskAll;
  try
    Check(TGet(Api[fnCreateSessionOptions])(Options));
    if Threads > 0 then
      Check(TSetInteger(Api[fnSetIntraOpNumThreads])(Options, Threads));
    if Data <> nil then
      Check(TCreateSessionFromArray(Api[fnCreateSessionFromArray])(Environment, Data, Size, Options, FSession))
    else
    begin
      {$ifdef MSWINDOWS}
      Path := UTF8Decode(FileName);
      {$else}
      Path := FileName;
      {$endif}
      Check(TCreateSession(Api[fnCreateSession])(Environment, PPathChar(Path), Options, FSession));
    end;
    Check(TGetSize(Api[fnSessionGetInputCount])(FSession, Count));
    SetLength(FInputs, Count);
    for I := 0 to High(FInputs) do
      FInputs[I] := PlaceAt(I, True);
    Check(TGetSize(Api[fnSessionGetOutputCount])(FSession, Count));
    SetLength(FOutputs, Count);
    for I := 0 to High(FOutputs) do
      FOutputs[I] := PlaceAt(I, False);
  finally
    Release(fnReleaseSessionOptions, Options);
    SetExceptionMask(Mask);
  end;
end;

function TOnnxModel.PlaceAt(Index: Integer; IsInput: Boolean): TOnnxPlace;
var
  Text: PAnsiChar;
  Info, Tensor: Pointer;
begin
  Result := Default(TOnnxPlace);
  if IsInput then
    Check(TGetName(Api[fnSessionGetInputName])(FSession, Index, Allocator, Text))
  else
    Check(TGetName(Api[fnSessionGetOutputName])(FSession, Index, Allocator, Text));
  Result.Name := Text;
  Check(TFree(Api[fnAllocatorFree])(Allocator, Text));
  if IsInput then
    Check(TGetAt(Api[fnSessionGetInputTypeInfo])(FSession, Index, Info))
  else
    Check(TGetAt(Api[fnSessionGetOutputTypeInfo])(FSession, Index, Info));
  try
    { It belongs to Info, and is nil for a list or a map. }
    Check(TGetOf(Api[fnCastTypeInfoToTensorInfo])(Info, Tensor));
    if Tensor <> nil then
      ReadInfo(Tensor, Result.Kind, Result.Shape);
  finally
    Release(fnReleaseTypeInfo, Info);
  end;
end;

function TOnnxModel.GetInput(Index: Integer): TOnnxPlace;
begin
  if (Index < 0) or (Index > High(FInputs)) then
    raise EOnnx.CreateFmt('The model has no input %d.', [Index]);
  Result := FInputs[Index];
  { A copy, which the caller may change }
  Result.Shape := Copy(Result.Shape);
end;

function TOnnxModel.GetOutput(Index: Integer): TOnnxPlace;
begin
  if (Index < 0) or (Index > High(FOutputs)) then
    raise EOnnx.CreateFmt('The model has no output %d.', [Index]);
  Result := FOutputs[Index];
  Result.Shape := Copy(Result.Shape);
end;

function TOnnxModel.GetInputCount: Integer;
begin
  Result := Length(FInputs);
end;

function TOnnxModel.GetOutputCount: Integer;
begin
  Result := Length(FOutputs);
end;

function TOnnxModel.Run(const Inputs: array of TOnnxTensor): TOnnxTensors;
var
  Data: array of TBytes;
  InputNames, OutputNames: array of PAnsiChar;
  Given, Made: array of Pointer;
  Info, Values, Shape: Pointer;
  Kind: TOnnxKind;
  I, IsTensor: Integer;
  Mask: TFPUExceptionMask;
begin
  if Length(Inputs) <> Length(FInputs) then
    raise EOnnx.CreateFmt('The model has %d inputs, and not %d.', [Length(FInputs), Length(Inputs)]);
  Result := nil;
  Data := nil;
  InputNames := nil;
  OutputNames := nil;
  Given := nil;
  Made := nil;
  SetLength(Data, Length(FInputs));
  { One more, because there has to be an address also without inputs }
  SetLength(InputNames, Length(FInputs) + 1);
  SetLength(Given, Length(FInputs) + 1);
  SetLength(OutputNames, Length(FOutputs) + 1);
  SetLength(Made, Length(FOutputs) + 1);
  Mask := MaskAll;
  try
    for I := 0 to High(FInputs) do
    begin
      if FInputs[I].Kind = okOther then
        raise EOnnx.CreateFmt('The input %s takes no numbers.', [FInputs[I].Name]);
      if CountOf(Inputs[I].Shape) <> Length(Inputs[I].Numbers) then
        raise EOnnx.CreateFmt('%s: %d numbers do not fill %s.', [FInputs[I].Name, Length(Inputs[I].Numbers),
          TextOfShape(Inputs[I].Shape)]);
      Data[I] := BytesOf(Inputs[I], FInputs[I]);
      InputNames[I] := PAnsiChar(FInputs[I].Name);
      Shape := nil;
      if Length(Inputs[I].Shape) > 0 then
        Shape := @Inputs[I].Shape[0];
      Check(TCreateTensor(Api[fnCreateTensorWithData])(Memory, @Data[I][0], Length(Data[I]) - 1, Shape,
        Length(Inputs[I].Shape), ElementOfKind[FInputs[I].Kind], Given[I]));
    end;
    for I := 0 to High(FOutputs) do
      OutputNames[I] := PAnsiChar(FOutputs[I].Name);
    Check(TRun(Api[fnRun])(FSession, nil, @InputNames[0], @Given[0], Length(FInputs), @OutputNames[0],
      Length(FOutputs), @Made[0]));
    SetLength(Result, Length(FOutputs));
    for I := 0 to High(FOutputs) do
    begin
      Result[I].Name := FOutputs[I].Name;
      Check(TGetInteger(Api[fnIsTensor])(Made[I], IsTensor));
      Kind := okOther;
      if IsTensor <> 0 then
      begin
        Check(TGetOf(Api[fnGetTensorTypeAndShape])(Made[I], Info));
        try
          ReadInfo(Info, Kind, Result[I].Shape);
        finally
          Release(fnReleaseTensorTypeAndShapeInfo, Info);
        end;
      end;
      { Others stay empty: many models have more than what one needs. }
      if Kind = okOther then
      begin
        Result[I].Shape := nil;
        Continue;
      end;
      Check(TGetOf(Api[fnGetTensorMutableData])(Made[I], Values));
      Result[I].Numbers := NumbersAt(Values, Kind, CountOf(Result[I].Shape));
    end;
  finally
    for I := 0 to High(Given) do
      Release(fnReleaseValue, Given[I]);
    for I := 0 to High(Made) do
      Release(fnReleaseValue, Made[I]);
    SetExceptionMask(Mask);
  end;
end;

function TOnnxModel.Ask(const Numbers: TNumbers): TNumbers;
var
  Shape: TOnnxShape;
  Free, I: Integer;
  Known: Int64;
  Answers: TOnnxTensors;
begin
  if Length(FInputs) <> 1 then
    raise EOnnx.CreateFmt('The model has %d inputs. Use Run.', [Length(FInputs)]);
  if (Length(FOutputs) = 0) or (FOutputs[0].Kind = okOther) then
    raise EOnnx.Create('The first output of the model is no tensor of numbers.');
  Shape := Copy(FInputs[0].Shape);
  Free := -1;
  Known := 1;
  for I := 0 to High(Shape) do
    if Shape[I] >= 0 then
      Known := Known * Shape[I]
    else if Free < 0 then
      Free := I
    else
      raise EOnnx.CreateFmt('More than one size of the input %s %s may be any. Use Run.', [FInputs[0].Name,
        TextOfShape(Shape)]);
  if (Free >= 0) and (Known > 0) then
    Shape[Free] := Length(Numbers) div Known;
  Answers := Run([OnnxTensor(Shape, Numbers)]);
  Result := Answers[0].Numbers;
end;

initialization
  Lock := TCriticalSection.Create;

finalization
  Lock.Free;
end.
