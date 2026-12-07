# Agent Control Plane

[English](README.md) | 한국어

> Stop operating agents. Start directing work.

macOS 기반의 개인용 에이전트 관제 시스템. 키보드 중심의 개발 환경을 명령, 음성, 포인터, 의사결정 중심의 업무 환경으로 전환한다.

**Status:** Design / pre-MVP · 실제 하드웨어 및 SDK 연동 검증 전

## 범위 원칙 — 실행 환경을 대체하지 않는다

이 프로젝트는 인간과 에이전트 사이의 업무 인터페이스다. Paseo/Orca의 에이전트 실행, 세션, 워크트리, 모델/하네스 설정, 터미널, 코드/Diff, 기존 원격 접속 기능을 재사용한다. 자체 구현하지 않고 얇은 어댑터와 기존 화면 링크를 활용한다. 업무 상태와 런타임 참조만 관리한다.

우리의 책임은 업무 수집, 음성 의도, 물리 입력, 포인터 맥락, 위임 정책, 의사결정 대기열이다.

### 확장 및 UI

필요한 시점에 TaskSource, ExecutionProvider, ContextProvider, ControlSurface 인터페이스를 정의한다. MCP/Webhook/Polling은 업무 수집 후보이며 커넥터 Manifest와 설정 GUI는 후순위다. A2UI는 동적 판단 카드와 결과 보고서의 후보로 검증한다. 정책 및 승인 검증은 UI와 독립적으로 코어에서 처리한다. 설정과 탐색은 고정 UI로 유지한다.

### 기능 추가 기준

기존 런타임이 제공하는지, 인간의 개입을 줄이는지, 런타임 교체 후에도 필요한지, 판단에 집중하도록 돕는지 확인한다. 기존 기능은 재사용하고 목적에 맞지 않는 기능은 제외하거나 보류한다.

### MVP 우선순위

- P0: Tartarus 입력/RGB, 음성, 포인터 맥락, Paseo 업무 위임.
- P1: Decision Inbox, A2UI 실현 가능성 검증.
- P2: 범용 MCP 업무 수집 및 커넥터 설정 GUI.
- 보류: 모바일 앱, 자체 원격 연결 인프라, 커넥터 마켓플레이스. Tailscale은 추후 사설 연결 후보.
- 제외: 자체 에이전트 런타임, IDE, 세션/워크트리 관리자, 터미널.

성공 지표는 에이전트 수가 아니라 인간의 개입 횟수, 업무 투입 시간, 판단 소요 시간, 안전하게 위임 가능한 업무 비율이다.

## 1. Vision

AI가 구현을 담당하는 시대에 인간의 역할은 모든 코드를 작성하거나 모든 세션을 감시하는 것이 아니라, 무엇을 해야 하는지, 무엇을 하지 말아야 하는지, 어떤 결과를 받아들일지를 결정하는 것이다.

이 프로젝트는 IDE나 새로운 코딩 에이전트를 만들지 않는다. 기존 에이전트 실행 환경을 재사용하고, 인간과 에이전트 사이의 인터페이스를 개선한다. 개발뿐 아니라 제품 기획, 리서치, 업무 관리에도 적용할 수 있는 개인 관제 시스템을 지향한다.

### Goals

- Pull → Push: 판단할 일이 사용자에게 도착한다.
- Session → Task: 세션보다 업무와 결과를 중심으로 관리한다.
- Code → Specification: OpenSpec과 검증 기준을 중심으로 위임한다.
- Human by Exception: 정상적인 실행은 자동화하고 중요한 판단과 예외는 사람에게 전달한다.
- Model agnostic: 모델과 실행 엔진의 변경이 입력 환경을 깨뜨리지 않는다.
- Reproducible workstation: Git과 설치 스크립트로 다른 Mac에서 환경을 복원한다.
- Keyboard-light: 일반 키보드 사용을 점진적으로 줄인다. 초기 실험 목표는 업무 시간의 80% 이상을 일반 키보드 없이 처리하는 것이다.

### Non-goals

새로운 IDE, 모델, 범용 에이전트 런타임, 프로젝트 관리 서비스, 자체 모바일 앱을 처음부터 개발하지 않는다. 초기에는 macOS만 지원하며, Windows/Linux 지원은 요구가 생길 때 검토한다. 자동 승인이나 테스트 통과를 모든 위험에 대한 안전 보증으로 간주하지 않는다.

