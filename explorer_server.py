import json
import re
from contextlib import closing
from datetime import datetime
from http.server import ThreadingHTTPServer

from resources_server import ResourcesHandler, initialize_resources
from server import connect, label, number

WEATHER_ROUTE = "/api/assistant/weather"
FORECAST_TIME = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}")
THUNDER_CODES = {95, 96, 97, 99}


def initialize_explorer():
    initialize_resources()

    with closing(connect()) as db, db:
        db.executescript("""
            CREATE TABLE IF NOT EXISTS map_points (
                id INTEGER PRIMARY KEY,
                label TEXT NOT NULL,
                x REAL NOT NULL CHECK (x BETWEEN 0 AND 1),
                y REAL NOT NULL CHECK (y BETWEEN 0 AND 1)
            );

            CREATE TABLE IF NOT EXISTS assistant_reviews (
                id INTEGER PRIMARY KEY,
                notes TEXT NOT NULL,
                recorded_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE IF NOT EXISTS assistant_weather (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                thunder_at TEXT,
                received_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );
        """)


def save_weather(db, data):
    forecast = data.get("forecast")
    if not isinstance(forecast, list) or not 1 <= len(forecast) <= 5:
        raise ValueError("Prévisions horaires invalides.")

    thunder_times = []
    for entry in forecast:
        if not isinstance(entry, dict):
            raise ValueError("Créneau météo invalide.")

        time = entry.get("time")
        code = number(entry, "code", 0, 99, integer=True)

        if not isinstance(time, str) or not FORECAST_TIME.fullmatch(time):
            raise ValueError("Heure de prévision invalide.")

        datetime.fromisoformat(time)
        if code in THUNDER_CODES:
            thunder_times.append(time)

    first_thunder = min(thunder_times, default=None)
    db.execute("""
        INSERT INTO assistant_weather (id, thunder_at, received_at)
        VALUES (1, ?, CURRENT_TIMESTAMP)
        ON CONFLICT(id) DO UPDATE SET
            thunder_at = excluded.thunder_at,
            received_at = excluded.received_at
    """, (first_thunder,))

    return {"thunder_at": first_thunder}


def assistant_notes(db):
    expedition = db.execute("""
        SELECT water, battery
        FROM expedition
        WHERE id = 1
    """).fetchone()

    pending = db.execute("""
        SELECT COUNT(*) FROM preparation_tasks WHERE done = 0
    """).fetchone()[0]

    weather = db.execute("""
        SELECT thunder_at
        FROM assistant_weather
        WHERE id = 1
          AND received_at >= datetime('now', '-1 hour')
    """).fetchone()

    notes = []
    if weather and weather["thunder_at"]:
        date, time = weather["thunder_at"].split("T")
        notes.append(
            f"Météo locale : orage prévu le {date} à {time} (heure locale). "
            "Vérifie le bulletin et réévalue le départ. Source : Open-Meteo."
        )

    if expedition["water"] == 0:
        notes.append("La réserve d’eau saisie est à zéro. Vérifie le stock enregistré.")
    if expedition["battery"] == 0:
        notes.append("La batterie est enregistrée à 0 %. Vérifie son état.")
    if pending:
        notes.append(f"Préparatifs à terminer : {pending}. Consulte l’onglet Tâches.")

    return notes


class ExplorerHandler(ResourcesHandler):
    def route(self, db, method, path, data):
        if method == "POST" and path == WEATHER_ROUTE:
            return 200, save_weather(db, data)

        if method == "GET" and path == "/api/map":
            expedition = db.execute("""
                SELECT title, departure, destination, distance
                FROM expedition WHERE id = 1
            """).fetchone()
            points = db.execute("""
                SELECT id, label, x, y FROM map_points ORDER BY id
            """).fetchall()

            return 200, {
                "expedition": dict(expedition),
                "points": [dict(point) for point in points],
            }

        if method == "POST" and path == "/api/map/points":
            cursor = db.execute(
                "INSERT INTO map_points (label, x, y) VALUES (?, ?, ?)",
                (
                    label(data, "label"),
                    number(data, "x", 0, 1),
                    number(data, "y", 0, 1),
                ),
            )
            return 201, {"id": cursor.lastrowid}

        if method == "POST" and path == "/api/tasks":
            db.execute("BEGIN IMMEDIATE")
            next_id = db.execute("""
                SELECT COALESCE(MAX(id), 4) + 1 FROM preparation_tasks
            """).fetchone()[0]
            next_id = max(5, next_id)

            db.execute(
                "INSERT INTO preparation_tasks (id, label) VALUES (?, ?)",
                (next_id, label(data, "label")),
            )
            return 201, {"id": next_id}

        if method == "GET" and path == "/api/assistant":
            db.execute("BEGIN")
            review = db.execute("""
                SELECT notes, recorded_at
                FROM assistant_reviews
                ORDER BY id DESC LIMIT 1
            """).fetchone()

            saved = None
            if review:
                saved = {
                    "notes": json.loads(review["notes"]),
                    "recorded_at": review["recorded_at"],
                }
            return 200, {"notes": assistant_notes(db), "latest_review": saved}

        if method == "POST" and path == "/api/assistant/reviews":
            db.execute("BEGIN IMMEDIATE")
            notes = assistant_notes(db)
            cursor = db.execute(
                "INSERT INTO assistant_reviews (notes) VALUES (?)",
                (json.dumps(notes, ensure_ascii=False),),
            )
            return 201, {"id": cursor.lastrowid}

        return super().route(db, method, path, data)


if __name__ == "__main__":
    initialize_explorer()
    with ThreadingHTTPServer(("127.0.0.1", 8000), ExplorerHandler) as server:
        print("Desert Guardian · http://127.0.0.1:8000", flush=True)
        server.serve_forever()