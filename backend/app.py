import os
import time
import requests
from flask import Flask, jsonify, request
from flask_cors import CORS

app = Flask(__name__)
CORS(app, origins=os.getenv("CORS_ORIGINS", "*").split(","))

FINNHUB_KEY = os.getenv("FINNHUB_API_KEY", "")
OPENAI_KEY = os.getenv("OPENAI_API_KEY", "")
OPENAI_MODEL = os.getenv("OPENAI_MODEL", "gpt-6.3-astra")
BASE = "https://finnhub.io/api/v1"

WATCHLIST = [
    ("AAPL", "Apple"), ("MSFT", "Microsoft"), ("NVDA", "NVIDIA"),
    ("AMZN", "Amazon"), ("GOOGL", "Alphabet"), ("META", "Meta"),
    ("TSLA", "Tesla"), ("AVGO", "Broadcom"), ("JPM", "JPMorgan"),
    ("AMD", "AMD"), ("NFLX", "Netflix"), ("WMT", "Walmart"),
]

_cache = {"at": 0, "data": None}

def fetch_quote(symbol):
    if not FINNHUB_KEY:
        return None
    try:
        r = requests.get(
            f"{BASE}/quote",
            params={"symbol": symbol, "token": FINNHUB_KEY},
            timeout=12,
        )
        r.raise_for_status()
        q = r.json()
        if not q or not q.get("c"):
            return None
        current = float(q["c"])
        previous = float(q.get("pc") or 0)
        change = current - previous
        pct = (change / previous * 100) if previous else 0
        return {
            "symbol": symbol, "price": current, "change": change,
            "changePercent": pct, "previousClose": previous,
            "high": q.get("h"), "low": q.get("l"),
            "updatedAt": int(q.get("t") or time.time()),
        }
    except Exception:
        return None

@app.get("/health")
def health():
    return jsonify({"status": "ok", "service": "NEXUS INVEST API"})

@app.get("/api/market/overview")
def overview():
    now = time.time()
    if _cache["data"] and now - _cache["at"] < 25:
        return jsonify(_cache["data"])
    items = []
    for symbol, name in WATCHLIST:
        quote = fetch_quote(symbol)
        if quote:
            quote["name"] = name
            items.append(quote)
    items.sort(key=lambda x: x["changePercent"], reverse=True)
    result = {
        "quotes": items,
        "gainers": items[:5],
        "losers": sorted(items, key=lambda x: x["changePercent"])[:5],
        "updatedAt": int(now),
        "source": "Finnhub",
        "marketStatus": "Datos sujetos a horario y disponibilidad del proveedor",
    }
    _cache.update({"at": now, "data": result})
    return jsonify(result)

@app.get("/api/quote/<symbol>")
def quote(symbol):
    symbol = symbol.upper().strip()
    if not symbol.isalnum() or len(symbol) > 10:
        return jsonify({"error": "Símbolo inválido"}), 400
    item = fetch_quote(symbol)
    if not item:
        return jsonify({"error": "No hay cotización disponible. Revisa el símbolo o la clave de Finnhub."}), 404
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

    market_context = []
    for symbol, name in WATCHLIST[:8]:
        q = fetch_quote(symbol)
        if q:
            market_context.append(
                f'{name} ({symbol}): ${q["price"]:.2f}, '
                f'{q["changePercent"]:+.2f}% día'
            )
    context = "\n".join(market_context) or "No se pudo obtener cotización actual."
    instructions = (
        "Eres NEXUS AI, un asistente educativo de análisis financiero. "
        "Responde en español, con claridad y prudencia. No afirmes que eres asesor "
        "financiero ni garantices beneficios. Explica riesgos, horizonte temporal, "
        "diversificación y que los datos pueden tener retrasos. No inventes precios. "
        "No ejecutes operaciones ni solicites contraseñas. Distingue hechos, hipótesis "
        "y opinión. Si faltan datos, dilo. No des una orden personalizada de compra o venta."
    )
    input_messages = [{"role": "system", "content": instructions + "\n\nCotizaciones disponibles:\n" + context}]
    for item in history[-8:]:
        role = item.get("role")
        content = item.get("content", "")
        if role in ("user", "assistant") and isinstance(content, str):
            input_messages.append({"role": role, "content": content[:3000]})
    input_messages.append({"role": "user", "content": message})

    try:
        response = requests.post(
            "https://api.openai.com/v1/responses",
            headers={"Authorization": f"Bearer {OPENAI_KEY}", "Content-Type": "application/json"},
            json={"model": OPENAI_MODEL, "input": input_messages},
            timeout=45,
        )
        response.raise_for_status()
        data = response.json()
        answer = data.get("output_text")
        if not answer:
            parts = []
            for out in data.get("output", []):
                for c in out.get("content", []):
                    if c.get("type") == "output_text":
                        parts.append(c.get("text", ""))
            answer = "\n".join(parts)
        return jsonify({"answer": answer or "No pude generar una respuesta."})
    except requests.HTTPError as e:
        detail = "El proveedor de IA rechazó la solicitud."
        try:
            detail = e.response.json().get("error", {}).get("message", detail)
        except Exception:
            pass
        return jsonify({"error": detail}), 502
    except requests.RequestException:
        return jsonify({"error": "No se pudo conectar con el servicio de IA."}), 502

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.getenv("PORT", "10000")))
