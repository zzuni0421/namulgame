function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "cache-control": "no-store"
    }
  });
}

function serviceHeaders(env) {
  return {
    apikey: env.SUPABASE_SERVICE_ROLE_KEY,
    authorization: "Bearer " + env.SUPABASE_SERVICE_ROLE_KEY,
    "content-type": "application/json"
  };
}

async function dbRequest(env, path, options = {}) {
  const response = await fetch(env.SUPABASE_URL.replace(/\/$/, "") + "/rest/v1/" + path, {
    ...options,
    headers: { ...serviceHeaders(env), ...(options.headers || {}) }
  });
  const body = await response.text();
  if (!response.ok) throw new Error("Supabase REST " + response.status + ": " + body.slice(0, 300));
  return body ? JSON.parse(body) : null;
}

function toNumber(value) {
  const n = Number(String(value ?? "").replace(/,/g, ""));
  return Number.isFinite(n) && n > 0 ? n : null;
}

function dateFromKrx(value) {
  const raw = String(value || "").replace(/\D/g, "");
  if (raw.length !== 8) return null;
  const y = raw.slice(0, 4), m = raw.slice(4, 6), d = raw.slice(6, 8);
  const day = new Date(Date.UTC(Number(y), Number(m) - 1, Number(d)));
  if (day.getUTCFullYear() !== Number(y) ||
      day.getUTCMonth() !== Number(m) - 1 ||
      day.getUTCDate() !== Number(d)) return null;
  return new Date(y + "-" + m + "-" + d + "T15:30:00+09:00").toISOString();
}

async function saveQuote(env, quote) {
  await dbRequest(env, "namul_investment_quotes?on_conflict=asset_key", {
    method: "POST",
    headers: { Prefer: "resolution=merge-duplicates,return=minimal" },
    body: JSON.stringify([quote])
  });
  const prior = await dbRequest(
    env,
    "namul_investment_price_history?select=id&asset_key=eq." +
      encodeURIComponent(quote.asset_key) +
      "&source_timestamp=eq." + encodeURIComponent(quote.source_timestamp) +
      "&limit=1"
  );
  if (!prior?.length) {
    await dbRequest(env, "namul_investment_price_history", {
      method: "POST",
      headers: { Prefer: "return=minimal" },
      body: JSON.stringify([{
        asset_key: quote.asset_key,
        price: quote.price,
        price_krw: quote.price_krw,
        quote_kind: "real",
        source: quote.source,
        source_timestamp: quote.source_timestamp
      }])
    });
  }
}

async function loadFx(env) {
  const response = await fetch("https://api.frankfurter.dev/v1/latest?base=USD&symbols=KRW", {
    headers: { accept: "application/json" }
  });
  if (!response.ok) throw new Error("FX provider returned " + response.status);
  const data = await response.json();
  const rate = toNumber(data?.rates?.KRW);
  if (!rate || !data?.date) throw new Error("FX provider returned an invalid payload");
  const sourceTime = new Date(data.date + "T16:00:00Z").toISOString();
  await dbRequest(env, "namul_investment_fx_rates?on_conflict=currency_pair", {
    method: "POST",
    headers: { Prefer: "resolution=merge-duplicates,return=minimal" },
    body: JSON.stringify([{
      currency_pair: "USD_KRW",
      rate,
      source: "Frankfurter API / ECB reference rate",
      source_timestamp: sourceTime,
      received_at: new Date().toISOString(),
      status: "live"
    }])
  });
  return rate;
}