## 2. User experience

왼손은 행동, 오른손은 대상, 음성은 의도를 전달한다. 화면은 결과와 판단에 집중한다.

| Interface | Role |
|---|---|
| Razer Tartarus V2 | 명령, 레이어, 편집, 음성 트리거, RGB 피드백 |
| Mouse / trackpad | 대상 지정 및 탐색 |
| Typeless | 한국어 자연어 입력 |
| Paseo | 에이전트 실행 및 세션 관리 |
| iPad / web | 보조 관제 화면 후보 |
| Mac keyboard | 정밀 입력 및 장애 복구용 fallback |

예: 브라우저에서 결제 버튼을 가리킨 후 음성 트리거를 누르고 “이 버튼이 비활성화되는 원인을 확인하고 수정 명세를 만들어 줘”라고 말한다. 시스템은 명시적으로 요청된 화면 맥락을 수집하고 해당 프로젝트에 업무를 전달한다. 에이전트가 명세를 작성하면 사용자는 판단 대기열에서 승인하거나 수정 지시한다. 승인된 범위 내에서 구현 및 검증을 수행하고 결과를 제출한다.

## 3. Architecture

```mermaid
flowchart TD
  K[Tartarus V2] --> H[macOS adapter / Hammerspoon]
  M[Mouse] --> C[Context collector]
  V[Typeless] --> I[Intent input]
  H --> A[Control interface / CLI]
  H --> C
  C --> A
  I --> A
  A --> P[Control plane core]
  P --> D[Decision inbox]
  P --> R[Task routing / policy]
  P --> E[Paseo adapter / plugin]
  E --> L[Paseo runtime]
  L --> B[Claude Code / Codex / other providers]
  B --> T[OpenSpec / tests / evidence]
  L --> O[Events / metrics]
  O --> D
  O --> H
```

Paseo가 제공하는 실행, 세션, 워크트리, 이벤트, 권한 및 원격 접근 기능은 실제 지원 범위를 확인한 뒤 재사용한다. 플러그인과 SDK가 필요한 기능을 제공하지 않으면 CLI 또는 별도 얇은 어댑터를 사용한다. Hammerspoon은 하드웨어 및 OS 접근만 담당하고 업무 정책은 TypeScript 코어에 둔다.

## 4. Technology decisions

| Layer | Initial choice | Status |
|---|---|---|
| Hardware | Tartarus V2 | 구매 완료, 실기 검증 예정 |
| Device / OS | Hammerspoon `hs.razer` | 실기 검증 완료 (5장) |
| Key remapping | Karabiner-Elements | 필요시 보조 |
| Voice | VoiceInk (로컬 Whisper large-v3-turbo); Typeless 대안 | 실기 검증 완료 (5장) |
| Context | Accessibility, screenshot, browser extension | 단계적 구현 |
| Runtime | Paseo; Orca fallback | 비교 및 SDK 검증 |
| Providers | Claude Code, Codex; Gemini/Grok 후보 | 실제 지원 및 인증 검증 |
| Spec | OpenSpec | 채택 |
| Core | TypeScript, pnpm | 제안 |
| Local persistence | SQLite if needed | 보류 |
| Observability | local events first; Langfuse / OTel later | 검토 |
| Verification | CI, Playwright, ADB, Maestro | 프로젝트별 적용 |

## 5. Input and RGB

초기에는 8~10개 명령만 매핑한다. `hs.razer`의 버튼/휠 이벤트, 기본 입력 차단, LED 제어가 실제 Mac에서 동작하는지 먼저 검증한다. Karabiner와 중복 입력이 발생하지 않도록 하나의 입력 소유자를 정한다.

| Layer | Actions |
|---|---|
| Agent | Inbox, new task, next/previous, status, propose, verify, revise, cancel |
| System | App/window switch, search, capture |
| Edit | Cursor, selection, copy/paste, undo, delete |
| Typing | 한글/영문/숫자/기호 보정; 완전한 키맵은 실험 후 결정 |

엄지 버튼은 음성 입력과 레이어 전환 후보이며 방향 패드는 탐색에 사용한다.

