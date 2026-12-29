import os
import time
import requests
from flask import Flask, jsonify, request
from flask_cors import CORS

app = Flask(__name__)
CORS(app, origins=os.getenv("CORS_ORIGINS", "*").split(","))

# Market-data providers
TWELVE_DATA_KEY = os.getenv("TWELVE_DATA_API_KEY", "").strip()
FINNHUB_KEY = os.getenv("FINNHUB_API_KEY", "").strip()
TWELVE_DATA_BASE = "https://api.twelvedata.com"
FINNHUB_BASE = "https://finnhub.io/api/v1"

OPENAI_KEY = os.getenv("OPENAI_API_KEY", "").strip()
OPENAI_MODEL = os.getenv("OPENAI_MODEL", "gpt-6.3-astra")

# Twelve Data Basic allows 8 API credits/minute and 800/day.
# The overview requests one quote per symbol, in one batch request.
WATCHLIST = [
    ("AAPL", "Apple"),
    ("MSFT", "Microsoft"),
    ("NVDA", "NVIDIA"),
    ("AMZN", "Amazon"),
    ("GOOGL", "Alphabet"),
    ("META", "Meta"),
    ("TSLA", "Tesla"),
    ("AVGO", "Broadcom"),
]

MARKET_CACHE_SECONDS = max(60, int(os.getenv("MARKET_CACHE_SECONDS", "300")))
QUOTE_CACHE_SECONDS = max(30, int(os.getenv("QUOTE_CACHE_SECONDS", "300")))
MARKET_CLOSED_CACHE_SECONDS = max(QUOTE_CACHE_SECONDS, int(os.getenv("MARKET_CLOSED_CACHE_SECONDS", "3600")))

_market_cache = {"at": 0, "data": None}
_quote_cache = {}


def _to_float(value, default=0.0):
    try:
        if value in (None, ""):
            return default
        return float(value)
    except (TypeError, ValueError):
        return default


def _valid_quote(quote):
    return isinstance(quote, dict) and _to_float(quote.get("price")) > 0


def _normalize_twelve_data(symbol, raw):
    """Convert Twelve Data /quote fields to the API shape used by the app."""
    if not isinstance(raw, dict) or raw.get("status") == "error" or raw.get("code"):
        return None

    current = _to_float(raw.get("close"))
    previous = _to_float(raw.get("previous_close"))
    if current <= 0:
        return None

    change = _to_float(raw.get("change"), current - previous)
    change_percent = _to_float(
        raw.get("percent_change"),
        (change / previous * 100) if previous else 0.0,
    )

    quote_timestamp = (
        raw.get("last_quote_at")
        or raw.get("timestamp")
        or int(time.time())
    )

    try:
        quote_timestamp = int(quote_timestamp)
    except (TypeError, ValueError):
        quote_timestamp = int(time.time())

    return {
        "symbol": symbol,
        "price": current,
        "change": change,
        "changePercent": change_percent,
        "previousClose": previous,
        "open": _to_float(raw.get("open")),
        "high": _to_float(raw.get("high")),
        "low": _to_float(raw.get("low")),
        "volume": _to_float(raw.get("volume")),
        "updatedAt": quote_timestamp,
        "source": "Twelve Data",
        "dataStatus": "real_time_partial_coverage",
        "currency": raw.get("currency", "USD"),
        "exchange": raw.get("exchange"),
        "isMarketOpen": raw.get("is_market_open"),
    }


def fetch_twelve_data_batch(symbols):
    """Fetch several /quote results in one HTTP batch request.

    Twelve Data charges credits for each requested symbol, not just for the
    outer batch request. The default watchlist is therefore capped at 8.
    """
    if not TWELVE_DATA_KEY or not symbols:
        return {}

    batch_payload = {
        f"quote_{index}": {
            "url": f"/quote?symbol={symbol}"
        }
        for index, symbol in enumerate(symbols)
    }

    try:
        response = requests.post(
            f"{TWELVE_DATA_BASE}/batch",
            headers={
                "Authorization": f"apikey {TWELVE_DATA_KEY}",
                "Content-Type": "application/json",
            },
            json=batch_payload,
            timeout=25,
        )
        response.raise_for_status()
        payload = response.json()

        results = payload.get("data", {})
        quotes = {}

        for index, symbol in enumerate(symbols):
            result = results.get(f"quote_{index}", {})
            raw = result.get("response", {})
            if result.get("status") == "success":
                normalized = _normalize_twelve_data(symbol, raw)
                if _valid_quote(normalized):
                    quotes[symbol] = normalized

        return quotes
    except (requests.RequestException, ValueError, TypeError):
        return {}


