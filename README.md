# 아띠 Learning
> 해 보면서 "이럴 때는 이렇게 하는 것이 좋다"를 배우는 아띠 스튜디오 컴포넌트

폼에 `TQLearner`를 놓고, 무엇을 보고 무엇을 정하는지 적고, 이벤트 두 개를 씁니다. 시뮬레이션, 게임, 재고처럼 여러 번 해 볼 수 있는 일이면 됩니다. Q 학습을 하며 Free Pascal의 기본 유닛만 씁니다. 신경망은 없습니다.

## 설치

프로젝트 폴더에서 `arti add saaksin/arti-learning`을 실행하면 `arti.json`에 적히고 설치됩니다. 저장소를 직접 받았다면 아띠 스튜디오의 **Component > Install Packages...**에서 **Add File...**을 누르고 `packages/ArtiLearning.dpk`를 고릅니다. 팔레트의 **AI** 쪽에 `TQLearner`가 생깁니다. 코드에서만 쓰려면 `src`를 검색 경로에 더합니다.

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
| `Episodes`, `Trials` | 연습 횟수와, 배운 뒤 비교하는 횟수 |
| `Seed` | 같으면 같은 규칙을 배웁니다. `OnStart`가 받은 씨앗으로 같은 우연을 만들 때 그렇습니다 |
| `Discount`, `LeastCuriosity`, `MostStates` | 다음 보상을 치는 비율(1), 연습 끝에도 아무렇게나 해 보는 비율(0.02), 상황 수의 한계(60,000) |
| `OnStart`, `OnStep` | 처음부터 시작하기, 정한 대로 하고 보상을 알려 주기. 보상은 클수록 좋습니다 |
| `OnProgress`, `Stop` | 한 번 끝날 때마다 부르는 이벤트와 그만두기. `Learn`은 끝날 때까지 돌아오지 않으므로, 화면이 있으면 여기에서 `Application.ProcessMessages`를 부르세요 |
| `Learn`, `Choose` | 배우기, 배운 대로 고르기 |
| `LearnedScore`, `Scores`, `Gain`, `GainError` | 새 연습에서의 평균 보상, 늘 똑같이 할 때의 평균, 그 차이와 95% 신뢰 구간의 반 |
| `Rule` | 배운 규칙(`TLearnedRule`). `SaveToFile`과 `LoadFromFile`로 저장하고 읽습니다 |

규칙만 읽어서 쓰는 프로그램에는 `ArtiLearning.Rules` 하나면 됩니다.

```pascal
Rule := TLearnedRule.Create;
Rule.LoadFromFile('order.json');
Order := Round(Rule.Choose([Stock])[0]);
```

## 배우는 방법

처음에는 아무렇게나 해 보고 갈수록 배운 대로 합니다. 한 일을 백만 걸음까지 기억해 두고, 연습하는 사이에 열 번 되새기며 값을 고칩니다. 끝나면 연습에 쓰지 않은 실행으로 모든 "늘 똑같이 하기"와 비교합니다.

## 시험

```sh
tests/run.sh
```

## 라이선스

[MIT](LICENSE)