async function loadKrxQuotes(env, assets) {
  if (!env.DATA_GO_KR_SERVICE_KEY) {
    return { updated: 0, unavailable: assets.length, reason: "공공데이터포털 서비스 키 미설정" };
  }
  const endpoint = env.DATA_GO_KR_ENDPOINT ||
    "https://apis.data.go.kr/1160100/GetStockSecuritiesInfoService_V3/getStockPriceInfo";
  let updated = 0;
  for (const asset of assets) {
    try {
      const url = new URL(endpoint);
      url.searchParams.set("serviceKey", env.DATA_GO_KR_SERVICE_KEY);
      url.searchParams.set("resultType", "json");
      url.searchParams.set("numOfRows", "20");
      url.searchParams.set("pageNo", "1");
      url.searchParams.set("likeSrtnCd", asset.provider_symbol || asset.symbol);
      const today = new Date();
      const end = today.toISOString().slice(0, 10).replace(/-/g, "");
      const beginDate = new Date(today.getTime() - 10 * 86400000).toISOString().slice(0, 10).replace(/-/g, "");
      url.searchParams.set("beginBasDt", beginDate);
      url.searchParams.set("endBasDt", end);
      const response = await fetch(url.toString(), { headers: { accept: "application/json" } });
      if (!response.ok) continue;
      const payload = await response.json();
      const body = payload?.response?.body;
      const header = payload?.response?.header;
      if (header?.resultCode && !["00", "0000"].includes(String(header.resultCode))) continue;
      const rawItems = body?.items?.item ?? body?.items ?? [];
      const rows = Array.isArray(rawItems) ? rawItems : (rawItems ? [rawItems] : []);
      const item = rows
        .filter(row => String(row.srtnCd || row.srtn_cd || "") === String(asset.provider_symbol || asset.symbol))
        .sort((a, b) => String(b.basDt || "").localeCompare(String(a.basDt || "")))[0];
      const close = toNumber(item?.clpr);
      const sourceTimestamp = dateFromKrx(item?.basDt);
      if (!item || !close || !sourceTimestamp) continue;
      const changePercent = Number(String(item.fltRt ?? "0").replace(/,/g, ""));
      const previousClose = toNumber(item.clpr - Number(item.vs || 0)) || close;
      await saveQuote(env, {
        asset_key: asset.asset_key,
        price: close,
        price_krw: close,
        previous_close: previousClose,
        change_percent: Number.isFinite(changePercent) ? changePercent : 0,
        source: "금융위원회 주식시세정보 · 공공데이터포털 (일별 종가)",
        quote_kind: "real",
        status: "live",
        source_timestamp: sourceTimestamp,
        received_at: new Date().toISOString(),
        metadata: { basDt: String(item.basDt), market: asset.market, dataType: "end-of-day" }
      });
      updated++;
    } catch (error) {
      console.warn("[Investment Lab] KRX quote unavailable", asset.symbol, error);
    }
  }
  return { updated, unavailable: assets.length - updated };
}

async function loadCryptoQuotes(env, assets, fx) {
  let updated = 0;
  const errors = [];
  const hosts = [
    "https://data-api.binance.vision",
    "https://api.binance.com",
    "https://api-gcp.binance.com"
  ];

  for (const asset of assets) {
    const symbol = asset.provider_symbol || asset.symbol;
    let price = null;
    let lastError = "NO_VALID_PRICE";
    let usedHost = null;

    for (const host of hosts) {
      try {
        const response = await fetch(
          host + "/api/v3/ticker/price?symbol=" + encodeURIComponent(symbol),
          { headers: { accept: "application/json" }, signal: AbortSignal.timeout(8000) }
        );
        const raw = await response.text();
        if (!response.ok) {
          lastError = "HTTP_" + response.status + (raw ? ": " + raw.slice(0, 120) : "");
          continue;
        }
        let data;
        try { data = JSON.parse(raw); } catch { lastError = "INVALID_JSON"; continue; }
        const candidate = toNumber(data?.price);
        if (!candidate || String(data?.symbol || "").toUpperCase() !== String(symbol).toUpperCase()) {
          lastError = data?.msg ? String(data.msg).slice(0, 160) : "INVALID_PRICE_PAYLOAD";
          continue;
        }
        price = candidate;
        usedHost = host;
        break;
      } catch (error) {
        lastError = String(error?.name || "FETCH_ERROR") + ": " + String(error?.message || error).slice(0, 140);
      }
    }

    if (!price) {
      errors.push({ symbol, reason: lastError });
      continue;
    }
    if (!fx) {
      errors.push({ symbol, reason: "FX_UNAVAILABLE" });
      continue;
    }

    try {
      const now = new Date().toISOString();
      await saveQuote(env, {
        asset_key: asset.asset_key,
        price,
        price_krw: price * fx,
        previous_close: null,
        change_percent: null,
        source: "Binance Spot Public Market Data",
        quote_kind: "real",
        status: "live",
        source_timestamp: now,
        received_at: now,
        metadata: { providerSymbol: symbol, quoteCurrency: "USDT", endpoint: usedHost }
      });
      updated++;
    } catch (error) {
      errors.push({ symbol, reason: "SAVE_FAILED: " + String(error?.message || error).slice(0, 180) });
    }
  }
  return { updated, unavailable: assets.length - updated, ...(errors.length ? { errors } : {}) };
}