def fetch_twelve_data_quote(symbol):
    if not TWELVE_DATA_KEY:
        return None

    try:
        response = requests.get(
            f"{TWELVE_DATA_BASE}/quote",
            params={"symbol": symbol, "apikey": TWELVE_DATA_KEY},
            timeout=12,
        )
        response.raise_for_status()
        normalized = _normalize_twelve_data(symbol, response.json())
        return normalized if _valid_quote(normalized) else None
    except (requests.RequestException, ValueError, TypeError):
        return None


def fetch_finnhub_quote(symbol):
    """Fallback provider. Returns None when Finnhub is not configured."""
    if not FINNHUB_KEY:
        return None

    try:
        response = requests.get(
            f"{FINNHUB_BASE}/quote",
            params={"symbol": symbol, "token": FINNHUB_KEY},
            timeout=12,
        )
        response.raise_for_status()
        raw = response.json()

        current = _to_float(raw.get("c"))
        if current <= 0:
            return None

        previous = _to_float(raw.get("pc"))
        change = current - previous
        change_percent = (change / previous * 100) if previous else 0.0

        return {
            "symbol": symbol,
            "price": current,
            "change": change,
            "changePercent": change_percent,
            "previousClose": previous,
            "open": _to_float(raw.get("o")),
            "high": _to_float(raw.get("h")),
            "low": _to_float(raw.get("l")),
            "updatedAt": int(_to_float(raw.get("t"), time.time())),
            "source": "Finnhub",
            "dataStatus": "provider_fallback",
            "currency": "USD",
        }
    except (requests.RequestException, ValueError, TypeError):
        return None


def _current_quote_cache_ttl():
    market_data = _market_cache.get("data") or {}
    if market_data.get("isMarketOpen") is False:
        return MARKET_CLOSED_CACHE_SECONDS
    return QUOTE_CACHE_SECONDS


def _current_market_cache_ttl():
    market_data = _market_cache.get("data") or {}
    if market_data.get("isMarketOpen") is False:
        return MARKET_CLOSED_CACHE_SECONDS
    return MARKET_CACHE_SECONDS


def _cache_quote(quote):
    if _valid_quote(quote):
        _quote_cache[quote["symbol"]] = {
            "at": time.time(),
            "data": quote,
        }


def fetch_quote(symbol):
    """Fetch one symbol, using Twelve Data first and Finnhub as fallback."""
    now = time.time()
    cached = _quote_cache.get(symbol)

    if cached and now - cached["at"] < _current_quote_cache_ttl():
        return cached["data"]

    quote = fetch_twelve_data_quote(symbol)
    if not _valid_quote(quote):
        quote = fetch_finnhub_quote(symbol)

    if _valid_quote(quote):
        _cache_quote(quote)
        return quote

    return None


def build_market_overview(force_refresh=False):
    now = time.time()

    if (
        not force_refresh
        and _market_cache["data"] is not None
        and now - _market_cache["at"] < _current_market_cache_ttl()
    ):
        return _market_cache["data"]

    symbols = [symbol for symbol, _ in WATCHLIST]
    twelve_quotes = fetch_twelve_data_batch(symbols) if TWELVE_DATA_KEY else {}

    items = []
    for symbol, name in WATCHLIST:
        quote = twelve_quotes.get(symbol)

        # Only call Finnhub for symbols Twelve Data did not return.
        if not _valid_quote(quote):
            quote = fetch_finnhub_quote(symbol)

        if _valid_quote(quote):
            quote["name"] = name
            items.append(quote)
            _cache_quote(quote)

    items.sort(key=lambda item: item["changePercent"], reverse=True)

    sources = sorted({item.get("source", "unknown") for item in items})
    if sources == ["Twelve Data"]:
        source = "Twelve Data"
    elif sources == ["Finnhub"]:
        source = "Finnhub"
    elif sources:
        source = "Twelve Data + Finnhub"
    else:
        source = "Unavailable"

    has_twelve_data = any(item.get("source") == "Twelve Data" for item in items)
    market_open_values = [
        item.get("isMarketOpen")
        for item in items
        if item.get("isMarketOpen") is not None
    ]
    is_market_open = any(value is True for value in market_open_values) if market_open_values else None

    if is_market_open is True:
        market_status = "Mercado estadounidense abierto; cotizaciones según la cobertura del proveedor."
    elif is_market_open is False:
        market_status = "Mercado estadounidense cerrado; se muestra el último dato disponible."
    else:
        market_status = "Estado del mercado no disponible; datos sujetos al horario y proveedor."

    result = {
        "quotes": items,
        "gainers": items[:5],
        "losers": sorted(items, key=lambda item: item["changePercent"])[:5],
        "updatedAt": int(now),
        "source": source,
        "dataStatus": (
            "real_time_partial_coverage"
            if has_twelve_data
            else ("provider_fallback" if items else "unavailable")
        ),
        "dataCoverage": (
            "Twelve Data: cobertura en tiempo real de determinados centros de negociación de EE. UU. "
            "(aprox. 5% del volumen estadounidense en la cobertura Basic); no es una cinta consolidada."
            if has_twelve_data
            else "Cobertura determinada por el proveedor disponible."
        ),
        "isMarketOpen": is_market_open,
        "marketStatus": market_status,
    }

    _market_cache.update({"at": now, "data": result})
    return result