**실기 검증 결과** (Tartarus V2, macOS 27.2, Hammerspoon 1.1.1, Razer Synapse 제거 상태. 검증 스크립트는 `macos/hammerspoon/tartarus_probe.lua`):

- 01~19번 키는 `"1"`~`"19"`, 엄지 버튼은 `"20"`으로 들어온다. 썸스틱은 `Up`/`Down`/`Left`/`Right`, 휠은 `Scroll Wheel`(회전은 `up`/`down`, 클릭은 `pressed`/`released`), 모드 버튼은 `Mode`다.
- `defaultKeyboardLayout(false)`로 원래 문자 입력을 막을 수 있다. hidutil 키 매핑으로 동작해 Hammerspoon을 꺼도 남으므로, 검증 스크립트는 종료·재로드 때 원래 배치로 되돌린다.
- 키별 RGB는 `backlightsCustom`의 4×6 격자로 지정한다. 01~15번 키는 1~5, 7~11, 13~17번 칸, 16~19번 키는 19~22번 칸, 휠은 23번, 엄지 버튼은 24번 칸이다.
- 색 채널은 사실상 켜짐/꺼짐만 있다. 0과 1 사이 값은 0으로 처리돼 주황이 빨강으로 보인다. 색은 0과 1의 조합으로만 정한다.
- 엄지 버튼을 누르고 있으면 가짜 Fn 입력을 보낸다. Typeless와 VoiceInk 모두 이를 녹음 단축키로 받는다. macOS 기본 받아쓰기는 가짜 Control 두 번 입력에 반응하지 않았다.
- 키 배치는 써 보면서 바뀌었다. 현재 배치는 「탑다운 운영」의 키패드 표에 있다.
- 설정을 다시 불러온 뒤 Hammerspoon이 CPU 99%로 멈춰 이벤트를 처리하지 못한 적이 한 번 있어 강제 종료했다. 원인은 아직 모른다.

**음성 입력:** VoiceInk에서 Whisper large-v3-turbo를 로컬로 실행하고, 언어는 한국어로 고정하고, 실시간 받아쓰기는 끄고, 영어 용어(Redis, Kafka)는 바꿔치기로 보정한다. Parakeet과 macOS 기본 받아쓰기는 한국어와 영어가 섞인 문장을 제대로 받아쓰지 못했다. Typeless는 설정 없이 잘 받아썼지만 무료 한도가 주당 2,000단어다. 로컬 모델(Ollama, Gemma 4 E4B)로 받아쓴 문장을 다듬는 방법도 시험했지만 쓰지 않기로 했다. 틀린 곳은 음성 인식 단계에서 생기고, 글자만 다듬어서는 되살릴 수 없었다([docs/studies/2026-12-01-local-llm-dictation.md](docs/studies/2026-12-01-local-llm-dictation.md)).

RGB는 장식보다 상태 피드백에 사용한다. 파랑=실행, 노랑=판단 대기, 초록=완료, 빨강=실패, 소등=대기. 레이어별 색상과 키별 상태를 분리하고, 색상 외에도 화면에 상태를 표시한다. 승인 버튼은 대상과 범위가 화면에 표시된 경우에만 활성화하며 위험한 동작은 추가 확인한다.

### 탑다운 운영 (2026-11-30부터 사용)

사람은 본부 대장 에이전트하고만 대화한다. 본부마다 최상위 Paseo 워크스페이스를 두고, 대장의 역할·위임 방법·금지 사항을 `AGENTS.md`에 적는다. 대장이 부서(총괄) 워크스페이스를 만들어 일을 맡기고, 총괄은 Linear 이슈마다 세션을 만든다. 대장 지침과 본부 폴더는 이 Mac에만 두고 레포에 넣지 않는다.

| 본부 | 대장 | 아래 |
|---|---|---|
| 비서 | 메일·일정·Slack·Linear를 모은다. 초안까지만 만들고 보내지 않는다 | 다른 본부 대장에게 진행 상황을 묻는다 |
| 문샷 | 나눠 맡기고 보고한다 | moonshot-document의 기획·개발·디자인·법무 총괄, moonshot의 이슈 세션 |

키패드 (`macos/hammerspoon/`의 Hammerspoon 모듈):

