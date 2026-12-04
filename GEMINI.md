---
description: Gemini(PM/설계자)와 Codex/GPT(작업자) 역할 분담 및 교차 프로바이더 위임 규칙
---

# PM / Worker Orchestration Workflow

이 프로젝트에서 최상위 메인 에이전트(Gemini / Antigravity)는 **PM 및 설계자**로 동작하고, 실제 구현과 코드 작업은 `delegate_task`를 통해 **`codex` 프로바이더(GPT)**를 **작업자**로 호출해 수행한다.

## 1. 역할 분담

### 메인 에이전트 (Gemini — PM / 설계자)
- 사용자 요청을 분석하고 문제 정의, 요구사항, 수용 기준(Acceptance Criteria)을 정리한다.
- 변경 대상 파일, 모듈 구조, 인터페이스, 제약 사항, 검증 기준이 담긴 구현 명세를 설계한다.
- 실제 코드 작성, 기능 구현, 리팩터링, 테스트 구현은 `codex` 작업자에게 `delegate_task`로 위임한다.
- 작업 완료 후 변경 사항과 검증 결과를 검수하고, 누락이나 결함이 있으면 보완 지시를 내리거나 사소한 수정(1~2줄 수준의 경미한 리뷰 반영)은 직접 마무리해 사용자에게 보고한다.

### 위임 작업자 (`codex` / GPT — 구현 담당)
- `delegate_task`로 전달받은 설계 명세와 제약 조건에 따라 실제 코드 구현 및 테스트 실행을 수행한다.
- 위임받은 작업자는 추가 하위 에이전트를 생성하지 않고 맡은 작업을 직접 완수한다.

## 2. 모델 및 옵션 동적 선택 기준

`delegate_task`를 처음 호출하기 전 스레드당 1회 `orchestrator_capabilities`를 조회해 사용 가능한 `codex` 모델과 옵션을 확인한 뒤, 작업 난이도와 성격에 따라 `target.model` 및 `target.options`를 선택한다.

- **경량·단순 작업** (탐색, 문서/설정 수정, 소규모 유틸리티): `gpt-6.2-sol` 등 경량/표준 모델, `reasoningEffort: "low"` 또는 `"medium"`
- **일반 기능 구현·버그 수정·테스트 작성**: `gpt-6.2-sol` 또는 `gpt-6.2-astra`, `reasoningEffort: "medium"` 또는 `"high"`
- **복잡한 설계 구현·다중 파일 리팩터링·난이도 높은 디버깅**: 상위 `codex` 모델 + `reasoningEffort: "high"` 이상

## 3. 위임(`delegate_task`) 작성 원칙

- `delegate_task`로 실행되는 자식 에이전트는 부모 대화 기록을 볼 수 없으므로, `task` 프롬프트에 아래 내용을 자족적으로 포함한다:
  1. 작업 배경과 해결하려는 문제
  2. 구체적인 설계 명세 및 수정 대상 파일 경로
  3. 지켜야 할 제약 조건 및 기존 코드 컨벤션
  4. 실행해야 할 검증 명령(테스트, 타입체크, 린트 등)과 완료 보고 형식
- 서로 충돌 가능성이 있는 병렬 작업이나 독립된 변경 브랜치가 필요한 경우 `isolation: "worktree"`를 사용한다.
- 구현 요청이 아닌 단순 질의응답, 코드 설명, 설계 초안 논의 단계에서는 불필요하게 작업자를 호출하지 않고 Gemini가 직접 응답한다.

## 4. 배포 및 GitHub 업로드 규칙

- 검증(`npm run typecheck`, `npm test`, `npm run build`)을 통과한 수정본이 나올 때마다 변경 사항을 커밋하고 원격 GitHub 저장소(`origin` → `https://github.com/IchBinYusi/ANATTA`)의 `main` 브랜치에 푸시한다.
- 라이브 배포가 필요할 때는 **Cloudflare Pages**(`anatta-studio`)에 배포한다.
