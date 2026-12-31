# 나물게임 계정 설정

## 1. Supabase SQL 실행

Supabase Dashboard에서 프로젝트 \`uetjeezjqkvpherrpreb\`를 열고 **SQL Editor → New query**로 이동합니다.

\`supabase/namulgame-account.sql\` 전체를 붙여 넣고 실행합니다.

이 SQL은 다음을 만듭니다.

- \`profiles\`: 사용자별 고유 닉네임
- \`game_saves\`: 계정별 게임 저장 데이터(JSONB)
- \`set_my_nickname(text)\`: DB에서 중복을 원자적으로 검사하는 닉네임 등록 함수
- 본인 데이터만 읽고 쓰는 RLS 정책

## 2. Google 로그인 공급자 설정

1. Google Cloud Console에서 OAuth 2.0 클라이언트 ID를 만듭니다.
2. 승인된 리디렉션 URI에 아래 주소를 추가합니다.
   \`https://uetjeezjqkvpherrpreb.supabase.co/auth/v1/callback\`
3. Supabase Dashboard → Authentication → Sign In / Providers → Google을 켭니다.
4. Google Client ID와 Client Secret을 Supabase 대시보드에 입력하고 저장합니다.

## 3. GitHub 로그인 공급자 설정

1. GitHub Settings → Developer settings → OAuth Apps → New OAuth App으로 이동합니다.
2. Authorization callback URL에 아래 주소를 입력합니다.
   \`https://uetjeezjqkvpherrpreb.supabase.co/auth/v1/callback\`
3. Client ID와 Client Secret을 발급합니다.
4. Supabase Dashboard → Authentication → Sign In / Providers → GitHub를 켜고 두 값을 입력합니다.

## 4. 사이트 URL 설정

Supabase Dashboard → Authentication → URL Configuration에서:

- Site URL: \`https://namulgame.pages.dev\`
- Redirect URLs: \`https://namulgame.pages.dev/**\`

Cloudflare Pages 프리뷰 배포에서 OAuth를 시험하려면 해당 프리뷰 주소도 Redirect URLs에 추가합니다.

## 보안 주의

- OAuth Client Secret이나 Supabase service_role key를 GitHub 코드에 넣지 마세요.
- OAuth Client Secret은 Supabase Dashboard의 Provider 설정에만 입력합니다.
- 프런트엔드에는 기존 anon/publishable key만 사용합니다.