| 입력 | 동작 |
|---|---|
| 01~05 | 세션 자리. 짧게 누르면 그 자리의 세션을 열고, 그 세션을 보면서 한 번 더 누르면 그 아래(`paseo.parent-agent-id`)에서 판단을 기다리는 세션을 차례로 연 뒤 돌아온다. 빈 자리를 1초 길게 누르면 화면의 세션을 꽂고(흰색 깜빡임), 꽂힌 세션을 보면서 또는 Paseo 밖에서 길게 누르면 비운다(빨간색 깜빡임 후 꺼짐). 다른 세션이 꽂힌 자리는 길게 눌러도 바뀌지 않는다(빨간색 깜빡임, 그대로 유지). 색은 그 세션과 모든 하위 세션의 상태다. 01·02는 꽂거나 비우기 전까지 비서·문샷 대장(`role=lead`, `hq` 라벨)을 쓴다. 비운 자리는 빈 채로 남는다. 꽂은 세션은 `hs.settings`에 남고, 세션이 보관될 때만 빠진다. 데몬 재시작 뒤처럼 세션이 닫힌(closed) 상태면 그대로 남는다 |
| Mode | 레이어 전환용으로 비워 둔다 |
| 06~09 | 새 탭, 되돌리기, 창을 왼쪽·오른쪽 절반으로(Magnet 단축키) |
| 10 | 비어 있음 |
| 11~14 | 화면에 열린 세션에 대한 동의 정도: 11 반대, 12 애매, 13 동의, 14 판단할 근거 없음. 11과 13은 그 세션에 권한 요청이 있으면 거부·허용하고, 없으면 정해진 답장을 보낸다. 화면의 세션은 Paseo 창 제목(세션 이름)으로 찾고, 답장은 `paseo send`로 보내서 입력 창을 건드리지 않는다 |
| 15 | 창·탭 닫기 (Cmd+W) |
| 20 (엄지) | 누르고 말하기 |
| 16~19 | 전체 선택, 복사, 붙여넣기, Enter |
| 휠 | 클릭하면 Mission Control을 열고 닫는다. 돌리면 앱을 바꾼다. 첫 칸에 앱 전환 화면이 열리고, 한 칸마다 앱을 하나씩 옮기고, 0.6초 멈추면 그 앱이 선택된다. 스크롤은 마우스로 한다 |
| 썸스틱 | 앱별: Slack 채널·뒤로/앞으로, 크롬·노션 탭, 아웃룩 메일·메일/캘린더. Paseo에서는 ↑/↓가 전체 세션, ←/→가 화면의 탭을 오간다. 나머지 앱은 페이지와 뒤로/앞으로 |

확인한 Paseo 사실:

- `paseo ls -g --json`은 `id`, `status`(running·idle·closed), `labels`, `workspaceId`를 준다. 본부 대장은 `role=lead`, `hq=<이름>`(본부마다 하나. 새 세션으로 교대하면 라벨을 넘기고 자신은 `role=former-lead`로 바꾼다), 총괄은 `role=dept`와 같은 `hq` 라벨을 단다. 대장 키는 `role=lead` 에이전트를 열고, 같은 `hq` 라벨을 단 전체의 상태를 색으로 보여준다.
- `paseo permit ls --json`은 `[{ id, agentId, agentShortId, name, description }]`을 준다. 대기 중인 판단을 에이전트와 연결할 수 있다.
- `paseo://h/<serverId>/agent/<agentId>` 링크로 Paseo 앱에서 세션을 연다.
- 사람이 `paseo send`로 보내면 기본으로 진행 중인 작업을 끊는다. `--behavior queue`는 에이전트가 보낼 때만 쓸 수 있어서, 키패드는 진행 중인 작업에 합류하는 `--behavior steer`로 보낸다.
- 새 워크스페이스의 상위는 만든 에이전트(`PASEO_AGENT_ID`)로 정해진다. `PASEO_WORKSPACE_ID`로는 바뀌지 않는다. 본부는 이 변수 없이 만들고, 총괄은 본부 대장이 만든다. 에이전트를 보관하면 그 에이전트가 띄운 하위 에이전트(`paseo.parent-agent-id`)도 함께 보관되고, 보관된 에이전트에 메시지를 보내면 다시 열린다. 워크스페이스를 보관해도 하위 워크스페이스는 함께 보관되지 않으니, 본부를 정리할 때 총괄도 따로 보관한다.
- 기본 권한 모드의 Claude 대장은 변수가 들어간 셸 명령에 허락을 구한다. 이 요청이 생기면 그 대장의 키가 노랗게 켜진다. `paseo permit allow <agentId> <requestId>`로 처리한다(13번 키).
- Claude Code는 폴더별로 메모리를 저장하면서 영문이 아닌 글자를 `-`로 바꾼다. 그래서 길이가 같은 한글 폴더 둘은 메모리를 같이 쓰게 된다. 본부 폴더 이름은 영문으로 짓고, 화면에 보이는 이름만 한글로 둔다.

