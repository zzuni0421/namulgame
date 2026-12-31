document.addEventListener("DOMContentLoaded", () => {
  const field = document.getElementById("field");
  const timerEl = document.getElementById("timer");
  const scoreEl = document.getElementById("score");
  const gameOverEl = document.getElementById("game-over");
  const finalScoreEl = document.getElementById("final-score");
  const restartBtn = document.getElementById("restart-btn");

  const hardModeBtn = document.querySelector(".hardModeBtn");
  const eventBanner = document.querySelector(".event-banner");

  let lobbyBtn = null;

  let score = 0;
  let timeLeft = 0;
  let timerInterval;
  let spawnInterval;
  let isHard = false;
  let bestScore = Number(localStorage.getItem("namulcatch-best") || 0);

  window.addEventListener("namul:cloud-save-updated",e=>{if(e.detail?.saveKey==="namulcatch-best"){bestScore=Number(localStorage.getItem("namulcatch-best")||0)}});

  function startGame(mode) {
    resetGame();

    if (mode === "hard") {
      isHard = true;
      timeLeft = 30; // 하드모드 기본 30초
    } else if (mode === "infinite") {
      isHard = false;
      timeLeft = Infinity;
    } else {
      isHard = false;
      timeLeft = parseInt(mode, 10);
    }

    updateHUD();
    spawnNamul();
    spawnInterval = setInterval(spawnNamul, isHard ? 500 : 1000);

    if (timeLeft !== Infinity) {
      timerInterval = setInterval(() => {
        timeLeft--;
        updateHUD();
        if (timeLeft <= 0) endGame();
      }, 1000);
    }
  }

  function spawnNamul() {
    field.innerHTML = "";
    const count = isHard ? 6 : 5;
    for (let i = 0; i < count; i++) {
      const namul = document.createElement("div");
      namul.className = "namul";
      namul.style.top = Math.random() * 80 + "%";
      namul.style.left = Math.random() * 80 + "%";
      namul.textContent = "🌱";
      namul.addEventListener("click", () => {
        score++;
        updateHUD();
        namul.remove();
      });
      field.appendChild(namul);
    }
  }

  function updateHUD() {
    timerEl.textContent =
      timeLeft === Infinity ? "남은 시간: ∞" : `남은 시간: ${timeLeft}`;
    scoreEl.textContent = `점수: ${score}`;
  }

  function endGame() {
    clearInterval(timerInterval);
    clearInterval(spawnInterval);
    field.innerHTML = "";
    gameOverEl.classList.remove("hidden");
    if (score > bestScore) { bestScore = score; localStorage.setItem("namulcatch-best", String(bestScore)); }
    finalScoreEl.textContent = `최종 점수: ${score} · 최고 기록: ${bestScore}`;
    window.namulClaimGameReward?.("namulcatch");

    if (!lobbyBtn) {
      lobbyBtn = document.createElement("button");
      lobbyBtn.textContent = "로비로 돌아가기";
      lobbyBtn.classList.add("game-over-button", "lobby-btn"); 
      lobbyBtn.addEventListener("click", () => {
        window.location.href = "../../index.html";
      });
      gameOverEl.appendChild(lobbyBtn);
    }
  }

  function resetGame() {
    score = 0;
    clearInterval(timerInterval);
    clearInterval(spawnInterval);
    field.innerHTML = "";
    gameOverEl.classList.add("hidden");
    updateHUD();
  }

  // ----------------- 이벤트 바인딩 -----------------
  document.querySelectorAll(".mode-btn").forEach((btn) => {
    btn.addEventListener("click", () => {
      const mode = btn.getAttribute("data-time");
      document.querySelectorAll(".mode-btn,.hardModeBtn").forEach(item => item.classList.remove("active"));
      btn.classList.add("active");
      startGame(mode);
    });
  });

  if (restartBtn) {
    restartBtn.addEventListener("click", () => {
      gameOverEl.classList.add("hidden");
      const selectedMode = document.querySelector(".mode-btn.active")?.dataset.time || "30";
      startGame(selectedMode);
    });
  }

  if (hardModeBtn) {
    hardModeBtn.addEventListener("click", () => {
      document.querySelectorAll(".mode-btn,.hardModeBtn").forEach(item => item.classList.remove("active"));
      hardModeBtn.classList.add("active");
      startGame("hard");
    });
  }

  if (eventBanner) {
    eventBanner.addEventListener("click", () => {
      alert("이벤트 페이지로 연결됩니다!");
      window.location.href = "../../event"; 
    });
  }
});