export async function onRequest(context) {
  const { request, env } = context;
  if (request.method !== "GET") return json({ error: "METHOD_NOT_ALLOWED" }, 405);
  if (!env.SUPABASE_URL || !env.SUPABASE_ANON_KEY || !env.SUPABASE_SERVICE_ROLE_KEY) {
    return json({ error: "SERVER_CONFIG_MISSING", message: "시세 서버 설정이 완료되지 않았습니다." }, 503);
  }

  const authorization = request.headers.get("authorization") || "";
  if (!authorization.startsWith("Bearer ")) return json({ error: "AUTH_REQUIRED" }, 401);
  const userToken = authorization.slice(7);

  const verify = await fetch(env.SUPABASE_URL.replace(/\/$/, "") + "/auth/v1/user", {
    headers: { apikey: env.SUPABASE_ANON_KEY, authorization: "Bearer " + userToken }
  });
  if (!verify.ok) return json({ error: "AUTH_REQUIRED" }, 401);

  async function claimRefresh(provider, seconds) {
    const response = await fetch(env.SUPABASE_URL.replace(/\/$/, "") + "/rest/v1/rpc/namul_investment_claim_market_refresh", {
      method: "POST",
      headers: {
        apikey: env.SUPABASE_ANON_KEY,
        authorization: "Bearer " + userToken,
        "content-type": "application/json"
      },
      body: JSON.stringify({ p_provider: provider, p_min_interval_seconds: seconds })
    });
    if (!response.ok) throw new Error("Market refresh gate failed for " + provider + ": " + response.status);
    return response.json();
  }

  try {
    const [krxClaim, cryptoClaim, fxClaim] = await Promise.all([
      claimRefresh("krx", 21600),
      claimRefresh("crypto", 60),
      claimRefresh("fx", 21600)
    ]);
    const refreshState = await dbRequest(env,
      "namul_investment_market_state?select=last_krx_refresh_at,last_crypto_refresh_at,last_fx_refresh_at&singleton=eq.true&limit=1"
    );

    const assets = await dbRequest(env, "namul_investment_assets?select=asset_key,symbol,market,currency,asset_type,provider_code,provider_symbol,is_simulated,is_active&is_active=eq.true");
    const krx = (assets || []).filter(a => a.provider_code === "DATA_GO_KR" && !a.is_simulated);
    const crypto = (assets || []).filter(a => a.provider_code === "BINANCE" && !a.is_simulated);

    let fx = null;
    let fxError = null;
    if (fxClaim) {
      try {
        fx = await loadFx(env);
      } catch (error) {
        fxError = error.message;
        console.warn("[Investment Lab] FX unavailable", error);
      }
    } else {
      try {
        const stored = await dbRequest(env, "namul_investment_fx_rates?select=rate,status,source_timestamp&currency_pair=eq.USD_KRW&limit=1");
        const row = stored?.[0];
        const received = row ? Date.parse(row.source_timestamp) : 0;
        if (row?.status === "live" && Number.isFinite(received) && Date.now() - received < 5 * 86400000) {
          fx = toNumber(row.rate);
        }
      } catch (error) {
        fxError = error.message;
      }
    }

    const [krxResult, cryptoResult] = await Promise.all([
      krxClaim
        ? loadKrxQuotes(env, krx)
        : Promise.resolve({ updated: 0, unavailable: 0, skipped: true, reason: "REFRESH_INTERVAL" }),
      cryptoClaim && fx
        ? loadCryptoQuotes(env, crypto, fx)
        : Promise.resolve({
            updated: 0,
            unavailable: cryptoClaim ? crypto.length : 0,
            skipped: !cryptoClaim,
            reason: fx ? "REFRESH_INTERVAL" : "FX_UNAVAILABLE"
          })
    ]);

    const unavailableUs = (assets || []).filter(a =>
      !a.is_simulated && ["NYSE", "NASDAQ", "GLOBAL_ETF"].includes(a.market) && a.provider_code === "US_PROVIDER"
    ).length;

    const usReason = "NO_VERIFIED_FREE_PUBLIC_DISPLAY_PROVIDER";
    const message = [
      "한국 주식 " + krxResult.updated + "/" + krx.length + "개 갱신" +
        (krxResult.reason ? " (" + krxResult.reason + ")" : ""),
      "가상자산 " + cryptoResult.updated + "/" + crypto.length + "개 갱신" +
        (cryptoResult.unavailable ? " (실패 " + cryptoResult.unavailable + "개)" : ""),
      "미국 주식·ETF " + unavailableUs + "개 미제공 (검증된 무료 공개표시 공급원 미연결)",
      "환율 " + (fx ? "정상" : "미제공")
    ].join(" · ");

    return json({
      refreshed: true,
      diagnostics: {
        claims: { krx: krxClaim, crypto: cryptoClaim, fx: fxClaim },
        database_refresh_state: refreshState?.[0] || null
      },
      krx: krxResult,
      crypto: cryptoResult,
      fx: fx ? { status: "live", rate: fx } : { status: "unavailable", reason: fxError },
      us: { updated: 0, unavailable: unavailableUs, reason: usReason },
      message
    });
  } catch (error) {
    console.error("[Investment Lab] quote ingestion failed", error);
    return json({ error: "QUOTE_INGEST_FAILED", message: "시세 공급원 연결에 실패했습니다. 기존 데이터는 임의 값으로 대체하지 않았습니다." }, 502);
  }
}