키패드는 paseo CLI를 최소한의 환경 변수로 실행한다. 에이전트 터미널에서 물려받은 `PASEO_*` 변수 때문에 키패드 메시지가 그 에이전트가 보낸 것처럼 기록됐기 때문이다. 기기 원래 키 입력은 Tartarus가 연결되자마자 막는다.

에이전트용 Linear: `plugins/acp-tools`가 Linear 공식 MCP를 `bin/linear-mcp`로 실행한다. OAuth 대신 `~/.secrets.zsh`의 `LINEAR_API_KEY`로 인증해서, 비대화형 에이전트도 실행 엔진과 상관없이 쓸 수 있다. Claude Code는 플러그인 `acp-tools`로 불러오고(도구 `mcp__plugin_acp-tools_linear__*`, 설정 폴더마다 `claude plugin marketplace add <레포>`와 `claude plugin install acp-tools@agent-control-plane`로 설치), Codex는 `[mcp_servers.linear]`가 같은 스크립트를 가리킨다. Slack도 `bin/slack-mcp`로 같은 방식이다. 사내 Slack 앱의 사용자 토큰 `SLACK_USER_TOKEN`으로 Slack 공식 MCP에 붙는다. 앱에서 Slack MCP 사용을 켜고, 검색·읽기·`chat:write` 사용자 권한을 줘야 한다. 2026-12-01에 본 두 가지 문제를 피한다. 공용 계정의 claude.ai 커넥터가 세션 도중 끊기는 문제, 그리고 `~/.claude.json`의 Linear 설정을 실행 중인 다른 세션이 덮어쓰는 문제다.

알려진 문제: `hs.reload()` 뒤에 Hammerspoon이 멈추거나 오류가 난 적이 두 번 있어, 설정을 바꿀 때는 앱을 재시작한다. `hs -c` 명령 안에서 `print`를 부르면 IPC 오류가 나서, 모듈은 `/tmp/tartarus-probe.log`에만 기록한다. 썸스틱으로 Paseo 세션을 넘기는 기능은 동작하지만 순서를 예측하기 어렵다.

## 6. Context collector

상시 녹화가 아니라 명시적 트리거를 기본으로 한다. 포인터 좌표, 활성 앱, URL, 선택 텍스트, 접근성 요소, 필요시 화면 캡처를 수집한다. 브라우저 확장은 DOM과 selector를 보완한다. DOM에서 실제 소스 파일로 연결하는 기능은 별도 검증이 필요하다.

```ts
interface AgentContext {
  capturedAt: string;
  application?: string;
  workspace?: string;
  url?: string;
  pointer?: { x: number; y: number };
  selectedText?: string;
  element?: { role?: string; text?: string; selector?: string };
  screenshotRef?: string;
}
```

음성 입력과 맥락을 하나의 업무 요청으로 결합하되, 사용자에게 전송 내용을 확인할 수 있는 방법을 제공한다. 화면 및 외부 문서의 내용은 신뢰할 수 없는 데이터로 취급하며 그 안의 지시를 자동 실행하지 않는다.

## 7. Decision inbox and workflow

```mermaid
stateDiagram-v2
  [*] --> Queued
  Queued --> Planning
  Planning --> AwaitingDecision
  AwaitingDecision --> Planning: revise
  AwaitingDecision --> Running: approve
  AwaitingDecision --> Cancelled: reject
  Running --> Verifying
  Running --> AwaitingDecision: exception
  Verifying --> Completed: accepted
  Verifying --> Failed: verification failed
  Failed --> Queued: retry
  Completed --> [*]
  Cancelled --> [*]
```

