# 아띠 Learning
> 해 보면서 "이럴 때는 이렇게 하는 것이 좋다"를 배우는 아띠 스튜디오 컴포넌트

폼에 `TQLearner`를 놓고, 무엇을 보고 무엇을 정하는지 적고, 이벤트 두 개를 씁니다. 시뮬레이션, 게임, 재고처럼 여러 번 해 볼 수 있는 일이면 됩니다. 표나 작은 신경망으로 Q 학습을 하며, Free Pascal의 기본 유닛만 씁니다. 파이썬이나 C 라이브러리는 필요 없습니다.

다른 곳에서 학습한 ONNX 모델은 `TOnnxRunner`가 [ONNX Runtime으로 실행](#onnx-모델-실행)합니다. 이 기능을 쓰는 앱에만 라이브러리가 함께 들어갑니다.

## 설치

프로젝트 폴더에서 `arti add saaksin/arti-learning`을 실행하면 `arti.json`에 적히고 설치됩니다. 저장소를 직접 받았다면 아띠 스튜디오의 **Component > Install Packages...**에서 **Add File...**을 누르고 `packages/ArtiLearning.dpk`를 고릅니다. 팔레트의 **AI** 쪽에 `TQLearner`와 `TOnnxRunner`가 생깁니다. 코드에서만 쓰려면 `src`를 검색 경로에 더합니다.

## 사용 예

매일 저녁 남은 물건을 보고 몇 개를 주문할지 배웁니다.

```pascal
uses
  ArtiLearning.Rules, ArtiLearning.Learner;

procedure TForm1.FormCreate(Sender: TObject);
begin
  QLearner1.Inputs.Add('stock');
  QLearner1.Choices.Add('order', '0..4');
end;

procedure TForm1.QLearner1Start(Sender: TObject; Seed: Int64; var Seen: TNumbers; var IsOver: Boolean);
begin
  RandSeed := Seed;
  FStock := 0;
  FDay := 0;
  Seen := [FStock];
end;

procedure TForm1.QLearner1Step(Sender: TObject; const Action: TNumbers; var Seen: TNumbers; var Reward: Double;
  var IsOver: Boolean);
begin
  FStock := FStock + Round(Action[0]) - 2 - Random(2);
  Reward := -Abs(FStock);
  FStock := Max(0, FStock);
  Inc(FDay);
  IsOver := FDay = 10;
  Seen := [FStock];
end;

procedure TForm1.LearnButtonClick(Sender: TObject);
begin
  if QLearner1.Learn then
    ShowMessage('하나도 없으면 ' + TextOfNumbers(QLearner1.Choose([0])) + '개를 주문하세요.');
end;
```

## TQLearner

| 속성, 메서드, 이벤트 | 뜻 |
| --- | --- |
| `Inputs` | 보는 값. `Cuts`에 `1, 3, 6`처럼 새 단계가 시작되는 수를 씁니다. 비우면 먼저 아무렇게나 해 보고 알아서 나눕니다 |
| `Choices` | 정하는 값. `Values`에 `1..5`나 `0, 0.5, 1`처럼 고를 값을 씁니다 |
| `Method` | `lmTable`은 상황마다 한 칸인 표, `lmNetwork`는 신경망. [고르는 법](#표와-신경망)을 보세요 |
| `Neurons` | 신경망의 두 층에 각각 들어가는 뉴런의 수(32) |
| `Episodes`, `Trials` | 연습 횟수와, 배운 뒤 비교하는 횟수 |
| `Seed` | 같으면 같은 규칙을 배웁니다. `OnStart`가 받은 씨앗으로 같은 우연을 만들 때 그렇습니다. 신경망은 [CPU에 따라 다를 수 있습니다](#배우는-방법) |
| `Discount`, `LeastCuriosity`, `MostStates` | 다음 보상을 치는 비율(1), 연습 끝에도 아무렇게나 해 보는 비율(0.02), 상황 수의 한계(60,000) |
| `OnStart`, `OnStep` | 처음부터 시작하기, 정한 대로 하고 보상을 알려 주기. 보상은 클수록 좋습니다 |
| `OnProgress`, `Stop` | 한 번 끝날 때마다 부르는 이벤트와 그만두기. `Learn`은 끝날 때까지 돌아오지 않으므로, 화면이 있으면 여기에서 `Application.ProcessMessages`를 부르세요 |
| `Learn`, `Choose` | 배우기, 배운 대로 고르기 |
| `LearnedScore`, `Scores`, `Gain`, `GainError` | 새 연습에서의 평균 보상, 늘 똑같이 할 때의 평균, 그 차이와 95% 신뢰 구간의 반 |
| `Rule` | 배운 규칙(`TLearnedRule`). `SaveToFile`과 `LoadFromFile`로 저장하고 읽습니다 |

규칙만 읽어서 쓰는 프로그램에는 `ArtiLearning.Rules`와 `ArtiLearning.Networks`면 됩니다. 신경망으로 배운 규칙도 똑같이 읽고 씁니다.

```pascal
Rule := TLearnedRule.Create;
Rule.LoadFromFile('order.json');
Order := Round(Rule.Choose([Stock])[0]);
```

## 표와 신경망

| | 표 | 신경망 |
| --- | --- | --- |
| 알맞은 문제 | 보는 값이 두세 가지일 때 | 보는 값이 네 가지 이상이거나, 값끼리 견주어야 할 때 |
| `Cuts` | 단계로 나눕니다 | 쓰지 않습니다. 숫자를 그대로 봅니다 |
| 시간 | 거의 `OnStep`이 걸리는 만큼 | 배우는 계산이 더 걸립니다. 줄 10개에 1,000번 연습하면 20초쯤 |

줄이 여러 개일 때 어느 줄을 먼저 받을지 정하는 문제로 견준 결과입니다. 1,000번 연습한 뒤, 새 연습 200번에서 자리가 없어 놓친 평균 수이고, 씨앗 세 개의 평균입니다.

| 줄의 수 | 늘 같은 줄 | 표 | 신경망 | 가장 긴 줄(좋다고 알려진 답) |
| ---: | ---: | ---: | ---: | ---: |
| 6 | 55.1 | 1.5 | 0.4 | 0.0 |
| 10 | 37.5 | 9.8 | 3.0 | 0.0 |

## 배우는 방법

표는 처음에는 아무렇게나 해 보고 갈수록 배운 대로 합니다. 한 일을 백만 걸음까지 기억해 두고, 연습하는 사이에 열 번 되새기며 값을 고칩니다.

신경망은 32개씩 두 층이고(ReLU), 기억한 것 가운데 최근의 반에서 32걸음씩 골라 배웁니다(Adam). 값을 어림하는 신경망을 따로 천천히 따라오게 하고(double DQN), 상황의 값과 행동의 차이를 나누어 배우며(dueling), 실제로 받은 보상을 먼저 열 걸음까지, 갈수록 네 걸음까지 봅니다. 배우는 동안 신경망의 평균을 새 연습에서 여러 번 견주어 가장 나은 것을 규칙으로 남깁니다. 신경망은 연습이 많다고 꼭 더 나아지지는 않습니다. 같은 문제에 3,000번 연습했을 때도 1,000번과 비슷했습니다.

아띠 스튜디오에 들어 있는 Free Pascal로 컴파일하면 신경망이 32걸음을 한꺼번에 CPU의 벡터 명령으로 계산해 더 빨리 배웁니다. 더하는 순서가 CPU의 종류와 컴파일러에 따라 달라서, 씨앗이 같아도 다른 종류의 컴퓨터에서는 배운 규칙이 다를 수 있습니다. 배운 규칙으로 고르는 계산은 전과 같습니다.

어느 쪽이든 끝나면 연습에 쓰지 않은 실행으로 모든 "늘 똑같이 하기"와 비교합니다.

## ONNX 모델 실행

PyTorch, scikit-learn 등으로 학습해 `.onnx` 파일로 저장한 모델을 실행합니다. 폼에 `TOnnxRunner`를 놓고 `FileName`에 `flowers.onnx`, `Labels`에 꽃 이름을 한 줄에 하나씩 적습니다.

```pascal
procedure TForm1.GuessButtonClick(Sender: TObject);
begin
  ShowMessage('이 꽃은 ' + OnnxRunner1.BestLabel([5.1, 3.5, 1.4, 0.2]) + '입니다.');
end;
```

| 속성, 메서드 | 뜻 |
| --- | --- |
| `FileName` | 모델 파일. 폴더를 적지 않으면 프로그램 옆에서 찾습니다. Mac의 앱이면 `Contents/Resources`에서 먼저 찾고, 없으면 앱 옆에서 찾습니다 |
| `Labels` | 첫 번째 출력의 숫자가 각각 뜻하는 것 |
| `Threads` | 한 번 물을 때 쓸 코어의 수. 0이면 모두 씁니다 |
| `Ask`, `Run` | 숫자를 주고 답을 받기. 입력이 여러 개이면 `Run`을 씁니다 |
| `Best`, `BestLabel` | 답에서 가장 큰 숫자의 자리(0부터)와 그 이름. 한 번에 한 줄씩 묻습니다 |
| `Open`, `OpenData`, `Close`, `IsOpen` | 미리 열기, `TBytes`에서 열기, 닫기. 열지 않고 물으면 그때 엽니다. 여러 스레드에서 물으려면 먼저 `Open`을 부릅니다 |
| `Description`, `Model` | 입력과 출력의 이름, 종류, 모양을 적은 글과, 연 모델(`TOnnxModel`) |

ONNX Runtime은 따로 설치하지 않습니다. 아띠 스튜디오 0.2.2 이상에서 이 컴포넌트를 쓰는 프로그램을 빌드하면 라이브러리가 함께 들어갑니다. IDE 밖에서 컴파일했으면 `arti bundle <프로그램>`을 실행합니다. 모델 파일은 직접 프로그램 옆에 둡니다.

### 코드에서만 쓰기

폼 없이 유닛 `ArtiLearning.Onnx`만 쓸 수도 있습니다.

```pascal
uses
  ArtiLearning.Onnx;

var
  Model: TOnnxModel;
  Scores: TNumbers;
begin
  Model := TOnnxModel.Create('flowers.onnx');
  try
    Scores := Model.Ask([5.1, 3.5, 1.4, 0.2]);
  finally
    Model.Free;
  end;
end;
```

입력이 여러 개이거나 모양을 직접 정하려면 `Run`을 씁니다. 숫자는 한 줄로 이어서 적습니다.

```pascal
Answers := Model.Run([OnnxTensor([1, 3, 224, 224], Pixels), OnnxTensor([1], [0.5])]);
ShowMessage(Answers[0].Name + ': ' + FloatToStr(Answers[0].Numbers[0]));
```

| 이름 | 뜻 |
| --- | --- |
| `TOnnxModel.Create` | 파일이나 `TBytes`에서 모델을 엽니다. `Threads`는 한 번 실행할 때 쓸 코어의 수이고, 0이면 모두 씁니다 |
| `Inputs`, `Outputs` | 이름, 숫자의 종류, 모양. 아무 크기나 되는 자리는 -1입니다 |
| `Run` | 입력마다 텐서 하나를 순서대로 받고, 출력마다 하나를 돌려줍니다. 여러 스레드에서 함께 불러도 됩니다 |
| `Ask` | 입력이 하나인 모델에 숫자만 주고 첫 번째 출력을 받습니다 |
| `HasOnnx`, `OnnxVersion` | 라이브러리를 쓸 수 있는지, 그 버전 |

- 숫자는 `Double`로 주고받고, 모델이 쓰는 종류로 바꿉니다. 정수는 2^53까지 정확합니다. 정수를 받는 입력에 소수나 범위를 넘는 수를 주면 `EOnnx`가 납니다.
- 문자열, 16비트 실수, 목록은 다루지 않습니다. 그런 출력은 비어 있습니다.
- CPU로만 계산합니다.
- 라이브러리가 없어도 프로그램은 시작됩니다. 모델을 열 때 `EOnnx`가 납니다. 다른 라이브러리를 쓰려면 환경 변수 `ARTI_ONNXRUNTIME`에 파일의 전체 경로를 적습니다. ONNX Runtime 1.23 이상이어야 합니다.

| 플랫폼 | ONNX Runtime | 필요한 것 | 받는 크기 |
| --- | --- | --- | --- |
| macOS Apple Silicon | 1.32.0 | macOS 14.0 이상 | 13MB |
| macOS Intel | 1.23.2(Intel용으로 나온 마지막 버전) | macOS 13.4 이상 | 12MB |
| 리눅스 x86-64 | 1.32.0 | glibc 2.28 이상, libstdc++ | 13MB |
| 윈도우즈 x86-64 | 1.32.0 | Microsoft Visual C++ 재배포 가능 패키지(x64) | 7MB |

앱에 들어가면 35~48MB(윈도우즈 21MB)를 차지합니다. ONNX Runtime의 라이선스(MIT)와 함께 쓰인 소프트웨어의 고지도 앱에 들어갑니다.

### 라이브러리 새로 만들기

1. `scripts/pack-onnxruntime.sh`의 버전과 해시를 고치고 실행합니다. nuget.org의 공식 패키지에서 플랫폼별 압축 파일을 `build/onnxruntime`에 만들고 `arti.json`에 적을 해시를 보여 줍니다.
2. `arti.json`의 버전, 해시와 주소를 고칩니다. 주소의 태그는 `onnxruntime-1.33.0`처럼 새 이름으로 합니다.
3. `main`에 병합합니다. GitHub Actions의 **Libraries**가 파일을 다시 만들어 해시를 확인하고, 릴리스를 만들어 올립니다. 이미 올라간 파일은 바꾸지 않고 해시만 확인합니다.
4. **Libraries**가 끝난 뒤 패키지의 새 버전 태그를 올립니다.

## 시험

```sh
tests/run.sh
```

ONNX는 `scripts/pack-onnxruntime.sh`가 만든 라이브러리나 `ARTI_ONNXRUNTIME`이 가리키는 라이브러리로 시험합니다. 없으면 그 부분을 건너뜁니다.

## 라이선스

[MIT](LICENSE). ONNX Runtime은 Microsoft의 것이고 역시 MIT입니다.
