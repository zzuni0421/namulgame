"use strict";

document.addEventListener("DOMContentLoaded", () => {
  const SUPABASE_URL = "https://uetjeezjqkvpherrpreb.supabase.co";
  const SUPABASE_KEY = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InVldGplZXpqcWt2cGhlcnJwcmViIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NjAwNzYyNjAsImV4cCI6MjA3NTY1MjI2MH0.icCYn-V8ekqk9NKadq7Cls_q8IGtKxZHG7NvDAn7r8w";

  const loginButton = document.getElementById("btnOpenLogin");
  const logoutButton = document.getElementById("btnLogout");
  const userInfo = document.getElementById("userInfo");

  // Supabase 로그인은 기존 프로젝트의 Google OAuth 설정을 그대로 사용합니다.
  let supabaseClient = null;
  if (window.supabase?.createClient) {
    supabaseClient = window.supabase.createClient(SUPABASE_URL, SUPABASE_KEY);
  }

  function showSignedOut() {
    if (userInfo) userInfo.textContent = "로그인하면 더 많은 기능을 이용할 수 있어요.";
    if (loginButton) loginButton.hidden = false;
    if (logoutButton) logoutButton.hidden = true;
  }

  function showSignedIn(user) {
    const displayName = user.user_metadata?.full_name
      || user.user_metadata?.name
      || user.user_metadata?.user_name
      || user.email
      || "나물 친구";
    if (userInfo) userInfo.textContent = `🌿 ${displayName}님 환영합니다!`;
    if (loginButton) loginButton.hidden = true;
    if (logoutButton) logoutButton.hidden = false;
  }

  if (loginButton) {
    loginButton.addEventListener("click", async () => {
      if (!supabaseClient) {
        alert("로그인 서비스를 불러오지 못했어요. 잠시 후 다시 시도해 주세요.");
        return;
      }
      loginButton.disabled = true;
      loginButton.textContent = "로그인 연결 중...";
      const { error } = await supabaseClient.auth.signInWithOAuth({
        provider: "google",
        options: { redirectTo: "https://namulgame.pages.dev/" }
      });
      if (error) {
        alert("로그인 실패: " + error.message);
        loginButton.disabled = false;
        loginButton.textContent = "Google 로그인";
      }
    });
  }

  if (logoutButton) {
    logoutButton.addEventListener("click", async () => {
      if (!supabaseClient) return;
      logoutButton.disabled = true;
      const { error } = await supabaseClient.auth.signOut();
      logoutButton.disabled = false;
      if (error) {
        alert("로그아웃 실패: " + error.message);
        return;
      }
      showSignedOut();
    });
  }

  if (supabaseClient) {
    supabaseClient.auth.getUser().then(({ data, error }) => {
      if (error || !data.user) showSignedOut();
      else showSignedIn(data.user);
    }).catch(showSignedOut);

    supabaseClient.auth.onAuthStateChange((_event, session) => {
      if (session?.user) showSignedIn(session.user);
      else showSignedOut();
    });
  } else {
    showSignedOut();
    if (loginButton) loginButton.title = "로그인 서비스를 사용할 수 없습니다.";
  }

  // 게임 카테고리와 검색은 별도 페이지 이동 없이 즉시 필터링합니다.
  const cards = Array.from(document.querySelectorAll(".game-card"));
  const tabs = Array.from(document.querySelectorAll(".category-tab"));
  const searchInput = document.getElementById("gameSearch");
  const visibleCount = document.getElementById("visibleCount");
  const emptyState = document.getElementById("emptyState");
  let activeCategory = "all";

  function filterGames() {
    const keyword = (searchInput?.value || "").trim().toLocaleLowerCase("ko-KR");
    let count = 0;

    cards.forEach((card) => {
      const categoryMatches = activeCategory === "all" || card.dataset.category === activeCategory;
      const nameMatches = !keyword || (card.dataset.name || "").toLocaleLowerCase("ko-KR").includes(keyword);
      const visible = categoryMatches && nameMatches;
      card.hidden = !visible;
      if (visible) count += 1;
    });

    if (visibleCount) visibleCount.textContent = String(count);
    if (emptyState) emptyState.hidden = count !== 0;
  }

  tabs.forEach((tab) => {
    tab.addEventListener("click", () => {
      activeCategory = tab.dataset.filter || "all";
      tabs.forEach((item) => {
        const selected = item === tab;
        item.classList.toggle("active", selected);
        item.setAttribute("aria-pressed", String(selected));
      });
      filterGames();
    });
  });

  if (searchInput) {
    searchInput.addEventListener("input", filterGames);
    document.addEventListener("keydown", (event) => {
      if (event.key === "/" && !event.ctrlKey && !event.metaKey
        && !["INPUT", "TEXTAREA"].includes(document.activeElement?.tagName)) {
        event.preventDefault();
        searchInput.focus();
      }
      if (event.key === "Escape" && document.activeElement === searchInput) {
        searchInput.value = "";
        filterGames();
        searchInput.blur();
      }
    });
  }

  filterGames();
});