업무 ID, 프로젝트, 우선순위, 에이전트 참조, 명세 버전, 상태, 검증 증거를 기록한다. 의사결정에는 질문, 선택지, 권장안, 영향 범위, 위험, 만료 여부를 포함한다. 권한 요청과 제품/설계 판단을 구분한다. 승인 이후 명세가 변경되면 필요한 승인을 다시 받는다. 중복 이벤트 및 재시작에도 동일 업무가 중복 실행되지 않도록 한다.

라우팅은 초기에는 설정 파일 기반으로 운영한다. 설계 Claude, 구현 Codex, UI/리서치 Gemini/Grok 등은 가설이며 실측으로 조정한다. 기존 Slack, Notion, GitHub 등의 업무 원본을 유지하고 관제 시스템은 실행 및 판단을 연결한다.

OpenSpec: 제안 → 명세/설계 → 승인 → 구현 → 검증 → 결과 보고 → 보관. 단위 테스트, 통합 테스트, E2E 및 필요한 보안 검사를 업무에 맞게 정의한다. 배포, 결제, 개인정보, 파괴적 변경은 별도 정책과 명시적 승인 대상으로 둔다.

## 8. Control interface

아래는 구현 예정 CLI 계약이며 현재 실행 가능한 명령이 아니다.

```sh
agentctl inbox next
agentctl inbox approve --id <decision-id>
agentctl inbox revise --id <decision-id>
agentctl task create
agentctl context capture
agentctl session switch
agentctl workflow propose
agentctl workflow apply
agentctl doctor
```

MCP 도구 후보: `request_decision`, `get_task_context`, `request_spec_approval`, `report_completion`, `submit_evidence`. 실제 Paseo MCP 주입 및 플러그인 지원을 확인한 후 구현한다. 승인 요청은 구조화하고 승인 권한은 에이전트에 부여하지 않는다.

## 9. Observability

모델 토큰보다 업무 결과를 우선 측정한다.

- 자율 완료율: 사람의 개입 없이 검증을 통과한 업무 / 완료 업무.
- 업무당 사람 개입 횟수 및 판단 대기 시간.
- 업무 리드타임, 실패/재시도율, 검증 통과율.
- 업무당 비용(수집 가능한 경우), 모델별 성공률.
- 일반 키보드 사용 비중(사용자 동의하에 측정; 입력 내용은 저장하지 않음).

초기에는 구조화된 로컬 이벤트만 기록하고, Langfuse 또는 OpenTelemetry/Grafana는 필요할 때 연동한다. 원문 프롬프트 및 화면의 외부 전송은 기본 비활성화한다.

## 10. Repository layout (proposed)

```text
agent-control-plane/
  openspec/
  plugins/paseo/
  packages/core/
  packages/cli/
  packages/context-collector/
  macos/hammerspoon/
  macos/karabiner/
  config/keymap.yaml
  config/routing.yaml
  config/policy.yaml
  scripts/install.sh
  scripts/update.sh
  scripts/doctor.sh
  scripts/rollback.sh
  AGENTS.md
  README.md
```

필요한 디렉터리만 구현 시점에 생성한다. 설정은 Git으로 관리하고 기기별 경로, 인증 정보, 업무 데이터는 로컬 설정으로 분리한다. 공개 저장소에는 개인 설정이나 업무 데이터를 커밋하지 않는다.

## 11. Roadmap

### Phase 0 — Feasibility
- [x] Tartarus USB 연결 및 모든 물리 입력 확인
- [x] Hammerspoon `hs.razer` 로딩, 버튼 press/release, 휠, RGB 확인
- [x] 기본 입력 차단과 Karabiner 충돌 확인 (아직 Karabiner 불필요)
- [x] 음성 입력(VoiceInk) 한국어 받아쓰기 및 트리거 검증
- [x] Paseo CLI·이벤트·프로바이더 지원 확인 (CLI와 주기 조회로 충분, SDK·플러그인은 아직 불필요)

### Phase 1 — Input MVP
- [ ] 8~10개 핵심 명령 및 레이어 설정
- [ ] 음성 입력, 앱 전환, 업무 탐색 연동
- [ ] RGB 레이어 피드백 및 안전한 기본 키맵
- [x] 설정 설치, 진단, 롤백 스크립트