@app.get("/health")
def health():
    return jsonify({"status": "ok", "service": "NEXUS INVEST API"})


@app.get("/api/market/overview")
def overview():
    return jsonify(build_market_overview())


@app.get("/api/quote/<symbol>")
def quote(symbol):
    symbol = symbol.upper().strip()
    if not symbol.isalnum() or len(symbol) > 10:
        return jsonify({"error": "Símbolo inválido"}), 400

    item = fetch_quote(symbol)
    if not item:
        return jsonify({
            "error": "No hay cotización disponible. Revisa el símbolo y las claves de Twelve Data/Finnhub."
        }), 404

    return jsonify(item)


@app.post("/api/chat")
def chat():
    if not OPENAI_KEY:
        return jsonify({"error": "El chat IA todavía no está configurado en el servidor."}), 503

    body = request.get_json(silent=True) or {}
    message = (body.get("message") or "").strip()
    history = body.get("history") or []

    if not message:
        return jsonify({"error": "Escribe una consulta."}), 400
    if len(message) > 4000:
        return jsonify({"error": "La consulta es demasiado larga."}), 400
    if not isinstance(history, list):
        history = []

    # Reuse the market cache so each chat message does not consume another
    # group of market-data API credits.
    market_data = build_market_overview()
    market_context = []
    for item in market_data.get("quotes", [])[:8]:
        market_context.append(
            f'{item.get("name", item["symbol"])} ({item["symbol"]}): '
            f'${item["price"]:.2f}, {item["changePercent"]:+.2f}% día '
            f'(fuente: {item.get("source", "desconocida")})'
        )

    context = "\n".join(market_context) or "No se pudo obtener cotización actual."
    instructions = (
        "Eres NEXUS AI, un asistente educativo de análisis financiero. "
        "Responde en español, con claridad y prudencia. No afirmes que eres asesor "
        "financiero ni garantices beneficios. Explica riesgos, horizonte temporal, "
        "diversificación y que los datos pueden tener retrasos o cobertura parcial. "
        "No inventes precios. No ejecutes operaciones ni solicites contraseñas. "
        "Distingue hechos, hipótesis y opinión. Si faltan datos, dilo. "
        "No des una orden personalizada de compra o venta."
    )

    input_messages = [{
        "role": "system",
        "content": (
            instructions
            + "\n\nCotizaciones disponibles:\n"
            + context
            + "\n\nFuente general: "
            + market_data.get("source", "No disponible")
            + ". Estado: "
            + market_data.get("marketStatus", "No disponible")
        ),
    }]

    for item in history[-8:]:
        if not isinstance(item, dict):
            continue
        role = item.get("role")
        content = item.get("content", "")
        if role in ("user", "assistant") and isinstance(content, str):
            input_messages.append({"role": role, "content": content[:3000]})

    input_messages.append({"role": "user", "content": message})

    try:
        response = requests.post(
            "https://api.openai.com/v1/responses",
            headers={
                "Authorization": f"Bearer {OPENAI_KEY}",
                "Content-Type": "application/json",
            },
            json={"model": OPENAI_MODEL, "input": input_messages},
            timeout=45,
        )
        response.raise_for_status()
        data = response.json()

        answer = data.get("output_text")
        if not answer:
            parts = []
            for output_item in data.get("output", []):
                for content_item in output_item.get("content", []):
                    if content_item.get("type") == "output_text":
                        parts.append(content_item.get("text", ""))
            answer = "\n".join(parts)

        return jsonify({"answer": answer or "No pude generar una respuesta."})

    except requests.HTTPError as error:
        detail = "El proveedor de IA rechazó la solicitud."
        try:
            detail = error.response.json().get("error", {}).get("message", detail)
        except (AttributeError, ValueError, TypeError):
            pass
        return jsonify({"error": detail}), 502
    except requests.RequestException:
        return jsonify({"error": "No se pudo conectar con el servicio de IA."}), 502


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.getenv("PORT", "10000")))
