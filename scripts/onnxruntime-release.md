arti-learning의 `ArtiLearning.Onnx`가 앱에 함께 넣는 ONNX Runtime입니다. 패키지의 버전이 아니라 라이브러리 파일을 보관하는 릴리스입니다. 아띠 스튜디오와 `arti`가 필요한 파일을 자동으로 받으므로 직접 내려받지 않아도 됩니다.

| 파일 | 플랫폼 | ONNX Runtime | 필요한 것 |
| --- | --- | --- | --- |
| `macos-arm64.tar.gz` | macOS Apple Silicon | 1.32.0 | macOS 14.0 이상 |
| `macos-x64.tar.gz` | macOS Intel | 1.23.2 | macOS 13.4 이상 |
| `linux64.tar.gz` | 리눅스 x86-64 | 1.32.0 | glibc 2.28 이상, libstdc++ |
| `win64.tar.gz` | 윈도우즈 x86-64 | 1.32.0 | Microsoft Visual C++ 재배포 가능 패키지(x64) |

Intel Mac은 공식 파일이 있는 마지막 버전인 1.23.2를 씁니다.

- **출처:** nuget.org의 공식 패키지 `Microsoft.ML.OnnxRuntime`에서 라이브러리를 고치지 않고 꺼내 `scripts/pack-onnxruntime.sh`로 묶었습니다.
- **라이선스:** ONNX Runtime은 Microsoft의 소프트웨어이고 MIT 라이선스입니다. 압축 파일마다 `LICENSE`와 `ThirdPartyNotices.txt`가 들어 있습니다.
- **주의:** `arti.json`이 이 릴리스의 주소와 해시를 가리킵니다. 파일을 바꾸거나 지우지 마세요. 새 버전은 새 릴리스에 올립니다.