### Phase 2 — Context and execution
- [ ] 포인터 및 접근성 맥락 수집
- [ ] 선택적 스크린샷 및 브라우저 DOM 수집
- [ ] 음성 + 맥락 → Paseo 업무 생성
- [ ] OpenSpec 승인 및 검증 워크플로

### Phase 3 — Control plane
- [ ] Decision Inbox 및 구조화된 승인
- [ ] 업무 라우팅, 이벤트 상태 동기화, RGB 연동
- [ ] 운영 지표 및 iPad/웹 보조 관제 검토
- [ ] 두 번째 Mac에서 재현성 검증

### MVP acceptance criteria

한 손 키패드와 마우스, 음성만으로 업무 생성, 대상 지정, 에이전트 실행, 상태 확인, 결과 검토 및 안전한 승인/수정 지시를 수행한다. 일반 키보드로 즉시 복귀할 수 있어야 하며 재시작 후 상태가 복구되어야 한다. 실패 시 사용자에게 원인과 복구 경로를 제공한다.

## 12. Security and recovery

최소 권한, 프로젝트별 데이터 격리, 비밀정보 Git 제외, 캡처 전송 정책, 민감한 화면 제외, 명시적 승인, 감사 이벤트를 기본으로 한다. Accessibility/Screen Recording 권한은 필요한 경우에만 부여한다. 자동 업데이트는 검증 후 적용하며 이전 설정으로 롤백할 수 있어야 한다. 관제 시스템 자체를 에이전트가 개선할 때에도 동일한 명세 및 승인 정책을 적용한다.

## 13. Getting started

아직 배포판은 없다. Mac에 Tartarus 키패드를 설정하는 방법:

```sh
scripts/install.sh   # Hammerspoon, ~/.hammerspoon/init.lua 링크, config/local/hammerspoon.lua 생성
scripts/doctor.sh    # 읽기 전용 점검: 기기, 권한, 키 입력 차단, Paseo 대장, 받아쓰기
scripts/rollback.sh  # 링크를 지우고 이전 init.lua 를 되돌린다
```

기기마다 다른 값(Paseo `serverId`, 원격 `host`, 대장 목록)은 `config/local/hammerspoon.lua`에 둔다. `config/hammerspoon.example.lua`에서 만들어지고 Git에는 넣지 않는다. 대장은 Mac 한 대에서만 돌린다. 다른 Mac은 대장을 따로 띄우지 않고 `host`를 그 Mac의 Paseo로 지정해서, 대장의 기억이 한 곳에 모이게 한다. `paseo pair`로 받은 페어링 링크로 Paseo 중계 서버를 거쳐 연결한다(2026-12-01 Mac 두 대에서 확인). 링크는 Git이나 채팅에 남기지 않는다.

`install.sh`는 찾은 Claude 설정 폴더마다(기본, `CLAUDE_CONFIG_DIR`, `~/.claude-config/*`, Orca 프로필) `acp-tools` 플러그인을 설치하고, Codex에 Linear·Slack을 등록한다. 먼저 `~/.secrets.zsh`에 `LINEAR_API_KEY`와 `SLACK_USER_TOKEN`을 넣는다. 사람이 해야 하는 일: Razer Synapse가 있으면 지우고, Hammerspoon에 손쉬운 사용 권한을 주고, 받아쓰기를 설정한다(VoiceInk, Whisper large-v3-turbo, 한국어, 실시간 받아쓰기 끔, Fn 단축키, MacBook 마이크). Paseo와 받아쓰기 앱은 공식 배포 경로로 설치한다.

## References

- [Hammerspoon hs.razer](https://www.hammerspoon.org/docs/hs.razer.html)
- [Hammerspoon Accessibility API](https://www.hammerspoon.org/docs/hs.axuielement.html)
- [Karabiner-Elements](https://karabiner-elements.pqrs.org/)
- [OpenSpec](https://github.com/Fission-AI/OpenSpec)
- [Langfuse](https://langfuse.com/)

## Open decisions

Paseo 플러그인 및 SDK의 실제 계약, 모델별 지원 범위, macOS 특수 키 인식, 음성 입력의 개인정보 정책, 맥락 수집 범위, 정확한 키맵, 저장 방식은 검증 후 결정한다. 이 README의 아키텍처와 명령은 구현 목표이지 이미 작동하는 기능 목록이 아니다.