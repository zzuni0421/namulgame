# 나물게임 계정 설정

## 1. Supabase SQL 실행

Supabase Dashboard에서 프로젝트 `uetjeezjqkvpherrpreb`를 열고 **SQL Editor → New query**로 이동합니다.

`supabase/namulgame-account.sql` 전체를 붙여 넣고 실행합니다.

이 SQL은 다음을 만듭니다.

- `profiles`: 사용자별 고유 닉네임
- `game_saves`: 계정별 게임 저장 데이터(JSONB)
- `set_my_nickname(text)`: DB에서 중복을 원자적으로 검사하는 닉네임 등록 함수
- 본인 데이터만 읽고 쓰는 RLS 정책

## 2. Google 로그인 공급자 설정

1. Google Cloud Console에서 OAuth 2.0 클라이언트 ID를 만듭니다.
2. 승인된 리디렉션 URI에 아래 주소를 추가합니다.
   `https://uetjeezjqkvpherrpreb.supabase.co/auth/v1/callback`
3. Supabase Dashboard → Authentication → Sign In / Providers → Google을 켭니다.
4. Google Client ID와 Client Secret을 Supabase 대시보드에 입력하고 저장합니다.

## 3. GitHub 로그인 공급자 설정

1. GitHub Settings → Developer settings → OAuth Apps → New OAuth App으로 이동합니다.
2. Authorization callback URL에 아래 주소를 입력합니다.
   `https://uetjeezjqkvpherrpreb.supabase.co/auth/v1/callback`
3. Client ID와 Client Secret을 발급합니다.
4. Supabase Dashboard → Authentication → Sign In / Providers → GitHub를 켜고 두 값을 입력합니다.

## 4. 사이트 URL 설정

Supabase Dashboard → Authentication → URL Configuration에서:

- Site URL: `https://namulgame.pages.dev`
- Redirect URLs: `https://namulgame.pages.dev/**`

Cloudflare Pages 프리뷰 배포에서 OAuth를 시험하려면 해당 프리뷰 주소도 Redirect URLs에 추가합니다.

## 보안 주의

- OAuth Client Secret이나 Supabase service_role key를 GitHub 코드에 넣지 마세요.
- OAuth Client Secret은 Supabase Dashboard의 Provider 설정에만 입력합니다.
- 프런트엔드에는 기존 anon/publishable key만 사용합니다.

## 5. 통합 유저 시스템 설정 (신규)

기존 계정 SQL을 실행한 뒤, Supabase Dashboard → SQL Editor에서
`supabase/namulgame-social.sql` 전체를 새 쿼리로 붙여 넣고 실행합니다.

추가되는 기능 및 데이터:
- `profiles`: 아바타, 칭호, XP와 공개 닉네임 프로필
- `leaderboard_scores`: 점프 게임·나물 줍기·나물 키우기 최고 기록
- `submit_my_game_score`: 본인 최고 기록을 등록하는 RPC
- `friend_requests`: 친구 신청 및 수락/거절
- `user_missions`: 한국 시간 기준 일일 미션 진행·수령 상태
- `claim_my_mission`: 완료한 일일 미션마다 나물코인 100개 지급
- `profiles.namul_coins`: 통합 나물코인 잔액
- `avatar_items`, `user_avatar_items`: 아바타 에셋 상점 및 보유 목록
- `namul_coin_ledger`: 나물코인 획득·사용 내역
- `claim_game_coin_reward`: 게임별 하루 1회 나물코인 보상 지급
- `announcements`: 소식 센터 공지 데이터

### 소식 추가 방법
Supabase SQL Editor에서 관리자 권한으로 다음 형태의 SQL을 실행하면 소식 센터에 표시됩니다.

```sql
insert into public.announcements(title, body, category)
values ('공지 제목', '공지 내용', '공지');
```

category는 `공지`, `업데이트`, `이벤트` 중 하나를 사용합니다.

### 참고
- 랭킹 기록은 사용자가 랭킹 탭을 열 때 현재 브라우저의 최고 기록을 제출하고, DB에는 사용자별 최고 기록으로 저장됩니다.
- 플레이 시간은 기존 게임들이 공통 플레이 시간 데이터를 기록하지 않아 아직 합산하지 않습니다.
- 미션은 게임 기록/저장 데이터에서 진행도를 계산하며, 완료 보상은 나물코인 100개입니다.
- 게임 완료 보상은 한국 시간 기준 게임별 하루 1회 지급됩니다: 점프 게임 30개, 나물 줍기 25개, 나물 키우기 20개.
- 게임 보상은 로그인 상태에서만 받을 수 있으며, 실제 잔액은 Supabase `profiles.namul_coins`에 저장됩니다.
- 친구 기능은 닉네임 검색과 신청·수락·거절을 지원합니다.
