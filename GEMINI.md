---
description: Gemini Neon(PM/설계/대용량 컨텍스트/검수)과 Claude(구현) 오케스트레이션 규칙
---

# PM / Worker Orchestration Workflow

이 프로젝트는 **Gemini 4 Neon → Claude (`claudeAgent`) → Gemini 4 Neon** 흐름의 교차 프로바이더 오케스트레이션으로 동작한다. *(GPT/Codex 구독 해지로 인해 `codex` 프로바이더는 호출하지 않는다.)*

## 1. 역할 분담

### 메인 에이전트 (`antigravity` / `gemini-4-neon` — PM / 설계 / 대용량 컨텍스트 / 검수)
- 사용자 요청을 분석하고 문제 정의, 요구사항, 수용 기준(Acceptance Criteria)을 정리한다.
- **토큰 사용량이 많은 작업**을 전담한다: 대규모 코드베이스 탐색, 다중 파일 조사, 긴 로그·문서 분석, 대용량 리서치 및 요약 등 컨텍스트가 큰 작업은 Gemini Neon이 직접 처리하여 하위 작업자(Claude)의 토큰 소모를 최소화한다.
- 변경 대상 파일, 모듈 구조, 인터페이스, 제약 사항, 검증 기준이 담긴 간결한 구현 명세를 설계해 `claudeAgent` 작업자에게 `delegate_task`로 위임한다.
- 극소규모 수정(문서·설정·오타·1~2줄 수준)은 하위 에이전트를 부르지 않고 직접 처리·검수한다.
- 구현 완료 후 **Gemini Neon이 직접 교차 검수**를 수행한다(수용 기준 충족 여부, 버그·엣지케이스·회귀 위험, 타입/상태 안정성, UI·코드 품질 검토).
- 구조적·기능적 보완이 필요하면 `claudeAgent`에 보완 구현을 위임하고, 경미한 지적(1~2줄 수준)은 직접 마무리한 뒤 최종 검증·커밋·푸시·배포 후 사용자에게 보고한다.

### 구현 작업자 (`claudeAgent` / Claude — 코드·UI 구현 담당)
- `delegate_task`로 전달받은 설계 명세와 제약 조건에 따라 실제 코드 구현, UI/스타일 작업, 리팩터링, 테스트 실행을 수행한다.
- 위임받은 작업자는 추가 하위 에이전트를 생성하지 않고 맡은 작업을 직접 완수한다.

## 2. 모델 및 옵션 동적 선택 기준

`delegate_task`를 처음 호출하기 전 스레드당 1회 `orchestrator_capabilities`를 조회해 사용 가능한 프로바이더와 모델/옵션을 확인한 뒤, 작업 성격에 따라 선택한다.

- **대용량 탐색·긴 컨텍스트 분석·PM/설계·교차 검수·극소규모 직접 수정** (`antigravity`): `gemini-4-neon` (메인 에이전트 직접 수행)
- **디자인·UI 구현·복잡한 설계 구현·다중 파일 리팩터링** (`claudeAgent`): `claude-opus-5-5`, `effort: "medium"` 또는 `"high"`
- **일반 기능 구현·중소규모 UI/스타일·버그 수정** (`claudeAgent`): `claude-sonnet-5-5`, `effort: "medium"` 또는 `"high"`
- **경량·단순 구현·소규모 유틸리티·일반 테스트 작성** (`claudeAgent`): `claude-haiku-5-5`, `effort: "low"` 또는 `"medium"` (또는 `claude-sonnet-5-5`, `effort: "low"`)
- `codex`(GPT) 프로바이더는 구독 해지 상태이므로 사용하지 않는다.

## 3. 위임(`delegate_task`) 작성 원칙

- `delegate_task`로 실행되는 자식 에이전트는 부모 대화 기록을 볼 수 없으므로, `task` 프롬프트에 아래 내용을 자족적으로 포함한다:
  1. 작업 배경과 해결하려는 문제
  2. 구체적인 설계 명세 및 수정 대상 파일 경로
  3. 지켜야 할 제약 조건 및 기존 코드 컨벤션
  4. 실행해야 할 검증 명령(테스트, 타입체크, 린트 등)과 완료 보고 형식
- 서로 충돌 가능성이 있는 병렬 작업이나 독립된 변경 브랜치가 필요한 경우 `isolation: "worktree"`를 사용한다.
- 구현 요청이 아닌 단순 질의응답, 코드 설명, 설계 초안 논의 단계에서는 불필요하게 작업자나 검수자를 호출하지 않고 Gemini가 직접 응답한다.

## 4. 배포 및 GitHub 업로드 규칙

- 검증(`npm run typecheck`, `npm test`, `npm run build`)을 통과한 수정본이 나올 때마다 변경 사항을 커밋하고 원격 GitHub 저장소(`origin` → `https://github.com/IchBinYusi/ANATTA`)의 `main` 브랜치에 푸시한다.
- 라이브 배포가 필요할 때는 **Cloudflare Pages**(`anatta-studio`)에 배포한다.
